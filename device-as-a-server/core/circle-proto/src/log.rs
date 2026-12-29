//! The membership log: who belongs to a circle, with which phones and roles. Every phone keeps the whole signed
//! history and computes the same result from it, in whatever order the entries arrived.
use crate::{ids, pb, sign, sign::Cert, Id};
use ed25519_dalek::SigningKey;
use pb::log_body::Op;
use prost::Message;
use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};

pub type Hash = [u8; 32];
pub const MAX_MEMBERS: usize = 20;
pub const MAX_DEVICES: usize = 60;

#[derive(Clone, Debug)]
pub struct Entry { pub hash: Hash, pub body: pb::LogBody, pub signed: Vec<u8>, pub sig: Vec<u8> }

#[derive(Clone, Debug, PartialEq)]
pub struct Member { pub user_pk: [u8; 32], pub name: String, pub role: pb::Role, pub since: (u64, Hash) }
#[derive(Clone, Debug, PartialEq)]
pub struct Device { pub cert: Cert, pub fallback_key: Vec<u8>, pub inbox_pk: Vec<u8> }

#[derive(Clone, Debug, Default, PartialEq)]
pub struct State {
    pub circle_id: Id,
    pub name: String,
    pub relays: Vec<String>,
    pub members: BTreeMap<Id, Member>,
    pub devices: BTreeMap<Id, Device>,
    pub gone_members: BTreeSet<Id>,
    pub gone_devices: BTreeSet<Id>,
    /// Lost or stolen phones. Unlike the phones of someone who left, they stay out.
    pub revoked: BTreeSet<Id>,
    /// Counts membership changes. Every one of them needs a new circle secret.
    pub epoch: u64,
    /// The entry that opened the current epoch; its author draws the secret.
    pub epoch_entry: Hash,
    pub heads: Vec<Hash>,
    pub lamport: u64,
}

impl State {
    pub fn user_of(&self, device: &Id) -> Option<Id> { self.devices.get(device).map(|d| d.cert.user_id) }
    pub fn is_admin(&self, user: &Id) -> bool { self.members.get(user).is_some_and(|m| m.role == pb::Role::Admin) }
    pub fn admin_devices(&self) -> Vec<Id> {
        self.devices.iter().filter(|(_, d)| self.is_admin(&d.cert.user_id)).map(|(id, _)| *id).collect()
    }
    /// Two phones with the same value hold the same log.
    pub fn head_hash(&self) -> Hash { ids::sha256(&self.heads.iter().map(|h| &h[..]).collect::<Vec<_>>()) }
}

#[derive(Debug, thiserror::Error, PartialEq)]
pub enum LogError {
    #[error("no valid first entry")] NoGenesis,
    #[error("entry is malformed or its signature is wrong")] BadEntry,
    #[error("not allowed")] NotAllowed,
}

impl Entry {
    /// Checks shape only. Whether the author was allowed to write it is decided by `resolve`.
    pub fn parse(e: &pb::CircleEntry) -> Result<Self, LogError> {
        let body = pb::LogBody::decode(e.signed.as_slice()).map_err(|_| LogError::BadEntry)?;
        let genesis = matches!(body.op, Some(Op::Genesis(_)));
        let ok = body.op.is_some() && body.author_dev.len() == 16 && e.sig.len() == 64 && e.signed.len() < 16_384
            && body.parents.iter().all(|p| p.len() == 32) && body.parents.len() <= 16
            && genesis == body.parents.is_empty() && genesis == body.circle_id.is_empty() && genesis == (body.lamport == 0);
        if !ok { return Err(LogError::BadEntry) }
        Ok(Self { hash: ids::sha256(&[&e.signed]), body, signed: e.signed.clone(), sig: e.sig.clone() })
    }
    pub fn write(key: &SigningKey, state: Option<&State>, now_ms: u64, op: Op) -> Self {
        let author = ids::device_id(&key.verifying_key().to_bytes());
        let body = pb::LogBody {
            circle_id: state.map(|s| s.circle_id.to_vec()).unwrap_or_default(),
            parents: state.map(|s| s.heads.iter().map(|h| h.to_vec()).collect()).unwrap_or_default(),
            lamport: state.map(|s| s.lamport + 1).unwrap_or(0), at_ms: now_ms, author_dev: author.to_vec(), op: Some(op),
        };
        let signed = body.encode_to_vec();
        Self { hash: ids::sha256(&[&signed]), sig: sign::sign(key, sign::LOG, &signed), body, signed }
    }
    pub fn wire(&self) -> pb::CircleEntry { pb::CircleEntry { signed: self.signed.clone(), sig: self.sig.clone(), epoch_secret: vec![] } }
    pub fn op_name(&self) -> &'static str {
        match self.body.op {
            Some(Op::Genesis(_)) | None => "genesis", Some(Op::MemberAdd(_)) => "member_add", Some(Op::MemberRemove(_)) => "member_remove",
            Some(Op::Role(_)) => "role", Some(Op::DeviceAdd(_)) => "device_add", Some(Op::DeviceRevoke(_)) => "device_revoke",
            Some(Op::Relays(_)) => "relays", Some(Op::Rename(_)) => "rename",
        }
    }
    pub fn author(&self) -> Id { ids::id(&self.body.author_dev).unwrap() }
    fn order(&self) -> (u64, Hash) { (self.body.lamport, self.hash) }
}

/// Applies one entry if its author was allowed to write it in this state.
fn apply(s: &mut State, e: &Entry) -> bool {
    let (author, op) = (e.author(), e.body.op.as_ref().unwrap());
    if let Op::Genesis(g) = op {
        let Some(c) = g.cert.as_ref().and_then(sign::check_cert) else { return false };
        if c.device_id != author || g.relays.is_empty() || g.salt.len() != 16 || !sign::verify(&c.sign_pk, sign::LOG, &e.signed, &e.sig) { return false }
        s.circle_id = e.hash[..16].try_into().unwrap();
        (s.name, s.relays) = (g.name.clone(), g.relays.clone());
        s.members.insert(c.user_id, Member { user_pk: c.user_pk, name: g.display_name.clone(), role: pb::Role::Admin, since: e.order() });
        s.devices.insert(c.device_id, Device { cert: c, fallback_key: vec![], inbox_pk: vec![] });
        (s.epoch, s.epoch_entry, s.lamport) = (1, e.hash, 0);
        return true;
    }
    let Some(who) = s.devices.get(&author) else { return false };
    let user = who.cert.user_id;
    if e.body.circle_id != s.circle_id || !s.members.contains_key(&user) || !sign::verify(&who.cert.sign_pk, sign::LOG, &e.signed, &e.sig) { return false }
    let admin = s.is_admin(&user);
    let last_admin = |s: &State, u: &Id| s.is_admin(u) && s.members.values().filter(|m| m.role == pb::Role::Admin).count() == 1;
    let mut new_epoch = true;
    match op {
        Op::MemberAdd(a) => {
            let Some(c) = a.cert.as_ref().and_then(sign::check_cert) else { return false };
            let role = pb::Role::try_from(a.role).unwrap_or(pb::Role::Unspecified);
            if !admin || role == pb::Role::Unspecified || s.members.contains_key(&c.user_id) || s.devices.contains_key(&c.device_id)
                || s.members.len() >= MAX_MEMBERS || s.devices.len() >= MAX_DEVICES { return false }
            s.gone_members.remove(&c.user_id);                                 // an admin may invite someone back
            (s.gone_devices.remove(&c.device_id), s.revoked.remove(&c.device_id));
            s.members.insert(c.user_id, Member { user_pk: c.user_pk, name: a.display_name.clone(), role, since: e.order() });
            s.devices.insert(c.device_id, Device { cert: c, fallback_key: a.fallback_key.clone(), inbox_pk: a.inbox_pk.clone() });
        }
        Op::DeviceAdd(a) => {
            let Some(c) = a.cert.as_ref().and_then(sign::check_cert) else { return false };
            if !(admin || c.user_id == user) || s.members.get(&c.user_id).is_none_or(|m| m.user_pk != c.user_pk)
                || s.devices.contains_key(&c.device_id) || s.revoked.contains(&c.device_id) || s.devices.len() >= MAX_DEVICES { return false }
            s.gone_devices.remove(&c.device_id);
            s.devices.insert(c.device_id, Device { cert: c, fallback_key: a.fallback_key.clone(), inbox_pk: a.inbox_pk.clone() });
        }
        Op::MemberRemove(u) => {
            let Some(u) = ids::id(u) else { return false };
            let me = s.members.get(&user).map(|m| m.role);
            if !(admin || (u == user && me != Some(pb::Role::Minor))) || !s.members.contains_key(&u) { return false }
            if last_admin(s, &u) && s.members.len() > 1 {                      // never leave a circle without an admin
                let heir = s.members.iter().filter(|(id, m)| **id != u && m.role == pb::Role::Member).min_by_key(|(_, m)| m.since).map(|(id, _)| *id);
                let Some(h) = heir else { return false };
                s.members.get_mut(&h).unwrap().role = pb::Role::Admin;
            }
            s.members.remove(&u);
            s.gone_members.insert(u);
            let gone: Vec<Id> = s.devices.iter().filter(|(_, d)| d.cert.user_id == u).map(|(id, _)| *id).collect();
            for d in gone { s.devices.remove(&d); s.gone_devices.insert(d); }
        }
        Op::DeviceRevoke(d) => {
            let Some(d) = ids::id(d) else { return false };
            let Some(owner) = s.user_of(&d) else { return false };
            let phones = s.devices.values().filter(|x| x.cert.user_id == owner).count();
            if !(admin || owner == user) || phones < 2 { return false }        // the last phone goes with MemberRemove
            s.devices.remove(&d);
            (s.gone_devices.insert(d), s.revoked.insert(d));
        }
        Op::Role(r) => {
            let (Some(u), Ok(role)) = (ids::id(&r.user_id), pb::Role::try_from(r.role)) else { return false };
            if !admin || role == pb::Role::Unspecified || !s.members.contains_key(&u) || (role != pb::Role::Admin && last_admin(s, &u)) { return false }
            s.members.get_mut(&u).unwrap().role = role;
            new_epoch = false;
        }
        Op::Relays(r) => {
            if !admin || r.relays.is_empty() || r.relays.len() > 8 { return false }
            s.relays = r.relays.clone();
            new_epoch = false;
        }
        Op::Rename(n) => {
            if !admin || n.trim().is_empty() || n.chars().count() > 60 { return false }
            s.name = n.clone();
            new_epoch = false;
        }
        Op::Genesis(_) => return false,
    }
    if new_epoch { s.epoch += 1; s.epoch_entry = e.hash; }
    s.lamport = s.lamport.max(e.body.lamport);
    true
}

/// Computes the circle from any set of entries. Entries with missing parents wait outside; the caller asks for them.
pub fn resolve(entries: &[Entry]) -> Result<State, LogError> {
    let mut all: Vec<&Entry> = entries.iter().collect();
    all.sort_by_key(|e| e.order());
    all.dedup_by_key(|e| e.hash);
    let first = *all.first().filter(|e| e.body.lamport == 0).ok_or(LogError::NoGenesis)?;
    if all.iter().filter(|e| e.body.lamport == 0).count() != 1 { return Err(LogError::NoGenesis) }

    // Ancestors of every entry whose whole past is known and whose counter is honest.
    let mut past: HashMap<Hash, HashSet<Hash>> = HashMap::new();
    let mut lamports: HashMap<Hash, u64> = HashMap::new();
    past.insert(first.hash, HashSet::new());
    lamports.insert(first.hash, 0);
    let mut known = vec![first];
    for e in all.iter().skip(1) {
        let parents: Option<Vec<Hash>> = e.body.parents.iter().map(|p| ids::key32(p).filter(|h| past.contains_key(h))).collect();
        let Some(parents) = parents else { continue };
        if parents.iter().map(|p| lamports[p]).max().map(|l| l + 1) != Some(e.body.lamport) { continue }
        let mut a: HashSet<Hash> = parents.iter().copied().collect();
        for p in &parents { a.extend(&past[p]); }
        past.insert(e.hash, a);
        lamports.insert(e.hash, e.body.lamport);
        known.push(e);
    }

    // Was each entry allowed, judged only by what its author could see?
    let replay = |keep: &dyn Fn(&Entry) -> bool| {
        let mut s = State::default();
        for e in known.iter().filter(|e| keep(e)) { apply(&mut s, e); }
        s
    };
    let mut valid: Vec<(&Entry, Id)> = vec![];                                   // with the person who wrote it
    for e in &known {
        let ancestors = &past[&e.hash];
        let mut s = replay(&|x| ancestors.contains(&x.hash));
        let writer = s.user_of(&e.author());
        if apply(&mut s, e) { valid.push((e, writer.or_else(|| s.user_of(&e.author())).unwrap_or(e.author()))); }
    }
    if valid.first().map(|v| v.0.hash) != Some(first.hash) { return Err(LogError::NoGenesis) }

    // Concurrent entries: a removal beats what the removed person did, and what others did for them, at the same time.
    let concurrent = |a: &Entry, b: &Entry| a.hash != b.hash && !past[&a.hash].contains(&b.hash) && !past[&b.hash].contains(&a.hash);
    let seniority: HashMap<Id, (u64, Hash)> = valid.iter().filter_map(|(e, _)| match e.body.op.as_ref()? {
        Op::Genesis(g) => Some((sign::check_cert(g.cert.as_ref()?)?.user_id, e.order())),
        Op::MemberAdd(a) => Some((sign::check_cert(a.cert.as_ref()?)?.user_id, e.order())),
        _ => None,
    }).fold(HashMap::new(), |mut m, (u, o)| { m.entry(u).and_modify(|x: &mut (u64, Hash)| *x = (*x).min(o)).or_insert(o); m });
    let rank = |u: &Id| seniority.get(u).copied().unwrap_or((u64::MAX, [0xff; 32]));
    let mut dropped: HashSet<Hash> = HashSet::new();
    let mut by_rank: Vec<&(&Entry, Id)> = valid.iter().collect();
    by_rank.sort_by_key(|(e, by)| (rank(by), e.order()));                       // the longest-standing member decides first
    for (r, by) in by_rank {
        if dropped.contains(&r.hash) { continue }
        let (person, phone) = match &r.body.op {
            Some(Op::MemberRemove(u)) => (ids::id(u), None),
            Some(Op::DeviceRevoke(d)) => (None, ids::id(d)),
            _ => continue,
        };
        for (e, writer) in valid.iter().filter(|(e, _)| concurrent(r, e)) {
            let hits_back = matches!(&e.body.op, Some(Op::MemberRemove(u)) if ids::id(u) == Some(*by));
            let written_by_removed = person == Some(*writer) || phone == Some(e.author());
            if written_by_removed && by != writer && (!hits_back || rank(by) < rank(writer)) { dropped.insert(e.hash); }
            let helps = match &e.body.op {
                Some(Op::MemberAdd(a)) => a.cert.as_ref().and_then(sign::check_cert).map(|c| c.user_id),
                Some(Op::DeviceAdd(a)) => a.cert.as_ref().and_then(sign::check_cert).map(|c| c.user_id),
                Some(Op::Role(x)) => ids::id(&x.user_id),
                _ => None,
            };
            if helps.is_some() && helps == person { dropped.insert(e.hash); }
        }
    }

    let mut s = State::default();
    let mut applied = 0;
    for (e, _) in valid.iter().filter(|(e, _)| !dropped.contains(&e.hash)) { if apply(&mut s, e) { applied += 1; } }
    if applied == 0 { return Err(LogError::NoGenesis) }
    // New entries build on everything known, even on entries that lost a conflict, so the history stays one graph.
    let covered: HashSet<Hash> = known.iter().flat_map(|e| past[&e.hash].iter().copied()).collect();
    s.heads = known.iter().map(|e| e.hash).filter(|h| !covered.contains(h)).collect();
    s.heads.sort();
    s.lamport = known.iter().map(|e| e.body.lamport).max().unwrap_or(0);
    Ok(s)
}

/// Checks that this phone may write `op` now, and returns the signed entry together with the new state.
pub fn append(key: &SigningKey, entries: &[Entry], now_ms: u64, op: Op) -> Result<(Entry, State), LogError> {
    let state = resolve(entries)?;
    let e = Entry::write(key, Some(&state), now_ms, op);
    let mut trial = state.clone();
    if !apply(&mut trial, &e) { return Err(LogError::NotAllowed) }
    let mut all = entries.to_vec();
    all.push(e.clone());
    Ok((e, resolve(&all)?))
}

//! Circles, people and their phones: founding, inviting, joining, leaving, and the keys that follow every change.
use crate::{api::*, links::Conn, node::*, recv::{Msg, Via}, send::Post};
use circle_crypto::{derive, handle, nostr::prelude::{Keys, SecretKey}, ratchet::Account, relaybox};
use circle_net::{gateway, relay::{self, Wants}};
use circle_proto::{ids, invite::{self, Shared}, log::{self, Entry, State}, pb, pb::log_body as op, safety, sign, Body, Id, Message};
use circle_store::{circle, grants, me, misc, queue, ratchets, Db};
use ed25519_dalek::SigningKey;
use op::Op;
use serde::{Deserialize, Serialize};
use std::{collections::BTreeMap, sync::Arc, time::Duration};
use tokio::time::sleep;

#[derive(uniffi::Record, Clone, Debug)]
pub struct Myself { pub user: String, pub device: String, pub name: String, pub label: String, pub key_level: String, /** This phone can add further phones of the same person. */ pub first_phone: bool }
#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq)]
pub enum Role { Admin, Member, Minor }
#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq)]
pub enum Sharing { Precise, City, Paused }
#[derive(uniffi::Record, Clone, Debug)]
pub struct CircleInfo { pub id: String, pub name: String, pub role: Role, pub relays: Vec<String>, pub people: Vec<Person>, /** False until the keys have arrived. */ pub ready: bool }
#[derive(uniffi::Record, Clone, Debug)]
pub struct Person {
    pub user: String, pub name: String, pub me: bool, pub role: Role, pub verified: bool, pub blocked: bool,
    pub sharing: Sharing, pub sharing_until_ms: i64, /** may be asked for by the family's Telegram bot */ pub bot: bool, pub phones: Vec<Phone>,
}
#[derive(uniffi::Record, Clone, Debug)]
pub struct Phone { pub device: String, pub label: String, pub platform: String, pub features: i64, pub seen_ms: i64, pub me: bool, /** `lan`, `p2p` or empty */ pub link: String, /** messages that wait for this phone */ pub waiting: i32 }
#[derive(uniffi::Record, Clone, Debug)]
pub struct Invitation { pub link: String, pub until_ms: i64 }

/// One address under which a push service reaches this phone, or one of its extensions.
#[derive(uniffi::Record, Serialize, Deserialize, Clone, Debug, PartialEq)]
pub struct PushToken { /** `fcm`, `apns` or `apns_sandbox` */ pub service: String, pub app: String, pub token: String, /** 1 location, 2 silent, 3 alert, 4 critical, 5 call */ pub classes: Vec<i32>, /** 0 app, 1 location extension, 2 notification extension */ pub endpoint: i32 }

/// A request to join that has not been answered yet.
#[derive(Serialize, Deserialize, Clone)]
struct Joining { link: String, request: String, until: u64, tries: u32, #[serde(default)] name: String }

const PART: usize = 4_400;

fn role(s: &str) -> Role { match s { "admin" => Role::Admin, "minor" => Role::Minor, _ => Role::Member } }
pub(crate) fn sharing_name(s: Sharing) -> &'static str { match s { Sharing::Precise => "precise", Sharing::City => "city", Sharing::Paused => "paused" } }
pub(crate) fn sharing_from(s: &str) -> Sharing { match s { "city" => Sharing::City, "paused" => Sharing::Paused, _ => Sharing::Precise } }
fn mailbox_keys(s: &Shared) -> Res<Keys> { SecretKey::from_slice(&s.mailbox()).map(Keys::new).map_err(|_| input("invitation")) }
/// The phone that draws the circle's new secret: the author of the change if an admin, else the admin phone with the lowest id.
fn issuer(s: &State, all: &[Entry]) -> Option<Id> {
    let (author, admins) = (all.iter().find(|e| e.hash == s.epoch_entry)?.author(), s.admin_devices());
    if admins.contains(&author) { Some(author) } else { admins.first().copied() }
}

#[uniffi::export]
impl Node {
    /// Makes this phone's keys. Everything else needs them.
    pub fn create_identity(&self, name: String, label: String, hardware: HardwareKey, features: i64) -> Res<()> {
        let name = name.trim().chars().take(40).collect::<String>();
        if self.has_identity() { return Err(denied("this phone has an identity")) }
        if name.is_empty() || hardware.public_key.len() != 65 { return Err(input("name or hardware key")) }
        let label: String = label.trim().chars().take(40).collect();
        let (user, device) = (SigningKey::from_bytes(&ids::random()), SigningKey::from_bytes(&ids::random()));
        let account = Account::new();
        let now = self.now();
        let cert = sign::make_cert(&user, &device, account.dh_pk(), &hardware.public_key, &self.cfg.platform, &label, features as u64, now);
        sign::check_cert(&cert).ok_or(input("hardware key or platform"))?;
        let (user_pk, sign_pk) = (user.verifying_key().to_bytes(), device.verifying_key().to_bytes());
        let row = me::MeRow {
            user_id: ids::user_id(&user_pk), device_id: ids::device_id(&sign_pk), user_pk, user_sk_box: Some(self.host.wrap(user.to_bytes().to_vec())?), sign_pk, sign_sk_box: self.host.wrap(device.to_bytes().to_vec())?,
            hw_pk: hardware.public_key, hw_alias: hardware.alias, hw_level: hardware.level, revoke_epoch: 1,
        };
        self.write(|t, _| {
            me::create(t, &row, &account, now)?;
            misc::set(t, "name", &name)?;
            misc::set(t, "label", &label)?;
            misc::set(t, "features", &features)?;
            Ok(misc::set(t, "cert", &hex(&cert.encode_to_vec()))?)
        })?;
        self.start()
    }
    pub fn myself(&self) -> Res<Myself> {
        Ok(self.store.read(|c| {
            let m = me::load(c)?.ok_or(circle_store::StoreError::NotFound("identity"))?;
            Ok(Myself { user: hex(&m.user_id), device: hex(&m.device_id), name: misc::get(c, "name")?.unwrap_or_default(), label: misc::get(c, "label")?.unwrap_or_default(), key_level: m.hw_level, first_phone: m.user_sk_box.is_some() })
        })?)
    }

    pub fn create_circle(&self, name: String, relays: Vec<String>) -> Res<String> {
        let me = self.me()?;
        let name: String = name.trim().chars().take(40).collect();
        let relays = if relays.is_empty() { self.cfg.relays.clone() } else { relays };
        if name.is_empty() || relays.is_empty() || relays.len() > 5 { return Err(input("name or relays")) }
        self.write_sync(|t, fx| {
            let g = op::Genesis { salt: ids::random::<16>().to_vec(), name, cert: Some(self.my_cert(t)?), display_name: misc::get(t, "name")?.unwrap_or_default(), relays };
            let e = Entry::write(&me.sign, None, self.now(), Op::Genesis(g));
            let s = self.settle(t, fx, &me, &[e])?;
            Ok(hex(&s.circle_id))
        })
    }
    pub fn circles(&self) -> Res<Vec<CircleInfo>> {
        let me = self.me()?;
        let links: BTreeMap<Id, &'static str> = self.mem.lock().conns.iter().filter_map(|(d, v)| Some((*d, v.iter().filter(|c| c.is_open()).map(|c| c.route()).min()?))).collect();
        let now = self.now();
        Ok(self.store.read(|c| circle::circles(c)?.into_iter().map(|k| {
            let people = circle::members(c, &k.id)?.into_iter().map(|m| {
                let mine = m.user_id == me.user;
                let mut phones: Vec<Phone> = circle::peers_of_user(c, &m.user_id)?.into_iter().map(|p| Ok(Phone {
                    device: hex(&p.device_id), label: p.label, platform: p.platform, features: p.features as i64, seen_ms: p.last_seen.unwrap_or(0), me: false,
                    link: links.get(&p.device_id).copied().unwrap_or("").into(), waiting: queue::waiting_for(c, &p.device_id)? as i32 })).collect::<Result<_, circle_store::StoreError>>()?;
                if mine { phones.insert(0, Phone { device: hex(&me.device), label: misc::get(c, "label")?.unwrap_or_default(), platform: self.cfg.platform.clone(), features: misc::get(c, "features")?.unwrap_or(0), seen_ms: now as i64, me: true, link: String::new(), waiting: 0 }); }
                let (mode, until, bot) = circle::sharing(c, &k.id, &m.user_id, now)?;
                Ok(Person { user: hex(&m.user_id), me: mine, role: role(&m.role), verified: m.verified_at.is_some() || mine, blocked: m.blocked, sharing: sharing_from(&mode), sharing_until_ms: until.unwrap_or(0) as i64, bot, phones, name: m.name })
            }).collect::<Result<_, circle_store::StoreError>>()?;
            Ok(CircleInfo { id: hex(&k.id), role: role(&k.my_role), relays: circle::circle_relays(c, &k.id)?, people, ready: k.has_secret(), name: k.name })
        }).collect())?)
    }

    /// A link for a QR code (in person, ten minutes) or for a message (24 hours, not verified). Works once.
    pub fn invite(&self, circle: String, in_person: bool, own_phone: bool, new_role: Role) -> Res<Invitation> {
        let (me, k, now) = (self.me()?, id(&circle)?, self.now());
        let secret: [u8; 32] = ids::random();
        let until = now + if in_person { invite::IN_PERSON_MS } else { invite::FROM_AFAR_MS };
        let i = self.write(|t, fx| {
            let c = circle::circle(t, &k)?;
            if own_phone && me::load(t)?.is_none_or(|m| m.user_sk_box.is_none()) { return Err(denied("only the first phone can add another")) }
            if !own_phone && c.my_role != "admin" { return Err(denied("only admins invite")) }
            let role = match new_role { Role::Admin => "admin", Role::Member => "member", Role::Minor => "minor" };
            circle::add_invite(t, &circle::OpenInvite { secret, circle: k, role: role.into(), in_person, own_phone, expires_at: until, used_by: None })?;
            fx.wants = true;
            Ok(pb::Invite { circle_id: k.to_vec(), circle_name: c.name, inviter_name: misc::get(t, "name")?.unwrap_or_default(), user_pk: me.user_pk.to_vec(), sign_pk: me.sign.verifying_key().to_bytes().to_vec(),
                relays: circle::circle_relays(t, &k)?, lan: vec![], secret: secret.to_vec(), until_ms: until, in_person, own_phone })
        })?;
        let link = invite::to_link(&pb::Invite { lan: if in_person { self.lan_addr().into_iter().collect() } else { vec![] }, ..i });
        self.set_timer(Timer::Relays, until);
        Ok(Invitation { link, until_ms: until as i64 })
    }
    /// What an invitation says, before the owner accepts it.
    pub fn read_invite(&self, link: String) -> Res<InviteInfo> {
        let i = invite::from_link(&link).ok_or(input("invitation"))?;
        Ok(InviteInfo { circle: i.circle_name, inviter: i.inviter_name, own_phone: i.own_phone, in_person: i.in_person, expired: i.until_ms < self.now() })
    }
    /// Asks to join. The answer comes as a notice, at the latest when the inviter's phone is online again.
    pub fn join(&self, link: String) -> Res<()> {
        let (me, now) = (self.me()?, self.now());
        let i = invite::from_link(&link).ok_or(input("invitation"))?;
        if i.until_ms < now { return Err(Fail::Refused { why: "expired".into() }) }
        self.write(|t, fx| {
            let mine = circle::circles(t)?;
            if mine.iter().any(|c| c.id[..] == i.circle_id[..]) { return Err(Fail::Refused { why: "already in this circle".into() }) }
            if i.own_phone && !mine.is_empty() { return Err(Fail::Refused { why: "this phone already belongs to a circle".into() }) }
            let mut a = me::account(t)?;
            let cert = if i.own_phone {
                sign::half_cert(&ids::key32(&i.user_pk).ok_or(input("invitation"))?, &me.sign, a.dh_pk(), &me.hw_pk, &self.cfg.platform, &misc::get::<String>(t, "label")?.unwrap_or_default(), misc::get::<i64>(t, "features")?.unwrap_or(0) as u64, now)
            } else { self.my_cert(t)? };
            let r = pb::JoinRequest { cert: Some(cert), display_name: misc::get(t, "name")?.unwrap_or_default(), one_time_key: a.one_time_keys(1).pop().unwrap_or_default(), fallback_key: vec![], inbox_pk: me::relay_key(t, me::Use::Inbox, now)?.public_key().to_bytes().to_vec() };
            me::save_account(t, &a)?;
            let r = pb::JoinRequest { fallback_key: self.fallback(t)?, ..r };
            let env = pb::Envelope::new(None, now, 0, Body::JoinRequest(r));
            let mut all: Vec<Joining> = misc::get(t, "joins")?.unwrap_or_default();
            all.retain(|j| j.link != link);
            all.push(Joining { name: i.circle_name.clone(), link, request: hex(&env.encode_to_vec()), until: i.until_ms, tries: 0 });
            misc::set(t, "joins", &all)?;
            fx.wants = true;
            fx.then(|n| { let _ = n.resume_joins(); });
            Ok(())
        })
    }
    /// Names of the circles that have not answered yet.
    pub fn joining(&self) -> Vec<String> { self.joins().unwrap_or_default().into_iter().map(|j| j.name).collect() }
    pub fn stop_joining(&self) -> Res<()> { self.write(|t, fx| { fx.wants = true; fx.changed(What::People); Ok(misc::unset(t, "joins")?) }) }

    pub fn leave(&self, circle: String) -> Res<()> {
        let (me, k) = (self.me()?, id(&circle)?);
        self.write_sync(|t, fx| {
            if circle::members(t, &k)?.len() == 1 { circle::forget(t, &k)?; fx.wants = true; fx.changed(What::People); return Ok(()) }
            self.enact(t, fx, &me, &k, Op::MemberRemove(me.user.to_vec()))
        })
    }
    pub fn remove_person(&self, circle: String, user: String) -> Res<()> { self.change(&circle, Op::MemberRemove(id(&user)?.to_vec())) }
    /// A lost or sold phone: out of every circle at once.
    pub fn remove_phone(&self, device: String) -> Res<()> {
        let (me, d) = (self.me()?, id(&device)?);
        self.write_sync(|t, fx| {
            let mut done = false;
            for k in circle::shared_circles(t, &d)? { done |= part(t, || self.enact(t, fx, &me, &k, Op::DeviceRevoke(d.to_vec()))).is_ok(); }
            if done { Ok(()) } else { Err(denied("remove this phone")) }
        })
    }
    pub fn set_role(&self, circle: String, user: String, new_role: Role) -> Res<()> {
        let r = match new_role { Role::Admin => pb::Role::Admin, Role::Member => pb::Role::Member, Role::Minor => pb::Role::Minor };
        self.change(&circle, Op::Role(op::RoleSet { user_id: id(&user)?.to_vec(), role: r as i32 }))
    }
    pub fn rename_circle(&self, circle: String, name: String) -> Res<()> { self.change(&circle, Op::Rename(name.trim().chars().take(40).collect())) }

    /// Sixty digits that are the same on both phones if nobody sits in between.
    pub fn safety_number(&self, user: String) -> Res<String> {
        let (me, u) = (self.me()?, id(&user)?);
        let pk = self.store.read(|c| Ok(c.query_row("SELECT user_pk FROM member WHERE user_id = ? LIMIT 1", [u], |r| r.get::<_, [u8; 32]>(0)).ok()))?.ok_or(missing("person"))?;
        Ok(safety::safety_number(&me.user_pk, &pk))
    }
    /// The owner compared the number, or takes that back.
    pub fn set_verified(&self, user: String, yes: bool) -> Res<()> { let u = id(&user)?; self.write(|t, fx| { fx.changed(What::People); Ok(circle::set_verified(t, &u, yes.then_some(self.now()))?) }) }
    /// Own code for the other phone's camera, and what the camera read there. True: it is who the circle says.
    pub fn verify_code(&self) -> Res<String> { Ok(format!("circle1://verify#{}", hex(&self.me()?.user_pk))) }
    pub fn verify_scan(&self, code: String) -> Res<String> {
        let pk = code.trim().strip_prefix("circle1://verify#").and_then(|h| hex::decode(h).ok()).and_then(|b| ids::key32(&b)).ok_or(input("code"))?;
        let u = ids::user_id(&pk);
        let name = self.store.read(|c| circle::name_of(c, &u))?.ok_or(missing("person"))?.0;
        self.set_verified(hex(&u), true)?;
        Ok(name)
    }
    /// Nothing from this person is shown, and nothing goes to them. They see a paused position, not a reason.
    pub fn block(&self, user: String, on: bool) -> Res<()> {
        let u = id(&user)?;
        self.write(|t, fx| {
            let now = self.now();
            if on { self.announce_sharing(t, fx, Some(&u), true)?; }
            circle::set_blocked(t, &u, on.then_some(now))?;
            if on {
                grants::revoke_user(t, &u, 0, now)?;
                for k in circle::circles(t)? { ratchets::retire_group(t, &k.id, now)?; }
                let phones = circle::peers_of_user(t, &u)?;
                fx.then(move |n| for p in phones { n.cut(&p.device_id, "owner_stop"); });
            } else { self.basic_grants(t, fx)?; self.announce_sharing(t, fx, Some(&u), false)?; }
            fx.wants = true;
            fx.changed(What::People);
            Ok(())
        })
    }

    /// The push service gave this phone a new address. Peers get it sealed, so only the gateway can read it.
    pub fn set_push_tokens(&self, tokens: Vec<PushToken>) -> Res<()> {
        let new = self.write(|t, _| { let old: Option<Vec<PushToken>> = misc::get(t, "push")?; let new = old.as_ref() != Some(&tokens); if new { misc::set(t, "push", &tokens)?; } Ok(new) })?;
        if new && self.has_identity() { self.refresh_gateway(true); }
        Ok(())
    }
}
/// The readable part of an invitation.
#[derive(uniffi::Record, Clone, Debug)]
pub struct InviteInfo { pub circle: String, pub inviter: String, pub own_phone: bool, pub in_person: bool, pub expired: bool }

#[uniffi::export(async_runtime = "tokio")]
impl Node {
    /// Changes the relays of a circle. Each new one is tried first: it must keep a message for its receiver only.
    pub async fn set_relays(&self, circle: String, relays: Vec<String>) -> Res<()> {
        let k = id(&circle)?;
        if relays.is_empty() || relays.len() > 5 { return Err(input("one to five relays")) }
        let old = self.store.read(|c| circle::circle_relays(c, &k))?;
        for r in relays.iter().filter(|r| !old.contains(r)) { relay::probe(&self.web, r).await.map_err(|e| Fail::Refused { why: format!("{r}: {e}") })?; }
        self.change(&circle, Op::Relays(op::RelaySet { relays }))
    }
}

impl Node {
    pub(crate) fn my_cert(&self, c: &Db) -> Res<pb::SignedCert> {
        let h: String = misc::get(c, "cert")?.ok_or(missing("certificate"))?;
        hex::decode(h).ok().and_then(|b| pb::SignedCert::decode(b.as_slice()).ok()).ok_or(missing("certificate"))
    }
    /// This phone's fallback key, renewed weekly.
    fn fallback(&self, t: &Db) -> Res<Vec<u8>> {
        let now = self.now();
        if let Some((k, at)) = misc::get::<(String, u64)>(t, "fallback")? && now < at + 7 * DAY && let Ok(k) = hex::decode(k) { return Ok(k) }
        let mut a = me::account(t)?;
        let k = a.new_fallback();
        me::save_account(t, &a)?;
        misc::set(t, "fallback", &(hex(&k), now))?;
        Ok(k)
    }

    // -------------------------------------------------------------- the membership log
    fn change(&self, circle: &str, op: Op) -> Res<()> { let (me, k) = (self.me()?, id(circle)?); self.write_sync(|t, fx| self.enact(t, fx, &me, &k, op)) }
    /// Writes one entry and tells everyone, first of all those it removes.
    pub(crate) fn enact(&self, t: &Db, fx: &mut Fx, me: &Me, circle: &Id, op: Op) -> Res<()> {
        let mut all = circle::entries(t, circle)?;
        let (e, next) = log::append(&me.sign, &all, self.now(), op)?;
        for p in circle::peers_of_circle(t, circle)?.iter().filter(|p| !next.devices.contains_key(&p.device_id)) {
            let sent = part(t, || {
                let id = self.post(t, fx, &p.device_id, Some(*circle), Body::CircleEntry(e.wire()), Post::control())?;
                let o = queue::due(t, self.now(), 10_000)?.into_iter().find(|o| o.msg_id == id).ok_or(missing("message"))?;
                Ok(queue::seal(t, &me.device, &o, self.now())?)                       // while the phone still counts as known
            });
            if let Err(e) = sent { ::log::info!("a removed phone was not told: {e}"); }
        }
        all.push(e.clone());
        let s = self.settle(t, fx, me, &all)?;
        if s.epoch_entry != e.hash || issuer(&s, &all) != Some(me.device) {
            for p in circle::peers_of_circle(t, circle)? { self.post(t, fx, &p.device_id, Some(*circle), Body::CircleEntry(e.wire()), Post::control())?; }
        }
        Ok(())
    }

    /// Computes the circle from its log, stores it, and does everything that follows from the difference.
    fn settle(&self, t: &Db, fx: &mut Fx, me: &Me, all: &[Entry]) -> Res<State> {
        let now = self.now();
        let s = log::resolve(all)?;
        let k = s.circle_id;
        let first = circle::circle(t, &k).is_err();
        let before: Vec<Id> = circle::peers_of_circle(t, &k)?.into_iter().map(|p| p.device_id).collect();
        let ch = circle::save_state(t, &s, (&me.user, &me.device), now)?;
        for e in all { circle::add_entry(t, &k, e, now)?; }
        (fx.wants, fx.pump) = (true, true);
        fx.changed(What::People);
        let mut n = Notice::new(NoticeKind::Joined, Level::Normal, format!("people:{}", hex(&k)), now);
        (n.circle, n.what) = (hex(&k), s.name.clone());

        if ch.i_am_out {
            for d in &before { if circle::shared_circles(t, d)?.is_empty() { self.lose(t, fx, d)?; } }
            fx.notify(Notice { kind: NoticeKind::YouAreOut, ..n });
            fx.then(|n| n.sooner(Timer::Forget, n.now() + 2 * MINUTE));
            return Ok(s)
        }
        for d in &ch.gone_devices { self.lose(t, fx, d)?; }
        if !(ch.left.is_empty() && ch.gone_devices.is_empty()) && !first {
            // What a removed phone knew must be worth nothing: broadcast key, inbox and push handles are replaced too.
            ratchets::retire_group(t, &k, now)?;
            me::new_relay_key(t, me::Use::Inbox, now)?;
            self.tell_all(t, fx)?;
        }
        if ch.new_epoch {
            let me_issues = issuer(&s, all) == Some(me.device);
            if me_issues { circle::add_secret(t, &k, &s.epoch_entry, &me.device, &ids::random(), now)?; }
            let author = issuer(&s, all).unwrap_or(me.device);
            circle::choose_secret(t, &k, &s.epoch_entry, &author)?;
            if me_issues { for p in circle::peers_of_circle(t, &k)? { self.send_secret(t, fx, &k, &p.device_id)?; } }
            fx.then(|n| n.advertise());
        }
        for d in &ch.new_devices { self.send_addresses(t, fx, d, Some(k), false)?; }
        self.basic_grants(t, fx)?;
        for d in ch.new_devices.iter().filter(|_| !first) { self.greet(t, fx, &k, d)?; }

        // Tell the owner in words.
        if first { if s.members.len() > 1 { n.user = hex(&me.user); fx.notify(n); } return Ok(s) }
        let tell = |fx: &mut Fx, kind, u: &Id, who: String, what: Option<String>| fx.notify(Notice { kind, key: format!("people:{}:{}", hex(&k), hex(u)), user: hex(u), who, what: what.unwrap_or(s.name.clone()), ..n.clone() });
        for u in ch.joined.iter().filter(|u| **u != me.user) { tell(fx, NoticeKind::Joined, u, s.members[u].name.clone(), None); }
        for u in &ch.left { let who = t.query_row("SELECT display_name FROM member WHERE circle_id = ? AND user_id = ?", (k, u), |r| r.get(0)).unwrap_or_default(); tell(fx, NoticeKind::Left, u, who, None); }
        for d in &ch.new_devices { let x = &s.devices[d].cert; if !ch.joined.contains(&x.user_id) { tell(fx, NoticeKind::NewPhone, &x.user_id, s.members[&x.user_id].name.clone(), Some(x.label.clone())); } }
        Ok(s)
    }
    /// A phone that no circle lists any more.
    fn lose(&self, t: &Db, fx: &mut Fx, d: &Id) -> Res<()> {
        t.execute("UPDATE capability_grant SET revoked_at = ? WHERE holder_dev = ? AND revoked_at IS NULL", (self.now() as i64, d)).map_err(circle_store::StoreError::from)?;
        t.execute("DELETE FROM held_token WHERE issuer_dev = ?", [d]).map_err(circle_store::StoreError::from)?;
        t.execute("DELETE FROM outbox WHERE to_dev = ? AND frame IS NULL", [d]).map_err(circle_store::StoreError::from)?;
        let d = *d;
        fx.then(move |n| n.cut(&d, "peer_left"));
        Ok(())
    }
    /// The entry that opened the current epoch, with the secret that belongs to it.
    fn send_secret(&self, t: &Db, fx: &mut Fx, circle: &Id, to: &Id) -> Res<()> {
        let all = circle::entries(t, circle)?;
        let s = log::resolve(&all)?;
        let k = circle::circle(t, circle)?;
        let Some(e) = all.iter().find(|e| e.hash == s.epoch_entry) else { return Ok(()) };
        self.post(t, fx, to, Some(*circle), Body::CircleEntry(pb::CircleEntry { epoch_secret: k.secret.to_vec(), ..e.wire() }), Post::control())?;
        Ok(())
    }
    pub(crate) fn on_entry(&self, t: &Db, fx: &mut Fx, m: &Msg, w: &pb::CircleEntry) -> Res<()> {
        let (me, k) = (self.me()?, m.circle()?);
        let e = Entry::parse(w)?;
        let mut all = circle::entries(t, &k)?;
        let state = if all.iter().any(|x| x.hash == e.hash) { log::resolve(&all)? } else { all.push(e.clone()); self.settle(t, fx, &me, &all)? };
        // Only admins hand out secrets, and only the one of the newest change counts.
        if w.epoch_secret.len() == 32 && w.epoch_secret != [0; 32] && state.is_admin(m.user()) && circle::circle(t, &k).is_ok() {
            circle::add_secret(t, &k, &e.hash, m.dev(), &ids::key32(&w.epoch_secret).unwrap(), m.now)?;
            let author = issuer(&state, &all).unwrap_or(*m.dev());
            circle::choose_secret(t, &k, &state.epoch_entry, &author)?;
            fx.wants = true;
            fx.changed(What::People);
            fx.then(|n| { n.advertise(); n.publish_slots(true); });
        }
        fx.then(|n| n.retry_waiting());
        Ok(())
    }
    /// Two phones with the same value hold the same log and the same secret.
    fn log_mark(&self, t: &Db, circle: &Id) -> Res<Vec<u8>> { let k = circle::circle(t, circle)?; Ok(ids::sha256(&[&k.head, &k.secret]).to_vec()) }

    // -------------------------------------------------------------- how others reach this phone
    /// Fresh keys, relays, addresses and push handles for one phone.
    pub(crate) fn send_addresses(&self, t: &Db, fx: &mut Fx, to: &Id, circle: Option<Id>, want: bool) -> Res<()> {
        let now = self.now();
        let fallback_key = self.fallback(t)?;
        let mut a = me::account(t)?;
        let one_time_keys = a.one_time_keys(5);
        me::save_account(t, &a)?;
        let k = match circle { Some(k) => Some(k), None => self.shared(t, to)? };
        let e = pb::EndpointInfo {
            inbox_pk: me::relay_key(t, me::Use::Inbox, now)?.public_key().to_bytes().to_vec(), inbox_until_ms: now + 9 * DAY, relays: circle::relays(t)?.into_iter().map(|r| r.0).take(6).collect(),
            handles: self.handles(t)?, one_time_keys, lan: self.lan_addr().into_iter().collect(), fallback_key, log_head: match &k { Some(k) => self.log_mark(t, k).unwrap_or_default(), None => vec![] }, endpoint: 0, dh_pk: vec![], want,
        };
        self.post(t, fx, to, k, Body::Endpoints(e), Post::control().merge("addresses"))?;
        Ok(())
    }
    pub(crate) fn ask_addresses(&self, t: &Db, fx: &mut Fx, to: &Id) -> Res<()> { self.send_addresses(t, fx, to, None, true) }
    pub(crate) fn tell_all(&self, t: &Db, fx: &mut Fx) -> Res<()> {
        for p in circle::peers(t)? { if !circle::shared_circles(t, &p.device_id)?.is_empty() { self.send_addresses(t, fx, &p.device_id, None, false)?; } }
        misc::set(t, "told", &self.now())?;
        fx.wants = true;
        Ok(())
    }
    pub(crate) fn on_addresses(&self, t: &Db, fx: &mut Fx, m: &Msg, e: &pb::EndpointInfo) -> Res<()> {
        circle::save_endpoint_info(t, m.dev(), e, m.now)?;
        queue::try_now(t, m.dev(), m.now)?;
        fx.pump = true;
        if let Some(k) = m.circle && e.log_head.len() == 32 && e.log_head != self.log_mark(t, &k)? && self.mem.lock().once(m.dev(), "log", 5 * MINUTE, m.now) {
            // One of the two lacks something: send the whole log and ask for theirs.
            let c = circle::circle(t, &k)?;
            for x in circle::entries(t, &k)? { self.post(t, fx, m.dev(), Some(k), Body::CircleEntry(x.wire()), Post::control().merge(format!("log:{}", hex(&x.hash[..8]))))?; }
            if c.my_role == "admin" && c.has_secret() { self.send_secret(t, fx, &k, m.dev())?; }
            self.send_addresses(t, fx, m.dev(), Some(k), false)?;
        } else if e.want && self.mem.lock().once(m.dev(), "want", MINUTE, m.now) { self.send_addresses(t, fx, m.dev(), m.circle, false)?; }
        Ok(())
    }
    /// Weekly and after a few days without news: new inbox key, new fallback key, new push handles.
    pub(crate) fn renew_keys(&self, t: &Db, fx: &mut Fx) -> Res<()> {
        let old = misc::get::<u64>(t, "told")?.is_none_or(|at| at + 3 * DAY < self.now());
        if me::rotate_relay_keys(t, self.now())? || old { self.tell_all(t, fx)?; }
        // An admin steps in if the phone that should have drawn the newest secret stays silent.
        let me = self.me()?;
        for k in circle::circles(t)?.iter().filter(|k| k.my_role == "admin" && !k.has_secret()) {
            let s = log::resolve(&circle::entries(t, &k.id)?)?;
            circle::add_secret(t, &k.id, &s.epoch_entry, &me.device, &ids::random(), self.now())?;
            circle::choose_secret(t, &k.id, &s.epoch_entry, &me.device)?;
            for p in circle::peers_of_circle(t, &k.id)? { self.send_secret(t, fx, &k.id, &p.device_id)?; }
        }
        Ok(())
    }
    pub(crate) fn forget_left_circles(&self, t: &Db) -> Res<()> {
        let gone: Vec<(Id, bool)> = t.prepare("SELECT circle_id, left_at < ? OR NOT EXISTS (SELECT 1 FROM outbox WHERE state = 'queued' AND kind = 10) FROM circle WHERE left_at IS NOT NULL").and_then(|mut s| s.query_map([(self.now() - DAY) as i64], |r| Ok((r.get(0)?, r.get(1)?)))?.collect()).map_err(circle_store::StoreError::from)?;
        for (k, done) in &gone { if *done { circle::forget(t, k)?; } }
        if gone.iter().any(|g| !g.1) { self.sooner(Timer::Forget, self.now() + 10 * MINUTE); }
        Ok(())
    }

    // -------------------------------------------------------------- push handles
    pub(crate) fn handles(&self, c: &Db) -> Res<Vec<pb::PushHandle>> {
        let (Some(tokens), Some(pk)) = (misc::get::<Vec<PushToken>>(c, "push")?, misc::get::<String>(c, "gateway")?.and_then(|h| ids::key32(&hex::decode(h).ok()?))) else { return Ok(vec![]) };
        let until_ms = self.now() + handle::HANDLE_DAYS * DAY;
        Ok(tokens.iter().filter(|t| t.endpoint == 0).filter_map(|t| self.handle(&pk, t, until_ms)).collect())
    }
    pub(crate) fn handle(&self, pk: &[u8; 32], t: &PushToken, until_ms: u64) -> Option<pb::PushHandle> {
        let service = match t.service.as_str() { "fcm" => handle::Service::Fcm, "apns" => handle::Service::Apns, _ => handle::Service::ApnsSandbox };
        let classes: Vec<handle::Class> = t.classes.iter().filter_map(|c| crate::send::class(*c as u8)).collect();
        let sealed = handle::seal(pk, &handle::Handle { service, app: t.app.clone(), token: t.token.clone(), classes, until_s: until_ms / 1000 })?;
        Some(pb::PushHandle { classes: t.classes.clone(), gateway: self.cfg.gateway.clone(), sealed, until_ms })
    }
    /// Fetches the gateway's public key, which changes every month, and hands out new handles.
    pub(crate) fn refresh_gateway(&self, tell: bool) {
        if self.cfg.gateway.is_empty() { return }
        let n = self.arc();
        self.go(async move {
            for wait in [0u64, 5, 60, 600] {
                sleep(Duration::from_secs(wait)).await;
                let Ok((pk, k)) = gateway::keys(&n.web, &n.cfg.gateway).await else { continue };
                let r = n.write(|t, fx| {
                    let new = misc::get::<String>(t, "gateway")?.as_deref() != Some(&hex(&pk));
                    misc::set(t, "gateway", &hex(&pk))?;
                    if new || tell { n.tell_all(t, fx)?; }
                    Ok(())
                });
                if let Err(e) = r { ::log::warn!("push handles: {e}"); }
                return n.set_timer(Timer::Gateway, n.now() + k.renew_after_s.clamp(3_600, 30 * 86_400) * 1000)
            }
            n.set_timer(Timer::Gateway, n.now() + HOUR);
        });
    }

    // -------------------------------------------------------------- joining
    fn joins(&self) -> Res<Vec<Joining>> { Ok(self.store.read(|c| misc::get(c, "joins"))?.unwrap_or_default()) }
    pub(crate) fn expects_stranger(&self) -> bool { self.supporting() }
    /// Sends the request again: often at first, because both people are waiting, then rarely.
    pub(crate) fn resume_joins(&self) -> Res<()> {
        let now = self.now();
        let mut all = self.joins()?;
        if all.is_empty() { return Ok(()) }
        for j in all.iter().filter(|j| j.until <= now) { self.host.event(Event::Notify { notice: Notice { what: j.name.clone(), ..Notice::new(NoticeKind::JoinFailed, Level::Normal, format!("join:{}", j.name), now) } }); }
        all.retain(|j| j.until > now);
        for j in &mut all { j.tries += 1; let (n, j) = (self.arc(), j.clone()); self.go(async move { if let Err(e) = n.ask_to_join(&j).await { ::log::info!("join: {e}"); } }); }
        if let Some(t) = all.iter().map(|j| j.tries).min() { self.set_timer(Timer::Join, now + match t { 0..=3 => 4_000, 4..=12 => 15_000, _ => 5 * MINUTE }); }
        self.write(|t, _| Ok(misc::set(t, "joins", &all)?))?;
        self.refresh_wants();
        Ok(())
    }
    async fn ask_to_join(&self, j: &Joining) -> Res<()> {
        let (me, i) = (self.me()?, invite::from_link(&j.link).ok_or(input("invitation"))?);
        let env = pb::Envelope::decode(hex::decode(&j.request).unwrap_or_default().as_slice()).map_err(|_| input("request"))?;
        let s = Shared::of(&i);
        let f = s.seal(me.device, false, &env);
        let addrs: Vec<_> = i.lan.iter().filter_map(|a| a.parse().ok()).collect();
        if !addrs.is_empty() && let Some(l) = self.dial_stranger(&addrs, &ids::key32(&i.sign_pk).ok_or(input("invitation"))?).await && l.send(&f).await.is_ok() { sleep(Duration::from_secs(2)).await; return Ok(()) }
        let seal = self.write(|t, _| Ok(me::relay_key(t, me::Use::Seal, self.now())?))?;
        let e = relaybox::mail(&seal, &mailbox_keys(&s)?.public_key(), &f, self.now() / 1000).ok_or(input("request"))?;
        self.pool.publish(&i.relays, &e).await;
        Ok(())
    }
    /// A frame under a key from an invitation or a support code.
    pub(crate) fn take_invite(&self, f: &pb::Frame, via: &Via) -> Res<()> {
        for i in self.store.read(|c| circle::open_invites(c, self.now()))? {
            let s = Shared::new(&i.secret, &i.circle);
            if f.session == s.tag() { let env = s.open(false, f).ok_or(denied("invitation"))?; return self.on_join_request(&i, &s, f, &env, via) }
        }
        for j in self.joins()? {
            let i = invite::from_link(&j.link).ok_or(input("invitation"))?;
            let s = Shared::of(&i);
            if f.session == s.tag() { let env = s.open(true, f).ok_or(denied("invitation"))?; return self.on_join_reply(&j, &i, &s, &env) }
        }
        self.take_support(f, via)
    }
    fn on_join_request(&self, i: &circle::OpenInvite, s: &Shared, f: &pb::Frame, env: &pb::Envelope, via: &Via) -> Res<()> {
        let (me, now) = (self.me()?, self.now());
        let Some(Body::JoinRequest(r)) = &env.body else { return Err(input("request")) };
        let half = r.cert.as_ref().ok_or(input("certificate"))?;
        let cert = if i.own_phone {
            let boxed = self.store.read(me::load)?.and_then(|m| m.user_sk_box).ok_or(denied("no person key"))?;
            let user = SigningKey::from_bytes(&self.host.unwrap(boxed)?.try_into().map_err(|_| input("person key"))?);
            sign::vouch(&user, half).and_then(|c| sign::check_cert(&c))
        } else { sign::check_cert(half) }.ok_or(input("certificate"))?;
        if f.from_dev != cert.device_id { return Err(denied("sender")) }
        let done = self.write_sync(|t, fx| {
            if !circle::use_invite(t, &i.secret, &cert.device_id)? && i.used_by.is_some_and(|u| u != cert.device_id) { return Err(Fail::Refused { why: "used".into() }) }
            let circles: Vec<Id> = if i.own_phone { circle::circles(t)?.iter().map(|k| k.id).collect() } else { vec![i.circle] };
            let mut entries = vec![];
            for k in circles {
                if !log::resolve(&circle::entries(t, &k)?)?.devices.contains_key(&cert.device_id) {
                    let (c, fallback_key, inbox_pk) = (Some(cert.signed.clone()), r.fallback_key.clone(), r.inbox_pk.clone());
                    let op = if i.own_phone { Op::DeviceAdd(op::DeviceAdd { cert: c, fallback_key, inbox_pk }) }
                             else { Op::MemberAdd(op::MemberAdd { cert: c, display_name: r.display_name.trim().chars().take(40).collect(), role: misc::role_from(&i.role) as i32, fallback_key, inbox_pk }) };
                    self.enact(t, fx, &me, &k, op)?;
                    if r.one_time_key.len() == 32 { circle::set_endpoint(t, &cert.device_id, "one_time_key", &r.one_time_key, 0, 0, None)?; }
                    if i.in_person { circle::set_verified(t, &cert.user_id, Some(now))?; }
                }
                entries.extend(circle::entries(t, &k)?);
            }
            Ok(entries)
        });
        // The answer: the whole log, cut into parts that fit a relay event.
        let mut parts: Vec<pb::JoinReply> = vec![];
        match done {
            Err(e) => parts.push(pb::JoinReply { denied: e.to_string(), parts: 1, ..Default::default() }),
            Ok(all) => {
                parts.push(pb::JoinReply::default());
                for e in all { let w = e.wire(); if parts.last().is_some_and(|p| p.encoded_len() + w.encoded_len() > PART && !p.log.is_empty()) { parts.push(pb::JoinReply::default()); } parts.last_mut().unwrap().log.push(w); }
                let n = parts.len() as u32;
                for (i, p) in parts.iter_mut().enumerate() { (p.part, p.parts) = (i as u32, n); }
            }
        }
        let frames: Vec<pb::Frame> = parts.into_iter().map(|p| s.seal(me.device, true, &pb::Envelope::new(None, now, 0, Body::JoinReply(p)))).collect();
        let to = circle_crypto::nostr::prelude::PublicKey::from_slice(&r.inbox_pk).map_err(|_| input("inbox"))?;
        let (n, direct, circle) = (self.arc(), Self::via_stranger(via), i.circle);
        self.go(async move {
            if let Some(l) = direct { for f in &frames { if l.send(f).await.is_err() { break } } return }
            let r = n.write(|t, _| Ok((me::relay_key(t, me::Use::Seal, n.now())?, circle::circle_relays(t, &circle)?)));
            if let Ok((seal, urls)) = r { for f in &frames { if let Some(e) = relaybox::mail(&seal, &to, f, n.now() / 1000) { n.pool.publish(&urls, &e).await; } } }
        });
        Ok(())
    }
    fn on_join_reply(&self, j: &Joining, i: &pb::Invite, s: &Shared, env: &pb::Envelope) -> Res<()> {
        let Some(Body::JoinReply(r)) = &env.body else { return Err(input("reply")) };
        let (me, now) = (self.me()?, self.now());
        let done = |t: &Db| -> Res<()> { let mut all: Vec<Joining> = misc::get(t, "joins")?.unwrap_or_default(); all.retain(|x| x.link != j.link); Ok(misc::set(t, "joins", &all)?) };
        if !r.denied.is_empty() {
            return self.write(|t, fx| { fx.notify(Notice { what: j.name.clone(), text: r.denied.clone(), ..Notice::new(NoticeKind::JoinFailed, Level::Normal, format!("join:{}", j.name), now) }); fx.wants = true; done(t) })
        }
        let log: Vec<pb::CircleEntry> = {
            let mut m = self.mem.lock();
            let p = m.parts.entry(s.tag()).or_default();
            if r.parts == 0 || r.parts > 64 { return Err(input("reply")) }
            p.insert(r.part, r.clone());
            if (0..r.parts).any(|n| !p.contains_key(&n)) { return Ok(()) }
            m.parts.remove(&s.tag()).unwrap().into_values().flat_map(|p| p.log).collect()
        };
        let mut circles: BTreeMap<Id, Vec<Entry>> = BTreeMap::new();
        for e in &log { let e = Entry::parse(e)?; let k = ids::id(&e.body.circle_id).unwrap_or_else(|| ids::id(&e.hash[..16]).unwrap()); circles.entry(k).or_default().push(e); }
        // The log must come from the person whose key was in the code.
        let (user_pk, wanted) = (ids::key32(&i.user_pk).ok_or(input("invitation"))?, ids::id(&i.circle_id).ok_or(input("invitation"))?);
        let inviter = ids::user_id(&user_pk);
        let state = log::resolve(circles.get(&wanted).ok_or(denied("another circle"))?)?;
        let right = state.circle_id == wanted && state.members.get(&inviter).is_some_and(|m| m.user_pk == user_pk) && (i.own_phone || state.is_admin(&inviter));
        let mine = state.devices.get(&me.device).ok_or(denied("this phone is not in the log"))?.cert.clone();
        if !right { return Err(denied("the inviter is not in the log")) }
        let me = Arc::new(Me { user: mine.user_id, device: me.device, user_pk: mine.user_pk, sign: me.sign.clone(), hw_pk: me.hw_pk.clone() });
        self.write_sync(|t, fx| {
            if i.own_phone { me::set_user(t, &me.user, &me.user_pk)?; misc::set(t, "cert", &hex(&mine.signed.encode_to_vec()))?; misc::set(t, "name", &state.members[&me.user].name)?; }
            for all in circles.values() { part(t, || self.settle(t, fx, &me, all).map(|_| ()))?; }
            if i.in_person { circle::set_verified(t, &inviter, Some(now))?; }
            done(t)
        })?;
        self.load_me()?;
        self.retry_waiting();
        Ok(())
    }

    // -------------------------------------------------------------- what the relays shall deliver
    pub(crate) fn refresh_wants(&self) {
        if !self.has_identity() { return }
        let now = self.now();
        let joins: Vec<pb::Invite> = self.joins().unwrap_or_default().iter().filter_map(|j| invite::from_link(&j.link)).collect();
        let r = self.store.read(|c| {
            let (mut relays, mut boxes, mut slots) = (circle::relays(c)?, me::inbox_keys(c)?, vec![]);
            let invites = circle::open_invites(c, now)?;
            for i in &invites { if let Ok(k) = mailbox_keys(&Shared::new(&i.secret, &i.circle)) { boxes.push(k); } }
            for u in joins.iter().flat_map(|i| &i.relays) { if !relays.iter().any(|r| r.0 == *u) { relays.push((u.clone(), 0)); } }
            let days = [now - DAY, now, now + 10 * MINUTE].map(derive::day);
            for k in circle::circles(c)? { for s in circle::recent_secrets(c, &k.id, now)? {
                let keys = derive::EpochKeys::new(&s, &k.id);
                for p in circle::peers_of_circle(c, &k.id)? { if !circle::is_blocked(c, &p.user_id)? { for (i, d) in days.iter().enumerate() { if !days[..i].contains(d) { slots.push((keys.slot(&p.device_id, *d), k.id, p.device_id)); } } } }
            } }
            Ok((relays, boxes, slots, invites.iter().any(|i| i.used_by.is_none())))
        });
        let Ok((mut relays, mut boxes, slots, inviting)) = r else { return };
        if boxes.is_empty() { let _ = self.write(|t, _| Ok(me::new_relay_key(t, me::Use::Inbox, now)?)).map(|k| boxes.push(k)); }
        self.support_wants(&mut relays, &mut boxes);
        let online = {
            let mut m = self.mem.lock();
            let online = m.net != Net::Offline && (m.mode != Mode::Asleep || m.syncing > 0 || inviting || !joins.is_empty());
            if !online { m.caught.clear(); m.catching.clear(); }
            m.boxes = boxes.clone();
            m.slots = slots.iter().map(|s| (s.0.public_key().to_bytes(), s.clone())).collect();
            online
        };
        let _g = self.enter();
        self.pool.set(Wants { online, relays, inbox: boxes, slots: slots.into_iter().map(|s| s.0).collect() });
        self.sooner(Timer::Relays, (now / DAY + 1) * DAY + 1000);
    }
    /// Ends every direct link and session with a phone.
    pub(crate) fn cut(&self, dev: &Id, reason: &str) {
        let v: Vec<Arc<Conn>> = self.mem.lock().conns.remove(dev).unwrap_or_default();
        self.end_sessions_with(dev, reason);
        for c in v { self.drop_conn(&c); }
    }
}

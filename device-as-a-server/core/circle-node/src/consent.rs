//! Permissions: what each phone may ask of this one, what this phone may ask of others, and the log of all of it.
use crate::{api::*, links::Conn, node::*, recv::Msg, send::Post};
use circle_proto::{ids, pb, sign, token::{self, Claims, Judge, Limits}, Body, Id, Message};
use circle_store::{audit, circle, grants, me, misc, safety, track, Db};
use serde_json::{json, Value};
use std::{collections::BTreeMap, sync::Arc};

/// Every member gives these when joining: see me on the map, see my battery, make my phone ring.
pub(crate) const BASIC: [&str; 3] = ["loc.live", "health.read", "ring"];

/// One kind of access. Off by default, except the basic ones.
#[derive(uniffi::Record, Clone, Debug)]
pub struct ScopeInfo { pub scope: String, /** 0 basic, 1 personal, 2 sensitive, 3 live sensor or control */ pub tier: i32, pub on: bool, pub max_days: i32, /** a tap on this phone starts every session */ pub tap: bool }
/// A right with its limits. 0 and empty mean: no limit.
#[derive(uniffi::Record, Clone, Debug, Default, PartialEq)]
pub struct Right { pub scope: String, /** ids of shared folders */ pub folders: Vec<String>, pub lan_only: bool, pub mb_per_day: i32, pub minutes: i32 }
/// Sign each entry with the phone's hardware key after a biometric check, then call `finish_grant`.
#[derive(uniffi::Record, Clone, Debug)]
pub struct GrantDraft { pub id: String, /** empty: nothing sensitive, no signature needed */ pub to_sign: Vec<Vec<u8>> }
/// One line of "Who can see me".
#[derive(uniffi::Record, Clone, Debug)]
pub struct GrantInfo { pub id: String, pub device: String, pub phone: String, pub user: String, pub who: String, pub rights: Vec<Right>, /** comes with membership */ pub basic: bool, pub since_ms: i64, pub until_ms: i64, pub last_used_ms: i64 }
#[derive(uniffi::Record, Clone, Debug)]
pub struct AuditLine { pub seq: i64, pub at_ms: i64, /** empty: the owner */ pub who: String, pub phone: String, pub session: String, pub action: String, /** JSON */ pub detail: String }

const NIGHT: std::ops::Range<i64> = 6 * 60..23 * 60;

fn limits(r: &Right) -> Res<Limits> {
    Ok(Limits { folders: r.folders.iter().map(|f| hex::decode(f).ok().filter(|b| b.len() == 8).ok_or(input("folder"))).collect::<Res<_>>()?, lan_only: r.lan_only, bytes_per_day: (r.mb_per_day > 0).then_some(r.mb_per_day as u64 * 1_000_000), minutes: (r.minutes > 0).then_some(r.minutes as u32) })
}
fn right(scope: &str, l: &Limits) -> Right { Right { scope: scope.into(), folders: l.folders.iter().map(|f| hex(f)).collect(), lan_only: l.lan_only, mb_per_day: l.bytes_per_day.map_or(0, |b| (b / 1_000_000) as i32), minutes: l.minutes.unwrap_or(0) as i32 } }

#[uniffi::export]
impl Node {
    pub fn scopes(&self) -> Res<Vec<ScopeInfo>> { Ok(self.store.read(grants::scopes)?.into_iter().map(|s| ScopeInfo { scope: s.name, tier: s.tier as i32, on: s.enabled, max_days: (s.max_ttl_ms / DAY) as i32, tap: s.tap }).collect()) }
    /// The owner's own switch, which no other phone can reach. For sensitive scopes the app checks first that it is the owner.
    pub fn set_scope(&self, scope: String, on: bool) -> Res<()> {
        let now = self.now();
        self.write(|t, fx| {
            let old = grants::scope(t, &scope)?.ok_or(missing("scope"))?;
            if old.enabled == on { return Ok(()) }
            grants::set_scope(t, &scope, on, now)?;
            audit::append(t, now, None, None, if on { "scope_on" } else { "scope_off" }, json!({ "scope": scope }))?;
            fx.changed(What::Access);
            let s = scope.clone();
            fx.then(move |n| { if !on { n.end_sessions_using(&s); } if s == "loc.live" { n.publish_slots(false); } });
            Ok(())
        })
    }

    /// A standing permission for one or more phones, usually all phones of one person.
    pub fn prepare_grant(&self, devices: Vec<String>, rights: Vec<Right>, days: i32) -> Res<GrantDraft> {
        let (me, now) = (self.me()?, self.now());
        if devices.is_empty() || rights.is_empty() || days < 1 { return Err(input("permission")) }
        let (claims, sensitive) = self.store.read(|c| {
            let mut max = u64::MAX;
            let (mut scopes, mut sensitive) = (BTreeMap::new(), false);
            for r in &rights {
                let Some(s) = grants::scope(c, &r.scope)? else { return Ok(Err(missing("scope"))) };
                if !s.enabled { return Ok(Err(denied(format!("{} is switched off", r.scope)))) }
                (max, sensitive) = (max.min(s.max_ttl_ms), sensitive || s.tier >= 2);
                match limits(r) { Ok(l) => scopes.insert(r.scope.clone(), l), Err(e) => return Ok(Err(e)) };
            }
            let epoch = me::load(c)?.map_or(1, |m| m.revoke_epoch);
            let mut v = vec![];
            for d in &devices {
                let p = match id(d) { Ok(d) => circle::peer(c, &d)?, Err(e) => return Ok(Err(e)) };
                let Some(p) = p.filter(|p| circle::shared_circles(c, &p.device_id).is_ok_and(|k| !k.is_empty()) && !circle::is_blocked(c, &p.user_id).unwrap_or(true)) else { return Ok(Err(missing("phone"))) };
                v.push(Claims { issuer: me.device, holder: p.device_id, expires_s: (now + (days as u64 * DAY).min(max)) / 1000, not_before_s: now / 1000, grant_id: ids::uuid7(now), holder_pk: p.sign_pk, scopes: scopes.clone(), epoch, trusted: true });
            }
            Ok(Ok((v, sensitive)))
        })??;
        let key: Id = ids::random();
        let to_sign = if sensitive { claims.iter().map(token::signing_input).collect() } else { vec![] };
        let mut m = self.mem.lock();
        m.drafts.retain(|_, d| d.1 + 10 * MINUTE > now);
        m.drafts.insert(key, (claims, now));
        Ok(GrantDraft { id: hex(&key), to_sign })
    }
    pub fn finish_grant(&self, draft: String, signatures: Vec<Vec<u8>>) -> Res<()> {
        let (me, now, k) = (self.me()?, self.now(), id(&draft)?);
        let (claims, _) = self.mem.lock().drafts.remove(&k).filter(|d| d.1 + 10 * MINUTE > now).ok_or(missing("draft"))?;
        self.write(|t, fx| {
            for (i, c) in claims.iter().enumerate() {
                let token = token::issue(&me.sign, c, signatures.get(i).map(|s| s.as_slice())).ok_or(input("signature"))?;
                // This phone would refuse a token without a proper signature later, so it refuses to make one.
                let wanted: Vec<String> = c.scopes.keys().cloned().collect();
                let tier = |s: &str| grants::scope(t, s).ok().flatten().map_or(3, |s| s.tier);
                Judge { my_sign_pk: &me.sign.verifying_key().to_bytes(), my_hw_pk: &me.hw_pk, peer_pk: &c.holder_pk, now_s: now / 1000, epoch: c.epoch, wanted: &wanted, enabled: &|_| true, tier: &tier, revoked: &|_| false }.check(&token).map_err(denied)?;
                for old in grants::live(t, Some(&c.holder), now)? { if old.trusted && old.scopes.keys().all(|s| c.scopes.contains_key(s)) { self.withdraw(t, fx, &old, now)?; } }
                grants::add(t, c, &token, None, now)?;
                audit::append(t, now, None, None, "grant", json!({ "device": hex(&c.holder), "scopes": wanted, "until": c.expires_s * 1000 }))?;
                self.post(t, fx, &c.holder, self.shared(t, &c.holder)?, Body::SessionGrant(pb::SessionGrant { token, ..Default::default() }), Post::control())?;
            }
            fx.changed(What::Access);
            Ok(())
        })
    }
    /// Every right that works right now, for the screen "Who can see me".
    pub fn grants(&self) -> Res<Vec<GrantInfo>> {
        let now = self.now();
        Ok(self.store.read(|c| {
            let mut out = vec![];
            for g in grants::live(c, None, now)?.into_iter().filter(|g| g.trusted) {
                let Some(p) = circle::peer(c, &g.holder)? else { continue };
                let last: Option<i64> = c.query_row("SELECT max(at) FROM audit_log WHERE actor_dev = ?", [g.holder], |r| r.get(0))?;
                out.push(GrantInfo { id: hex(&g.id), device: hex(&g.holder), phone: p.label, user: hex(&p.user_id), who: circle::name_of(c, &p.user_id)?.unwrap_or_default().0, basic: g.scopes.keys().all(|s| BASIC.contains(&s.as_str())), rights: g.scopes.iter().map(|(s, l)| right(s, l)).collect(), since_ms: g.not_before as i64, until_ms: g.expires_at as i64, last_used_ms: last.unwrap_or(0) });
            }
            Ok(out)
        })?)
    }
    /// Works at once, and offline: this phone alone decides what a token is worth.
    pub fn revoke(&self, grant: String) -> Res<()> {
        let (k, now) = (id(&grant)?, self.now());
        self.write(|t, fx| {
            let g = grants::live(t, None, now)?.into_iter().find(|g| g.id == k).ok_or(missing("permission"))?;
            self.withdraw(t, fx, &g, now)?;
            audit::append(t, now, None, None, "revoke", json!({ "device": hex(&g.holder), "scopes": g.scopes.keys().collect::<Vec<_>>() }))?;
            Ok(())
        })
    }
    /// What another phone allows this one, to decide which buttons to show.
    pub fn rights_on(&self, device: String) -> Res<Vec<Right>> {
        let (d, now) = (id(&device)?, self.now());
        let mut v: Vec<Right> = vec![];
        for t in self.store.read(|c| grants::held(c, &d, now))? { if let Ok(c) = token::peek(&t) { for (s, l) in &c.scopes { if !v.iter().any(|r| r.scope == *s) { v.push(right(s, l)); } } } }
        Ok(v)
    }

    /// Newest first. Start with `before` 0.
    pub fn audit(&self, before: i64, limit: i32) -> Res<Vec<AuditLine>> {
        Ok(self.store.read(|c| {
            Ok(audit::list(c, if before > 0 { before } else { i64::MAX }, limit.clamp(1, 500) as u32)?.into_iter().map(|a| {
                let p = a.actor.and_then(|d| circle::peer(c, &d).ok().flatten());
                let who = p.as_ref().and_then(|p| circle::name_of(c, &p.user_id).ok().flatten()).map(|n| n.0);
                AuditLine { seq: a.seq, at_ms: a.at, who: who.unwrap_or_else(|| if a.actor.is_some() { "?".into() } else { String::new() }), phone: p.map(|p| p.label).unwrap_or_default(), session: a.session.map(|s| hex(&s)).unwrap_or_default(), action: a.action, detail: a.detail }
            }).collect())
        })?)
    }
    /// Recomputes the whole chain and compares it with every checkpoint, also those that other phones have kept. False: someone changed the log.
    pub fn audit_intact(&self) -> Res<bool> {
        let me = self.me()?;
        Ok(self.store.read(|c| { let anchors: Vec<(i64, [u8; 32])> = audit::heads(c, &me.device)?.iter().filter_map(|h| Some((h.seq as i64, ids::key32(&h.hash)?))).collect(); audit::verify(c, &anchors) })?.is_none())
    }
    /// Minutes east of Greenwich, for the alert about access at night.
    pub fn set_time_zone(&self, minutes: i32) { self.mem.lock().zone_min = minutes as i64; }
}

impl Node {
    fn withdraw(&self, t: &Db, fx: &mut Fx, g: &grants::Grant, now: u64) -> Res<()> {
        grants::revoke(t, &g.id, now)?;
        self.post(t, fx, &g.holder, self.shared(t, &g.holder)?, Body::SessionGrant(pb::SessionGrant { session_id: g.id.to_vec(), denied: "revoked".into(), ..Default::default() }), Post::control())?;
        fx.changed(What::Access);
        let (k, live) = (g.id, g.scopes.contains_key("loc.live"));
        fx.then(move |n| { n.end_sessions_by(&k); if live { n.publish_slots(false); } });
        Ok(())
    }
    /// Membership includes the basic rights. Renewed a month before they end, and after STOP ALL.
    pub(crate) fn basic_grants(&self, t: &Db, fx: &mut Fx) -> Res<()> {
        let (me, now) = (self.me()?, self.now());
        let epoch = me::load(t)?.map_or(1, |m| m.revoke_epoch);
        for p in circle::peers(t)? {
            if circle::shared_circles(t, &p.device_id)?.is_empty() || circle::is_blocked(t, &p.user_id)? { continue }
            let live = grants::live(t, Some(&p.device_id), now)?;
            if live.iter().any(|g| g.trusted && g.expires_at > now + 30 * DAY && g.scopes.contains_key(BASIC[0])) { continue }
            let c = Claims { issuer: me.device, holder: p.device_id, expires_s: (now + 365 * DAY) / 1000, not_before_s: now / 1000, grant_id: ids::uuid7(now), holder_pk: p.sign_pk,
                scopes: BASIC.iter().map(|s| (s.to_string(), Limits::default())).collect::<BTreeMap<_, _>>(), epoch, trusted: true };
            let token = token::issue(&me.sign, &c, None).ok_or(input("permission"))?;
            grants::add(t, &c, &token, None, now)?;
            self.post(t, fx, &p.device_id, self.shared(t, &p.device_id)?, Body::SessionGrant(pb::SessionGrant { token, ..Default::default() }), Post::control())?;
        }
        Ok(())
    }
    /// A standing permission arrived, or was taken back.
    pub(crate) fn on_grant(&self, t: &Db, fx: &mut Fx, m: &Msg, g: &pb::SessionGrant) -> Res<()> {
        let session = ids::id(&g.session_id);
        if let Some(k) = session && self.mem.lock().sessions.get(&k).is_some_and(|s| !s.viewed && s.peer == *m.dev()) { return self.on_session_grant(t, fx, m, k, g) }
        if g.token.is_empty() { if let Some(k) = session { grants::drop_held(t, m.dev(), &k)?; fx.changed(What::Access); } return Ok(()) }
        let me = self.me()?;
        let c = token::peek(&g.token).map_err(denied)?;
        let wanted: Vec<String> = c.scopes.keys().cloned().collect();
        let tier = |s: &str| grants::scope(t, s).ok().flatten().map_or(3, |s| s.tier);
        let c = Judge { my_sign_pk: &m.from.sign_pk, my_hw_pk: &m.from.hw_pk, peer_pk: &me.sign.verifying_key().to_bytes(), now_s: m.now / 1000, epoch: c.epoch, wanted: &wanted, enabled: &|_| true, tier: &tier, revoked: &|_| false }.check(&g.token).map_err(denied)?;
        let new = c.scopes.keys().any(|s| !BASIC.contains(&s.as_str()));
        grants::hold(t, m.dev(), &c, &g.token)?;
        fx.changed(What::Access);
        if new { fx.notify(Notice { what: wanted.join(" "), number: c.expires_s as i64 * 1000, ..self.about(t, m, NoticeKind::AccessGranted, Level::Quiet, format!("access:{}", hex(m.dev())))? }); }
        Ok(())
    }

    // -------------------------------------------------------------- checks and the log
    /// May this phone do that now? With a standing permission, or inside a session that the owner has opened for it.
    pub(crate) fn permit(&self, t: &Db, m: &Msg, scope: &str) -> Res<Limits> { self.permit_on(t, m.dev(), m.conn.as_ref(), scope, m.now) }
    pub(crate) fn permit_on(&self, t: &Db, dev: &Id, conn: Option<&Arc<Conn>>, scope: &str, now: u64) -> Res<Limits> {
        if let Some(l) = grants::allowed(t, dev, scope, now)? {
            if l.lan_only && conn.is_none_or(|c| c.route() != "lan") { return Err(denied("only in the same network")) }
            return Ok(l)
        }
        self.session_on(dev, conn, scope).map(|_| Limits::default()).ok_or_else(|| denied(scope))
    }
    /// Says no: in the log, and to the phone that asked.
    pub(crate) fn say_no(&self, t: &Db, fx: &mut Fx, m: &Msg, what: &str, why: Fail) -> Res<()> {
        if self.mem.lock().once(m.dev(), "denied", MINUTE, m.now) { audit::append(t, m.now, Some(m.dev()), None, "denied", json!({ "what": what, "why": why.to_string() }))?; }
        let b = m.back();
        fx.then(move |n| n.reply(&b, Body::FileOpResult(pb::FileOpResult { ok: false, error: why.to_string(), entry: None })));
        Ok(())
    }
    /// Writes down that something was used. Repeated use of the same kind within a minute is one entry.
    pub(crate) fn used(&self, t: &Db, fx: &mut Fx, m: &Msg, scope: &str, action: &'static str, detail: Value) -> Res<()> {
        if !self.mem.lock().once(m.dev(), action, MINUTE, m.now) { return Ok(()) }
        self.log_use(t, fx, m.from, m.conn.as_ref(), scope, action, detail)
    }
    pub(crate) fn log_use(&self, t: &Db, fx: &mut Fx, p: &circle::Peer, conn: Option<&Arc<Conn>>, scope: &str, action: &str, detail: Value) -> Res<()> {
        let (now, session) = (self.now(), self.session_on(&p.device_id, conn, scope));
        audit::append(t, now, Some(&p.device_id), session.as_ref(), action, detail)?;
        fx.changed(What::Sessions);
        self.unusual(t, fx, p, scope, now)
    }
    /// The first use from a phone, and access at night, are worth a notification.
    pub(crate) fn unusual(&self, t: &Db, fx: &mut Fx, p: &circle::Peer, scope: &str, now: u64) -> Res<()> {
        if grants::scope(t, scope)?.is_none_or(|s| s.tier < 2) { return Ok(()) }
        let (who, verified) = circle::name_of(t, &p.user_id)?.unwrap_or_else(|| (p.label.clone(), false));
        let n = |kind, key: &str| Notice { who: who.clone(), verified, user: hex(&p.user_id), device: hex(&p.device_id), what: scope.into(), text: p.label.clone(), ..Notice::new(kind, Level::Urgent, format!("{key}:{}", hex(&p.device_id)), now) };
        let key = format!("used:{}", hex(&p.device_id));
        let mut seen: Vec<String> = misc::get(t, &key)?.unwrap_or_default();
        if !seen.iter().any(|s| s == scope) { seen.push(scope.into()); misc::set(t, &key, &seen)?; fx.notify(n(NoticeKind::FirstUse, "first")); return Ok(()) }
        let minute = (now as i64 / 60_000 + self.mem.lock().zone_min).rem_euclid(1_440);
        if !NIGHT.contains(&minute) && self.mem.lock().once(&p.device_id, "night", 8 * HOUR, now) { fx.notify(n(NoticeKind::NightUse, "night")); }
        Ok(())
    }
    /// How often the owner has done something lately, for limits.
    pub(crate) fn count_recent(&self, t: &Db, action: &str, within: u64) -> Res<u32> {
        Ok(t.query_row("SELECT count(*) FROM audit_log WHERE action = ? AND actor_dev IS NULL AND at > ?", (action, self.now().saturating_sub(within) as i64), |r| r.get(0)).map_err(circle_store::StoreError::from)?)
    }
    /// Once a day: a signed checkpoint of the log goes to the other phones, permissions about to end are named, and once a week there is a summary.
    pub(crate) fn review(&self, t: &Db, fx: &mut Fx) -> Res<()> {
        let (me, now) = (self.me()?, self.now());
        let last: i64 = audit::heads(t, &me.device)?.last().map_or(0, |h| h.seq as i64);
        if audit::head(t)?.0 > last {
            let h = audit::checkpoint(t, &me.sign, &me.device, now)?;
            audit::save_head(t, &h)?;
            self.post_family(t, fx, Body::AuditHead(h), &Post::bulk().merge("audit"))?;
        }
        for g in grants::live(t, None, now)? {
            if !g.trusted || g.expires_at > now + 7 * DAY || g.scopes.keys().all(|s| BASIC.contains(&s.as_str())) { continue }
            let Some(p) = circle::peer(t, &g.holder)? else { continue };
            fx.notify(Notice { who: circle::name_of(t, &p.user_id)?.unwrap_or_default().0, user: hex(&p.user_id), device: hex(&g.holder), what: g.scopes.keys().cloned().collect::<Vec<_>>().join(" "), number: g.expires_at as i64, ..Notice::new(NoticeKind::AccessExpires, Level::Quiet, format!("expires:{}", hex(&g.id)), now) });
        }
        // Notifications carry other people's words, so sharing them with somebody else is called to mind every day.
        for d in grants::holders(t, "notif.read", now)? {
            let Some(p) = circle::peer(t, &d)?.filter(|p| p.user_id != me.user) else { continue };
            fx.notify(Notice { who: circle::name_of(t, &p.user_id)?.unwrap_or_default().0, user: hex(&p.user_id), device: hex(&d), ..Notice::new(NoticeKind::StillMirrored, Level::Quiet, format!("mirrored:{}", hex(&d)), now) });
        }
        let since = misc::get::<u64>(t, "summary")?.unwrap_or(0);
        if since + 7 * DAY <= now {
            misc::set(t, "summary", &now)?;
            let n: i64 = t.query_row("SELECT count(*) FROM audit_log WHERE actor_dev IS NOT NULL AND at > ?", [since as i64], |r| r.get(0)).map_err(circle_store::StoreError::from)?;
            if since > 0 && n > 0 { fx.notify(Notice { number: n, ..Notice::new(NoticeKind::WeeklySummary, Level::Quiet, "summary".into(), now) }); }
        }
        Ok(())
    }
    /// A checkpoint of another phone's log, or a copy of one of this phone's own.
    pub(crate) fn on_audit_head(&self, t: &Db, fx: &mut Fx, m: &Msg, h: &pb::AuditHead) -> Res<()> {
        let me = self.me()?;
        let own = h.device_id == me.device;
        let key = if own { me.sign.verifying_key().to_bytes() } else { m.from.sign_pk };
        if !audit::head_is_genuine(h, &key) { return Err(denied("checkpoint")) }
        audit::save_head(t, h)?;
        if own { fx.then(|n| if n.audit_intact() == Ok(false) { n.host.event(Event::Notify { notice: Notice::new(NoticeKind::AuditBroken, Level::Urgent, "audit".into(), n.now()) }) }); }
        // The other phone gets back what this one has kept, so a shortened log shows.
        else if self.mem.lock().once(m.dev(), "audit", DAY, m.now) && let Some(old) = audit::heads(t, m.dev())?.into_iter().rev().nth(1) { self.post(t, fx, m.dev(), m.circle, Body::AuditHead(old), Post::bulk().merge("audit-back"))?; }
        Ok(())
    }

    /// What a new phone of a circle must know beyond the log: places, rules, how much this person shares, the medical card.
    pub(crate) fn greet(&self, t: &Db, fx: &mut Fx, circle: &Id, dev: &Id) -> Res<()> {
        let me = self.me()?;
        for d in track::place_defs(t, circle)? { let key = format!("place:{}", hex(&d.place_id)); self.post(t, fx, dev, Some(*circle), Body::Place(d), Post::control().merge(key))?; }
        for w in track::watches(t)?.into_iter().filter(|w| w.watcher == me.user) {
            if track::place(t, &w.place)?.is_some_and(|p| p.circle == *circle) { self.post(t, fx, dev, Some(*circle), Body::PlaceWatch(pb::PlaceWatch { place_id: w.place.to_vec(), subject: w.subject.to_vec(), watcher: w.watcher.to_vec(), on_arrive: w.on_arrive, on_leave: w.on_leave, off: false }), Post::control())?; }
        }
        if let Some(c) = safety::ice(t, &me.user)?.filter(|c| c.version > 0 && sign::verify(&me.sign.verifying_key().to_bytes(), sign::ICE, &pb::IceCard { sig: vec![], ..c.clone() }.encode_to_vec(), &c.sig)) { self.post(t, fx, dev, Some(*circle), Body::IceCard(c), Post::control().merge("ice"))?; }
        let u = circle::peer(t, dev)?.map_or([0; 16], |p| p.user_id);
        self.announce_sharing(t, fx, Some(&u), false)?;
        fx.then(|n| n.publish_slots(false));
        Ok(())
    }
}

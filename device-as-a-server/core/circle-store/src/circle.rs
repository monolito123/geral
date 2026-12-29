//! Circles, people and phones, as the signed log defines them, plus how to reach each phone.
use crate::{opt, rows, Db, Result, StoreError};
use circle_proto::{ids, log::{Entry, State}, pb, sign, Id, Message};
use rusqlite::params;

pub fn role_name(r: pb::Role) -> &'static str { match r { pb::Role::Admin => "admin", pb::Role::Minor => "minor", _ => "member" } }

#[derive(Clone, Debug)]
pub struct Circle { pub id: Id, pub name: String, pub my_role: String, pub epoch: u64, pub secret: [u8; 32], pub head: [u8; 32] }
impl Circle { pub fn has_secret(&self) -> bool { self.secret != [0; 32] } }

#[derive(Clone, Debug)]
pub struct Member { pub user_id: Id, pub user_pk: [u8; 32], pub name: String, pub role: String, pub verified_at: Option<i64>, pub sharing: String, pub sharing_until: Option<i64>, pub blocked: bool }

#[derive(Clone, Debug)]
pub struct Peer { pub device_id: Id, pub user_id: Id, pub label: String, pub platform: String, pub sign_pk: [u8; 32], pub dh_pk: [u8; 32], pub hw_pk: Vec<u8>, pub features: u64, pub last_seen: Option<i64> }

fn circle_row(r: &rusqlite::Row) -> rusqlite::Result<Circle> {
    Ok(Circle { id: r.get(0)?, name: r.get(1)?, my_role: r.get(2)?, epoch: r.get::<_, i64>(3)? as u64, secret: r.get(4)?, head: r.get(5)? })
}
const CIRCLE: &str = "SELECT circle_id, name, my_role, epoch, epoch_secret, log_head FROM circle WHERE left_at IS NULL";
pub fn circles(c: &Db) -> Result<Vec<Circle>> { rows(c, &format!("{CIRCLE} ORDER BY joined_at"), [], circle_row) }
pub fn circle(c: &Db, id: &Id) -> Result<Circle> { opt(c.prepare_cached(&format!("{CIRCLE} AND circle_id = ?"))?.query_row([id], circle_row))?.ok_or(StoreError::NotFound("circle")) }

pub fn entries(c: &Db, circle: &Id) -> Result<Vec<Entry>> {
    rows(c, "SELECT body, sig FROM circle_log WHERE circle_id = ? ORDER BY lamport, entry_hash", [circle], |r| Ok(pb::CircleEntry { signed: r.get(0)?, sig: r.get(1)?, epoch_secret: vec![] }))?
        .iter().map(|e| Entry::parse(e).map_err(|_| StoreError::Damaged("circle log"))).collect()
}
/// True if the entry was new.
pub fn add_entry(c: &Db, circle: &Id, e: &Entry, now: u64) -> Result<bool> {
    Ok(c.execute("INSERT OR IGNORE INTO circle_log (entry_hash, circle_id, lamport, author_dev, op, body, sig, received_at) VALUES (?,?,?,?,?,?,?,?)",
        params![e.hash, circle, e.body.lamport as i64, e.body.author_dev, e.op_name(), e.signed, e.sig, now as i64])? == 1)
}

/// What changed for the people of a circle, so the caller can tell the owner and replace keys.
#[derive(Default, Debug)]
pub struct Change { pub new_epoch: bool, pub joined: Vec<Id>, pub left: Vec<Id>, pub new_devices: Vec<Id>, pub gone_devices: Vec<Id>, pub i_am_out: bool }

/// Writes the result of the log into the tables. Choices this phone made itself, such as "verified", stay.
pub fn save_state(c: &Db, s: &State, me: (&Id, &Id), now: u64) -> Result<Change> {
    let (now, id) = (now as i64, &s.circle_id);
    let mut ch = Change::default();
    let mine = s.members.get(me.0);
    ch.i_am_out = mine.is_none() || !s.devices.contains_key(me.1);
    let role = mine.map_or("member", |m| role_name(m.role));
    let before: Option<i64> = opt(c.query_row("SELECT epoch FROM circle WHERE circle_id = ?", [id], |r| r.get(0)))?;
    ch.new_epoch = before != Some(s.epoch as i64);
    c.execute("INSERT INTO circle (circle_id, name, my_role, epoch, epoch_secret, log_head, joined_at) VALUES (?,?,?,?,zeroblob(32),?,?)
               ON CONFLICT DO UPDATE SET name = excluded.name, my_role = excluded.my_role, epoch = excluded.epoch, log_head = excluded.log_head, left_at = NULL",
        params![id, s.name, role, s.epoch as i64, s.head_hash(), now])?;
    let old: Vec<Id> = rows(c, "SELECT user_id FROM member WHERE circle_id = ? AND removed_at IS NULL", [id], |r| r.get(0))?;
    for (u, m) in &s.members {
        if !old.contains(u) { ch.joined.push(*u); }
        c.execute("INSERT INTO member (circle_id, user_id, user_pk, display_name, role) VALUES (?,?,?,?,?)
                   ON CONFLICT DO UPDATE SET display_name = excluded.display_name, role = excluded.role, removed_at = NULL",
            params![id, u, m.user_pk, m.name, role_name(m.role)])?;
    }
    for u in old.iter().filter(|u| !s.members.contains_key(*u)) {
        ch.left.push(*u);
        c.execute("UPDATE member SET removed_at = ? WHERE circle_id = ? AND user_id = ?", params![now, id, u])?;
    }
    for (d, x) in s.devices.iter().filter(|(d, _)| *d != me.1) {
        let k = &x.cert;
        let known = opt(c.query_row("SELECT revoked_at IS NULL FROM peer_device WHERE device_id = ?", [d], |r| r.get::<_, bool>(0)))?;
        if known != Some(true) { ch.new_devices.push(*d); }
        c.execute("INSERT INTO peer_device (device_id, user_id, label, platform, sign_pk, dh_pk, hw_pk, cert, features) VALUES (?,?,?,?,?,?,?,?,?)
                   ON CONFLICT DO UPDATE SET revoked_at = NULL",
            params![d, k.user_id, k.label, k.platform, k.sign_pk, k.dh_pk, k.hw_pk, k.signed.encode_to_vec(), k.features as i64])?;
        if known != Some(true) {
            for t in ["ratchet_session", "peer_endpoint"] { c.execute(&format!("DELETE FROM {t} WHERE device_id = ?"), [d])?; }
            if x.fallback_key.len() == 32 { set_endpoint(c, d, "fallback_key", &x.fallback_key, 0, 0, None)?; }
            if x.inbox_pk.len() == 32 { set_endpoint(c, d, "inbox_pk", &x.inbox_pk, 0, 0, None)?; }
        }
    }
    // A phone is gone when no circle lists it any more.
    for d in &s.gone_devices {
        let elsewhere: bool = c.query_row("SELECT EXISTS (SELECT 1 FROM peer_device p JOIN member m USING (user_id) JOIN circle k USING (circle_id)
             WHERE p.device_id = ?1 AND m.removed_at IS NULL AND k.left_at IS NULL AND m.circle_id <> ?2)", params![d, id], |r| r.get(0))?;
        if !elsewhere && c.execute("UPDATE peer_device SET revoked_at = ? WHERE device_id = ? AND revoked_at IS NULL", params![now, d])? == 1 { ch.gone_devices.push(*d); }
    }
    for url in &s.relays { c.execute("INSERT INTO relay (url, circle_id) VALUES (?,?) ON CONFLICT DO NOTHING", params![url, id])?; }
    c.execute("DELETE FROM relay WHERE circle_id = ? AND url NOT IN (SELECT value FROM json_each(?))", params![id, serde_json::json!(s.relays).to_string()])?;
    if ch.i_am_out { c.execute("UPDATE circle SET left_at = ? WHERE circle_id = ?", params![now, id])?; }
    Ok(ch)
}

/// Everything about a circle, erased when the owner leaves it.
pub fn forget(c: &Db, circle: &Id) -> Result<()> {
    c.execute("DELETE FROM circle WHERE circle_id = ?", [circle])?;
    // Phones that no remaining circle knows, and the copies of their data.
    c.execute_batch("DELETE FROM peer_device WHERE user_id NOT IN (SELECT user_id FROM member WHERE removed_at IS NULL);
        DELETE FROM location_point WHERE device_id NOT IN (SELECT device_id FROM peer_device UNION SELECT device_id FROM self_device);
        DELETE FROM trip WHERE device_id NOT IN (SELECT device_id FROM peer_device UNION SELECT device_id FROM self_device);
        DELETE FROM visit WHERE device_id NOT IN (SELECT device_id FROM peer_device UNION SELECT device_id FROM self_device);
        DELETE FROM device_health WHERE device_id NOT IN (SELECT device_id FROM peer_device UNION SELECT device_id FROM self_device);
        DELETE FROM media_root WHERE device_id NOT IN (SELECT device_id FROM peer_device UNION SELECT device_id FROM self_device);
        DELETE FROM ice_card WHERE user_id NOT IN (SELECT user_id FROM member WHERE removed_at IS NULL UNION SELECT user_id FROM self_device);")?;
    Ok(())
}

// ------------------------------------------------------------------ the circle's secret
/// Keeps every candidate and uses the one all phones will agree on: the entry's author first, then the lowest id.
pub fn add_secret(c: &Db, circle: &Id, entry: &[u8; 32], issuer: &Id, secret: &[u8; 32], now: u64) -> Result<()> {
    c.execute("INSERT OR IGNORE INTO epoch_secret (circle_id, entry_hash, issuer_dev, secret, received_at) VALUES (?,?,?,?,?)", params![circle, entry, issuer, secret, now as i64])?;
    Ok(())
}
pub fn choose_secret(c: &Db, circle: &Id, entry: &[u8; 32], author: &Id) -> Result<bool> {
    let best: Option<[u8; 32]> = opt(c.query_row("SELECT secret FROM epoch_secret WHERE circle_id = ? AND entry_hash = ? ORDER BY issuer_dev <> ?, issuer_dev LIMIT 1", params![circle, entry, author], |r| r.get(0)))?;
    c.execute("UPDATE circle SET epoch_secret = ? WHERE circle_id = ?", params![best.unwrap_or([0; 32]), circle])?;
    Ok(best.is_some())
}
/// The secret of the epoch, and for two days the one before it: a phone that has not heard of the change still reports
/// under the old one. The first is the one to use for sending, even if the newest has not arrived yet.
pub fn recent_secrets(c: &Db, circle: &Id, now: u64) -> Result<Vec<[u8; 32]>> {
    let mut v: Vec<[u8; 32]> = rows(c, "SELECT epoch_secret FROM circle WHERE circle_id = ? AND epoch_secret <> zeroblob(32)", [circle], |r| r.get(0))?;
    let mut newer = i64::MAX;
    for (s, at) in rows(c, "SELECT secret, received_at FROM epoch_secret WHERE circle_id = ? ORDER BY received_at DESC LIMIT 5", [circle], |r| Ok((r.get(0)?, r.get::<_, i64>(1)?)))? {
        if !v.contains(&s) && (v.is_empty() || newer > now as i64 - 2 * 86_400_000) { v.push(s); }
        newer = at;
    }
    Ok(v)
}

// ------------------------------------------------------------------ people and phones
pub fn members(c: &Db, circle: &Id) -> Result<Vec<Member>> {
    rows(c, "SELECT user_id, user_pk, display_name, role, verified_at, sharing, sharing_until, blocked_at IS NOT NULL FROM member WHERE circle_id = ? AND removed_at IS NULL ORDER BY display_name COLLATE NOCASE", [circle], |r| Ok(Member {
        user_id: r.get(0)?, user_pk: r.get(1)?, name: r.get(2)?, role: r.get(3)?, verified_at: r.get(4)?, sharing: r.get(5)?, sharing_until: r.get(6)?, blocked: r.get(7)? }))
}
pub fn name_of(c: &Db, user: &Id) -> Result<Option<(String, bool)>> {
    let member = opt(c.query_row("SELECT display_name, max(verified_at) IS NOT NULL FROM member WHERE user_id = ? AND removed_at IS NULL HAVING count(*) > 0", [user], |r| Ok((r.get(0)?, r.get(1)?))))?;
    Ok(match member { None => crate::misc::get::<String>(c, &guest(user))?.map(|n| (n, false)), m => m })
}
/// The person behind a phone, for lists of what has been: also people who left, and guests.
pub fn name_of_device(c: &Db, device: &Id) -> Result<Option<(String, bool)>> {
    if let Some(p) = peer(c, device)? {
        if let Some(n) = name_of(c, &p.user_id)? { return Ok(Some(n)) }
        if let Some(n) = opt(c.query_row("SELECT display_name FROM member WHERE user_id = ? LIMIT 1", [p.user_id], |r| r.get(0)))? { return Ok(Some((n, false))) }
    }
    Ok(crate::misc::get::<String>(c, &guest(device))?.map(|n| (n, false)))
}
fn guest(id: &Id) -> String { format!("guest:{}", id.iter().map(|b| format!("{b:02x}")).collect::<String>()) }
pub fn set_verified(c: &Db, user: &Id, at: Option<u64>) -> Result<()> { c.execute("UPDATE member SET verified_at = ? WHERE user_id = ?", params![at.map(|a| a as i64), user])?; Ok(()) }
pub fn set_blocked(c: &Db, user: &Id, at: Option<u64>) -> Result<()> { c.execute("UPDATE member SET blocked_at = ? WHERE user_id = ?", params![at.map(|a| a as i64), user])?; Ok(()) }
pub fn is_blocked(c: &Db, user: &Id) -> Result<bool> { Ok(c.query_row("SELECT EXISTS (SELECT 1 FROM member WHERE user_id = ? AND blocked_at IS NOT NULL)", [user], |r| r.get(0))?) }
/// What a person shares with one circle: "precise", "city" or "paused".
pub fn set_sharing(c: &Db, circle: &Id, user: &Id, mode: &str, until: Option<u64>, bot: bool) -> Result<()> {
    c.execute("UPDATE member SET sharing = ?, sharing_until = ?, bot_where = ? WHERE circle_id = ? AND user_id = ?", params![mode, until.map(|u| u as i64), bot, circle, user])?;
    Ok(())
}
const MODE: &str = "CASE WHEN sharing <> 'precise' AND sharing_until <= ?1 THEN 'precise' ELSE sharing END";
/// The mode right now; a temporary one ends by itself.
pub fn sharing(c: &Db, circle: &Id, user: &Id, now: u64) -> Result<(String, Option<u64>, bool)> {
    Ok(opt(c.prepare_cached(&format!("SELECT {MODE}, CASE WHEN sharing_until > ?1 THEN sharing_until END, bot_where FROM member WHERE circle_id = ?2 AND user_id = ?3"))?
        .query_row(params![now as i64, circle, user], |r| Ok((r.get(0)?, r.get::<_, Option<i64>>(1)?.map(|u| u as u64), r.get(2)?))))?.unwrap_or(("precise".into(), None, false)))
}
/// What `viewer` may see of `me`: the most open mode of the circles both belong to. "paused" if there is none.
pub fn mode_towards(c: &Db, me: &Id, viewer: &Id, now: u64) -> Result<String> {
    let v: Vec<String> = rows(c, &format!("SELECT {MODE} FROM member WHERE user_id = ?2 AND removed_at IS NULL AND circle_id IN
        (SELECT m.circle_id FROM member m JOIN circle k USING (circle_id) WHERE m.user_id = ?3 AND m.removed_at IS NULL AND k.left_at IS NULL)"), params![now as i64, me, viewer], |r| r.get(0))?;
    Ok(["precise", "city"].into_iter().find(|m| v.iter().any(|x| x == m)).unwrap_or("paused").into())
}
/// When the next temporary mode of a person ends.
pub fn sharing_ends(c: &Db, user: &Id, now: u64) -> Result<Option<u64>> {
    Ok(c.query_row("SELECT min(sharing_until) FROM member WHERE user_id = ? AND sharing <> 'precise' AND sharing_until > ?", params![user, now as i64], |r| r.get::<_, Option<i64>>(0))?.map(|t| t as u64))
}

fn peer_row(r: &rusqlite::Row) -> rusqlite::Result<Peer> {
    Ok(Peer { device_id: r.get(0)?, user_id: r.get(1)?, label: r.get(2)?, platform: r.get(3)?, sign_pk: r.get(4)?, dh_pk: r.get(5)?, hw_pk: r.get(6)?, features: r.get::<_, i64>(7)? as u64, last_seen: r.get(8)? })
}
const PEER: &str = "SELECT p.device_id, p.user_id, p.label, p.platform, p.sign_pk, p.dh_pk, p.hw_pk, p.features, p.last_seen_at FROM peer_device p";
pub fn peer(c: &Db, device: &Id) -> Result<Option<Peer>> { opt(c.prepare_cached(&format!("{PEER} WHERE p.device_id = ? AND p.revoked_at IS NULL"))?.query_row([device], peer_row)) }
pub fn peer_by_key(c: &Db, sign_pk: &[u8]) -> Result<Option<Peer>> { opt(c.prepare_cached(&format!("{PEER} WHERE p.sign_pk = ? AND p.revoked_at IS NULL"))?.query_row([sign_pk], peer_row)) }
pub fn peers(c: &Db) -> Result<Vec<Peer>> { rows(c, &format!("{PEER} WHERE p.revoked_at IS NULL ORDER BY p.label"), [], peer_row) }
pub fn peers_of_circle(c: &Db, circle: &Id) -> Result<Vec<Peer>> {
    rows(c, &format!("{PEER} JOIN member m USING (user_id) WHERE m.circle_id = ? AND m.removed_at IS NULL AND p.revoked_at IS NULL ORDER BY p.device_id"), [circle], peer_row)
}
pub fn peers_of_user(c: &Db, user: &Id) -> Result<Vec<Peer>> { rows(c, &format!("{PEER} WHERE p.user_id = ? AND p.revoked_at IS NULL ORDER BY p.label"), [user], peer_row) }
/// Every circle this phone shares with another phone.
pub fn shared_circles(c: &Db, device: &Id) -> Result<Vec<Id>> {
    rows(c, "SELECT m.circle_id FROM peer_device p JOIN member m USING (user_id) JOIN circle k USING (circle_id) WHERE p.device_id = ? AND p.revoked_at IS NULL AND m.removed_at IS NULL AND k.left_at IS NULL", [device], |r| r.get(0))
}
pub fn seen(c: &Db, device: &Id, now: u64) -> Result<()> {
    c.prepare_cached("UPDATE peer_device SET last_seen_at = max(coalesce(last_seen_at, 0), ?) WHERE device_id = ?")?.execute(params![now as i64, device])?;
    Ok(())
}
/// Someone from outside who helps once and never appears in a circle. The name is what they call themselves, and
/// stays for the list of past sessions.
pub fn add_guest(c: &Db, cert: &sign::Cert, name: &str) -> Result<()> {
    if peers_of_user(c, &cert.user_id)?.is_empty() { for k in [&cert.user_id, &cert.device_id] { crate::misc::set(c, &guest(k), &name)?; } }
    c.execute("INSERT INTO peer_device (device_id, user_id, label, platform, sign_pk, dh_pk, hw_pk, cert, features) VALUES (?,?,?,?,?,?,?,?,?) ON CONFLICT DO NOTHING",
        params![cert.device_id, cert.user_id, cert.label, cert.platform, cert.sign_pk, cert.dh_pk, cert.hw_pk, cert.signed.encode_to_vec(), cert.features as i64])?;
    Ok(())
}
/// `None`: all of them.
pub fn remove_guest(c: &Db, device: Option<&Id>) -> Result<()> {
    c.execute("DELETE FROM peer_device WHERE (?1 IS NULL OR device_id = ?1) AND user_id NOT IN (SELECT user_id FROM member)", [device])?;
    Ok(())
}

// ------------------------------------------------------------------ addresses and keys of other phones
pub fn set_endpoint(c: &Db, device: &Id, kind: &str, value: &[u8], endpoint: u32, prio: i64, until: Option<u64>) -> Result<()> {
    c.prepare_cached("INSERT INTO peer_endpoint (device_id, kind, value, endpoint, prio, valid_until) VALUES (?,?,?,?,?,?) ON CONFLICT DO UPDATE SET prio = excluded.prio, valid_until = excluded.valid_until")?
        .execute(params![device, kind, value, endpoint, prio, until.map(|u| u as i64)])?;
    Ok(())
}
pub fn clear_endpoint(c: &Db, device: &Id, kind: &str, endpoint: u32) -> Result<()> { c.prepare_cached("DELETE FROM peer_endpoint WHERE device_id = ? AND kind = ? AND endpoint = ?")?.execute(params![device, kind, endpoint])?; Ok(()) }
pub fn endpoints(c: &Db, device: &Id, kind: &str, endpoint: u32, now: u64) -> Result<Vec<Vec<u8>>> {
    rows(c, "SELECT value FROM peer_endpoint WHERE device_id = ? AND kind = ? AND endpoint = ? AND (valid_until IS NULL OR valid_until > ?) ORDER BY prio DESC, last_ok_at DESC", params![device, kind, endpoint, now as i64], |r| r.get(0))
}
pub fn drop_endpoint(c: &Db, device: &Id, kind: &str, value: &[u8]) -> Result<()> { c.execute("DELETE FROM peer_endpoint WHERE device_id = ? AND kind = ? AND value = ?", params![device, kind, value])?; Ok(()) }
/// Takes one key out, so no two sessions start from the same one.
pub fn take_one_time_key(c: &Db, device: &Id, endpoint: u32) -> Result<Option<Vec<u8>>> {
    opt(c.query_row("DELETE FROM peer_endpoint WHERE (device_id, kind, value) IN (SELECT device_id, kind, value FROM peer_endpoint WHERE device_id = ? AND kind = 'one_time_key' AND endpoint = ? LIMIT 1) RETURNING value", params![device, endpoint], |r| r.get(0)))
}
/// The newest message of an extension or app replaces what was known about it.
pub fn save_endpoint_info(c: &Db, device: &Id, e: &pb::EndpointInfo, now: u64) -> Result<()> {
    let ep = e.endpoint.min(2);
    if e.inbox_pk.len() == 32 && ep == 0 { clear_endpoint(c, device, "inbox_pk", 0)?; set_endpoint(c, device, "inbox_pk", &e.inbox_pk, 0, 1, None)?; }
    if !e.relays.is_empty() && ep == 0 { clear_endpoint(c, device, "relay", 0)?; for (i, r) in e.relays.iter().take(8).enumerate() { set_endpoint(c, device, "relay", r.as_bytes(), 0, -(i as i64), None)?; } }
    if !e.lan.is_empty() { clear_endpoint(c, device, "lan", 0)?; for a in e.lan.iter().take(6) { set_endpoint(c, device, "lan", a.as_bytes(), 0, 0, Some(now + 86_400_000))?; } }
    if e.dh_pk.len() == 32 && ep > 0 { clear_endpoint(c, device, "ratchet_pk", ep)?; set_endpoint(c, device, "ratchet_pk", &e.dh_pk, ep, 0, None)?; }
    if e.fallback_key.len() == 32 { clear_endpoint(c, device, "fallback_key", ep)?; set_endpoint(c, device, "fallback_key", &e.fallback_key, ep, 0, None)?; }
    if !e.one_time_keys.is_empty() { clear_endpoint(c, device, "one_time_key", ep)?; for k in e.one_time_keys.iter().filter(|k| k.len() == 32).take(20) { set_endpoint(c, device, "one_time_key", k, ep, 0, None)?; } }
    if !e.handles.is_empty() {
        clear_endpoint(c, device, "push_handle", ep)?;
        for (h, k) in e.handles.iter().take(5).flat_map(|h| h.classes.iter().map(move |k| (h, *k))) { set_endpoint(c, device, "push_handle", &pb::PushHandle { classes: vec![k], ..h.clone() }.encode_to_vec(), ep, k as i64, Some(h.until_ms))?; }
    }
    Ok(())
}
/// A handle for this class of push, with the process it wakes.
pub fn push_handle(c: &Db, device: &Id, class: i32, now: u64) -> Result<Option<(pb::PushHandle, u32)>> {
    let r = opt(c.query_row("SELECT value, endpoint FROM peer_endpoint WHERE device_id = ? AND kind = 'push_handle' AND prio = ? AND valid_until > ? ORDER BY endpoint DESC LIMIT 1", params![device, class, now as i64], |r| Ok((r.get::<_, Vec<u8>>(0)?, r.get(1)?))))?;
    Ok(r.and_then(|(v, e)| Some((pb::PushHandle::decode(v.as_slice()).ok()?, e))))
}

// ------------------------------------------------------------------ relays and invitations
pub fn relays(c: &Db) -> Result<Vec<(String, u64)>> { rows(c, "SELECT DISTINCT r.url, r.since FROM relay r JOIN circle k USING (circle_id) WHERE k.left_at IS NULL ORDER BY r.url", [], |r| Ok((r.get(0)?, r.get::<_, i64>(1)? as u64))) }
pub fn circle_relays(c: &Db, circle: &Id) -> Result<Vec<String>> { rows(c, "SELECT url FROM relay WHERE circle_id = ? ORDER BY url", [circle], |r| r.get(0)) }
pub fn relay_read(c: &Db, url: &str, newest_s: u64) -> Result<()> { c.execute("UPDATE relay SET since = max(since, ?), ok_streak = ok_streak + 1 WHERE url = ?", params![newest_s as i64, url])?; Ok(()) }

#[derive(Clone, Debug)]
pub struct OpenInvite { pub secret: [u8; 32], pub circle: Id, pub role: String, pub in_person: bool, pub own_phone: bool, pub expires_at: u64, pub used_by: Option<Id> }
pub fn add_invite(c: &Db, i: &OpenInvite) -> Result<()> {
    c.execute("INSERT INTO invite (secret, circle_id, role, in_person, own_phone, expires_at) VALUES (?,?,?,?,?,?)", params![i.secret, i.circle, i.role, i.in_person, i.own_phone, i.expires_at as i64])?;
    Ok(())
}
/// Used ones stay listed until they expire, because the new phone may ask again if the answer got lost.
pub fn open_invites(c: &Db, now: u64) -> Result<Vec<OpenInvite>> {
    rows(c, "SELECT secret, circle_id, role, in_person, own_phone, expires_at, used_by FROM invite WHERE expires_at > ?", [now as i64], |r| Ok(OpenInvite { secret: r.get(0)?, circle: r.get(1)?, role: r.get(2)?, in_person: r.get(3)?, own_phone: r.get(4)?, expires_at: r.get::<_, i64>(5)? as u64, used_by: r.get(6)? }))
}
/// False if someone else used the invitation first.
pub fn use_invite(c: &Db, secret: &[u8; 32], by: &Id) -> Result<bool> { Ok(c.execute("UPDATE invite SET used_by = ? WHERE secret = ? AND used_by IS NULL", params![by, secret])? == 1) }
pub fn device_id_of(sign_pk: &[u8; 32]) -> Id { ids::device_id(sign_pk) }

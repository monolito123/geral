//! What still has to leave the phone, and what has already arrived.
use crate::{opt, ratchets, rows, Db, Result, StoreError};
use circle_proto::{ids, kind, pb, Id, Message};
use rusqlite::params;

pub const SOS: i64 = 0;
pub const CONTROL: i64 = 1;
pub const NORMAL: i64 = 2;
pub const BULK: i64 = 3;

#[derive(Clone, Debug, PartialEq)]
pub enum To { Device(Id), Circle(Id) }

#[derive(Clone, Debug)]
pub struct Out { pub msg_id: Id, pub to: To, pub kind: u32, pub prio: i64, pub sealed: bool, pub tries: u32, pub expires_at: u64, pub wake: u8 }

/// `merge`: a newer message with the same key replaces one that has not been sealed yet.
/// `wake`: class of the push that wakes a sleeping phone, 0 for none.
pub fn push(c: &Db, to: &To, env: &pb::Envelope, prio: i64, merge: Option<&str>, wake: u8, now: u64) -> Result<Id> {
    let id = env.id().ok_or(StoreError::Damaged("message id"))?;
    let (dev, cir) = match to { To::Device(d) => (Some(d), None), To::Circle(k) => (None, Some(k)) };
    if let Some(m) = merge {
        c.prepare_cached("DELETE FROM outbox WHERE coalesce(to_dev, to_circle) = ? AND merge_key = ? AND state = 'queued' AND frame IS NULL")?.execute(params![dev.or(cir), m])?;
    }
    let body = env.body.as_ref().ok_or(StoreError::Damaged("empty message"))?;
    let life = if env.ttl_s == 0 { 7 * 86_400_000 } else { env.ttl_s as u64 * 1000 };
    c.prepare_cached("INSERT INTO outbox (msg_id, to_dev, to_circle, kind, prio, body, merge_key, wake, next_try_at, expires_at, created_at) VALUES (?,?,?,?,?,?,?,?,?,?,?)")?
        .execute(params![id, dev, cir, kind(body), prio, env.encode_to_vec(), merge, wake, now as i64, (now + life) as i64, now as i64])?;
    Ok(id)
}

pub fn due(c: &Db, now: u64, limit: u32) -> Result<Vec<Out>> {
    rows(c, "SELECT msg_id, to_dev, to_circle, kind, prio, frame IS NOT NULL, tries, expires_at, wake FROM outbox WHERE state = 'queued' AND next_try_at <= ? ORDER BY prio, next_try_at LIMIT ?", params![now as i64, limit], |r| Ok(Out {
        msg_id: r.get(0)?, to: match r.get::<_, Option<Id>>(1)? { Some(d) => To::Device(d), None => To::Circle(r.get(2)?) }, kind: r.get(3)?, prio: r.get(4)?, sealed: r.get(5)?, tries: r.get(6)?, expires_at: r.get::<_, i64>(7)? as u64, wake: r.get(8)? }))
}
pub fn next_due(c: &Db) -> Result<Option<u64>> { Ok(c.query_row("SELECT min(next_try_at) FROM outbox WHERE state = 'queued'", [], |r| r.get::<_, Option<i64>>(0))?.map(|t| t as u64)) }
pub fn waiting(c: &Db) -> Result<u32> { Ok(c.query_row("SELECT count(*) FROM outbox WHERE state = 'queued'", [], |r| r.get(0))?) }

/// Encrypts a message once and keeps the ciphertext; every retry sends the same bytes. Run inside `write_sync`.
pub fn seal(c: &Db, me: &Id, o: &Out, now: u64) -> Result<pb::Frame> {
    let (body, frame): (Option<Vec<u8>>, Option<Vec<u8>>) = opt(c.query_row("SELECT body, frame FROM outbox WHERE msg_id = ?", [o.msg_id], |r| Ok((r.get(0)?, r.get(1)?))))?.ok_or(StoreError::NotFound("message"))?;
    if let Some(f) = frame { return pb::Frame::decode(f.as_slice()).map_err(|_| StoreError::Damaged("frame")) }
    let env = pb::Envelope::decode(body.unwrap_or_default().as_slice()).map_err(|_| StoreError::Damaged("message"))?;
    let f = match &o.to { To::Device(d) => ratchets::seal(c, 0, me, d, 0, &env, now)?, To::Circle(k) => ratchets::seal_group(c, k, me, &env)? };
    c.execute("UPDATE outbox SET body = NULL, frame = ? WHERE msg_id = ?", params![f.encode_to_vec(), o.msg_id])?;
    Ok(f)
}
pub fn body(c: &Db, id: &Id) -> Result<Option<pb::Envelope>> {
    Ok(opt(c.query_row("SELECT body FROM outbox WHERE msg_id = ?", [id], |r| r.get::<_, Option<Vec<u8>>>(0)))?.flatten().and_then(|b| pb::Envelope::decode(b.as_slice()).ok()))
}

/// One route accepted the message. `need` relays, or one direct link, count as sent. Returns true when that is reached.
pub fn delivered(c: &Db, id: &Id, route: &str, need: u32, now: u64) -> Result<bool> {
    if c.prepare_cached("INSERT OR IGNORE INTO outbox_receipt (msg_id, route, ok_at) SELECT msg_id, ?2, ?3 FROM outbox WHERE msg_id = ?1")?.execute(params![id, route, now as i64])? == 0 { return Ok(false) }
    let (direct, relays): (u32, u32) = c.query_row("SELECT coalesce(sum(route IN ('lan','p2p')), 0), coalesce(sum(route NOT IN ('lan','p2p')), 0) FROM outbox_receipt WHERE msg_id = ?", [id], |r| Ok((r.get(0)?, r.get(1)?)))?;
    if direct == 0 && relays < need { return Ok(false) }
    Ok(c.execute("UPDATE outbox SET state = 'sent' WHERE msg_id = ? AND state = 'queued'", [id])? == 1)
}
pub fn routes(c: &Db, id: &Id) -> Result<Vec<String>> { rows(c, "SELECT route FROM outbox_receipt WHERE msg_id = ?", [id], |r| r.get(0)) }
/// 5 s, 10 s, 20 s … up to 30 minutes, so a dead relay costs no battery.
pub fn retry(c: &Db, id: &Id, now: u64) -> Result<()> {
    c.execute("UPDATE outbox SET tries = tries + 1, next_try_at = ?1 + min(1800000, 5000 << min(tries, 9)) WHERE msg_id = ?2 AND state = 'queued'", params![now as i64, id])?;
    Ok(())
}
/// A message is on its way: nobody else picks it up until then.
pub fn lease(c: &Db, id: &Id, until: u64) -> Result<()> { c.prepare_cached("UPDATE outbox SET next_try_at = ? WHERE msg_id = ? AND state = 'queued'")?.execute(params![until as i64, id])?; Ok(()) }
/// New keys or addresses of a phone arrived: what waits for it may go now.
pub fn try_now(c: &Db, to: &Id, now: u64) -> Result<()> { c.execute("UPDATE outbox SET next_try_at = ? WHERE to_dev = ? AND state = 'queued'", params![now as i64, to])?; Ok(()) }
pub fn waiting_for(c: &Db, to: &Id) -> Result<u32> { Ok(c.query_row("SELECT count(*) FROM outbox WHERE to_dev = ? AND state = 'queued'", [to], |r| r.get(0))?) }
/// The network is back: everything may be tried again at once.
pub fn try_all_now(c: &Db, now: u64) -> Result<()> { c.execute("UPDATE outbox SET next_try_at = ? WHERE state = 'queued'", [now as i64])?; Ok(()) }
pub fn acked(c: &Db, ids: &[Id]) -> Result<()> { for i in ids { c.prepare_cached("UPDATE outbox SET state = 'acked' WHERE msg_id = ? AND state IN ('queued','sent')")?.execute([i])?; } Ok(()) }
pub fn give_up(c: &Db, id: &Id) -> Result<()> { c.execute("UPDATE outbox SET state = 'dead' WHERE msg_id = ?", [id])?; Ok(()) }
/// Finished messages go after a day, expired ones at once.
pub fn tidy(c: &Db, now: u64) -> Result<()> {
    c.execute("DELETE FROM outbox WHERE expires_at < ?1 OR (state <> 'queued' AND created_at < ?1 - 86400000)", [now as i64])?;
    c.execute("DELETE FROM inbox_seen WHERE at < ?", [now as i64 - 14 * 86_400_000])?;
    Ok(())
}

/// True the first time a message is seen, whichever route it took.
pub fn first_time(c: &Db, id: &Id, from: &Id, now: u64) -> Result<bool> {
    Ok(c.prepare_cached("INSERT OR IGNORE INTO inbox_seen (msg_id, from_dev, at) VALUES (?,?,?)")?.execute(params![id, from, now as i64])? == 1)
}

// ------------------------------------------------------------------ carried for others over BLE
pub const MAX_CARRIED: u32 = 64;
pub fn carry(c: &Db, to: &Id, frame: &[u8], hops: u32, now: u64) -> Result<bool> {
    if frame.len() > 4096 || hops > 3 { return Ok(false) }
    c.execute("DELETE FROM carried_frame WHERE expires_at < ?", [now as i64])?;
    if c.query_row("SELECT count(*) FROM carried_frame", [], |r| r.get::<_, u32>(0))? >= MAX_CARRIED { return Ok(false) }
    Ok(c.execute("INSERT OR IGNORE INTO carried_frame (frame_hash, to_dev, frame, hops, expires_at) VALUES (?,?,?,?,?)", params![ids::sha256(&[frame]), to, frame, hops, (now + 86_400_000) as i64])? == 1)
}
pub fn carried(c: &Db, now: u64) -> Result<Vec<([u8; 32], Id, Vec<u8>, u32)>> { rows(c, "SELECT frame_hash, to_dev, frame, hops FROM carried_frame WHERE expires_at > ?", [now as i64], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?))) }
pub fn carried_done(c: &Db, hash: &[u8; 32]) -> Result<()> { c.execute("DELETE FROM carried_frame WHERE frame_hash = ?", [hash])?; Ok(()) }

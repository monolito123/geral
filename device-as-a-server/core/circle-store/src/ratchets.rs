//! Sealing and opening frames. Both change key state, so they run inside the transaction that stores the result.
//! `mine` is the process that runs: 0 app, 1 location extension, 2 notification extension. Each has its own file,
//! account and sessions, because two processes must never advance the same ratchet.
use crate::{circle, me, opt, rows, Db, Result, StoreError};
use circle_crypto::{ratchet::{GroupIn, GroupOut, Pair}, CryptoError};
use circle_proto::{ids, pb, pb::Cipher, Id, Message, VERSION};
use rusqlite::params;

const MAX_SESSIONS: u32 = 5;
const GROUP_LIFE_MS: i64 = 24 * 3_600_000;
const GROUP_MESSAGES: u32 = 100;

fn save(c: &Db, peer: &Id, ep: u32, p: &Pair, now: u64, received: bool) -> Result<()> {
    let sql = if received { "INSERT INTO ratchet_session (device_id, endpoint, session_id, state, updated_at) VALUES (?,?,?,?,?) ON CONFLICT DO UPDATE SET state = excluded.state, updated_at = excluded.updated_at" }
              else { "INSERT INTO ratchet_session (device_id, endpoint, session_id, state, updated_at) VALUES (?,?,?,?,?) ON CONFLICT DO UPDATE SET state = excluded.state" };
    c.prepare_cached(sql)?.execute(params![peer, ep, p.id(), p.save(), now as i64])?;
    Ok(())
}
fn ratchet_pk(c: &Db, peer: &Id, ep: u32, now: u64) -> Result<Vec<u8>> {
    if ep == 0 { return Ok(circle::peer(c, peer)?.ok_or(StoreError::NotFound("phone"))?.dh_pk.to_vec()) }
    circle::endpoints(c, peer, "ratchet_pk", ep, now)?.pop().ok_or(StoreError::NotFound("extension key"))
}

fn fresh(c: &Db, to: &Id, ep: u32, now: u64) -> Result<Pair> {
    let key = match circle::take_one_time_key(c, to, ep)? { Some(k) => k, None => circle::endpoints(c, to, "fallback_key", ep, now)?.pop().ok_or(StoreError::NotFound("key of that phone"))? };
    Ok(Pair::start(&me::account(c)?, &ratchet_pk(c, to, ep, now)?, &key)?)
}
/// After a failed decryption: the next message starts from fresh keys. The old sessions stay for what is still on its way.
pub fn renew(c: &Db, to: &Id, ep: u32, now: u64) -> Result<()> { let p = fresh(c, to, ep, now)?; save(c, to, ep, &p, now, true) }

/// Encrypts for one process of another phone. Starts a session from a one-time or fallback key if there is none.
pub fn seal(c: &Db, mine: u32, my_id: &Id, to: &Id, ep: u32, env: &pb::Envelope, now: u64) -> Result<pb::Frame> {
    let state: Option<Vec<u8>> = opt(c.prepare_cached("SELECT state FROM ratchet_session WHERE device_id = ? AND endpoint = ? ORDER BY updated_at DESC LIMIT 1")?.query_row(params![to, ep], |r| r.get(0)))?;
    let mut p = match state { Some(s) => Pair::load(&s)?, None => fresh(c, to, ep, now)? };
    let (cipher, ct) = p.seal(&env.encode_to_vec())?;
    save(c, to, ep, &p, now, false)?;
    Ok(pb::Frame { version: VERSION, from_dev: my_id.to_vec(), endpoint: mine | ep << 4, session: p.id(), cipher: cipher as i32, ct })
}

/// Opens a frame without moving the ratchet. A push may arrive ahead of older mail that still waits on the relays;
/// opening it for good would throw away the keys of that mail.
pub fn peek(c: &rusqlite::Connection, mine: u32, f: &pb::Frame, now: u64) -> Result<(Id, pb::Envelope)> {
    c.execute_batch("SAVEPOINT peek")?;
    let r = open(c, mine, f, now);
    c.execute_batch("ROLLBACK TO peek; RELEASE peek")?;
    r
}

/// Opens a frame from a known phone. The error `NotFound` means: ask that phone to start a new session.
pub fn open(c: &Db, mine: u32, f: &pb::Frame, now: u64) -> Result<(Id, pb::Envelope)> {
    let from = ids::id(&f.from_dev).ok_or(CryptoError::Open)?;
    if f.version != VERSION { return Err(CryptoError::Open.into()) }
    let cipher = Cipher::try_from(f.cipher).map_err(|_| CryptoError::Open)?;
    let plain = match cipher {
        Cipher::Olm | Cipher::OlmPrekey => {
            let ep = f.endpoint & 15;
            if f.endpoint >> 4 != mine || ep > 2 { return Err(CryptoError::Open.into()) }
            let state: Option<Vec<u8>> = opt(c.prepare_cached("SELECT state FROM ratchet_session WHERE device_id = ? AND endpoint = ? AND session_id = ?")?.query_row(params![from, ep, f.session], |r| r.get(0)))?;
            match state {
                Some(s) => { let mut p = Pair::load(&s)?; let plain = p.open(cipher, &f.ct)?; save(c, &from, ep, &p, now, true)?; plain }
                None if cipher == Cipher::OlmPrekey => {
                    let mut a = me::account(c)?;
                    let (p, plain) = Pair::accept(&mut a, &ratchet_pk(c, &from, ep, now)?, &f.ct)?;
                    me::save_account(c, &a)?;
                    save(c, &from, ep, &p, now, true)?;
                    c.execute("DELETE FROM ratchet_session WHERE device_id = ?1 AND endpoint = ?2 AND session_id NOT IN
                               (SELECT session_id FROM ratchet_session WHERE device_id = ?1 AND endpoint = ?2 ORDER BY updated_at DESC LIMIT ?3)", params![from, ep, MAX_SESSIONS])?;
                    plain
                }
                None => return Err(StoreError::NotFound("session")),
            }
        }
        Cipher::Megolm => {
            circle::peer(c, &from)?.ok_or(StoreError::NotFound("phone"))?;
            let (circle_id, state): (Id, Vec<u8>) = opt(c.query_row("SELECT circle_id, state FROM sender_session WHERE sender_dev = ? AND session_id = ? AND dir = 'in'", params![from, f.session], |r| Ok((r.get(0)?, r.get(1)?))))?.ok_or(StoreError::NotFound("broadcast key"))?;
            let mut g = GroupIn::load(&state)?;
            let plain = g.open(&f.ct)?;
            c.execute("UPDATE sender_session SET state = ?, messages = messages + 1 WHERE circle_id = ? AND sender_dev = ? AND session_id = ?", params![g.save(), circle_id, from, f.session])?;
            plain
        }
        _ => return Err(CryptoError::Open.into()),
    };
    Ok((from, pb::Envelope::decode(plain.as_slice()).map_err(|_| CryptoError::Open)?))
}
pub fn has_session(c: &Db, peer: &Id, ep: u32) -> Result<bool> { Ok(c.query_row("SELECT EXISTS (SELECT 1 FROM ratchet_session WHERE device_id = ? AND endpoint = ?)", params![peer, ep], |r| r.get(0))?) }
pub fn forget_sessions(c: &Db, peer: &Id, ep: u32) -> Result<()> { c.execute("DELETE FROM ratchet_session WHERE device_id = ? AND endpoint = ?", params![peer, ep])?; Ok(()) }

// ------------------------------------------------------------------ broadcasts
/// The key others need to read this phone's broadcasts. `fresh` is true when it has just been made, so it must be sent out.
pub struct GroupKey { pub session: Vec<u8>, pub key: Vec<u8>, pub fresh: bool }

pub fn group_key(c: &Db, circle_id: &Id, me: &Id, epoch: u64, now: u64) -> Result<GroupKey> {
    let live: Option<(Vec<u8>, i64, i64)> = opt(c.query_row("SELECT state, epoch, created_at FROM sender_session WHERE circle_id = ? AND dir = 'out' AND retired_at IS NULL", [circle_id], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?))))?;
    if let Some((s, e, at)) = live {
        let g = GroupOut::load(&s)?;
        if e == epoch as i64 && now as i64 - at < GROUP_LIFE_MS && g.messages() < GROUP_MESSAGES { return Ok(GroupKey { session: g.id(), key: g.key(), fresh: false }) }
    }
    retire_group(c, circle_id, now)?;
    let g = GroupOut::new();
    c.execute("INSERT INTO sender_session (circle_id, sender_dev, session_id, dir, epoch, state, created_at) VALUES (?,?,?,'out',?,?,?)", params![circle_id, me, g.id(), epoch as i64, g.save(), now as i64])?;
    c.execute("DELETE FROM sender_session WHERE created_at < ?", [now as i64 - 9 * 86_400_000])?;
    Ok(GroupKey { session: g.id(), key: g.key(), fresh: true })
}
/// Someone lost the right to see the position: the next broadcast uses a key they do not have.
pub fn retire_group(c: &Db, circle_id: &Id, now: u64) -> Result<()> { c.execute("UPDATE sender_session SET retired_at = ? WHERE circle_id = ? AND dir = 'out' AND retired_at IS NULL", params![now as i64, circle_id])?; Ok(()) }
pub fn seal_group(c: &Db, circle_id: &Id, me: &Id, env: &pb::Envelope) -> Result<pb::Frame> {
    let (id, s): (Vec<u8>, Vec<u8>) = opt(c.query_row("SELECT session_id, state FROM sender_session WHERE circle_id = ? AND dir = 'out' AND retired_at IS NULL", [circle_id], |r| Ok((r.get(0)?, r.get(1)?))))?.ok_or(StoreError::NotFound("broadcast key"))?;
    let mut g = GroupOut::load(&s)?;
    let ct = g.seal(&env.encode_to_vec());
    c.execute("UPDATE sender_session SET state = ?, messages = messages + 1 WHERE circle_id = ? AND session_id = ? AND dir = 'out'", params![g.save(), circle_id, id])?;
    Ok(pb::Frame { version: VERSION, from_dev: me.to_vec(), endpoint: 0, session: id, cipher: Cipher::Megolm as i32, ct })
}
pub fn add_group_key(c: &Db, circle_id: &Id, from: &Id, k: &pb::GroupKey, now: u64) -> Result<()> {
    let g = GroupIn::new(&k.session_key)?;
    c.execute("INSERT OR IGNORE INTO sender_session (circle_id, sender_dev, session_id, dir, epoch, state, created_at) VALUES (?,?,?,'in',?,?,?)", params![circle_id, from, g.id(), k.epoch, g.save(), now as i64])?;
    Ok(())
}
pub fn session_count(c: &Db) -> Result<Vec<(Id, u32)>> { rows(c, "SELECT device_id, count(*) FROM ratchet_session GROUP BY device_id", [], |r| Ok((r.get(0)?, r.get(1)?))) }

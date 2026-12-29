//! The log of everything done from another phone. Triggers refuse changes; the hash chain and the signed
//! checkpoints on other phones expose anyone who gets around them.
use crate::{opt, rows, Db, Result};
use circle_proto::{ids, pb, sign, Id};
use ed25519_dalek::SigningKey;
use rusqlite::params;
use serde_json::Value;

#[derive(Clone, Debug)]
pub struct AuditRow { pub seq: i64, pub at: i64, pub actor: Option<Id>, pub session: Option<Id>, pub action: String, pub detail: String, pub prev: [u8; 32], pub hash: [u8; 32] }

fn digest(prev: &[u8], seq: i64, at: i64, actor: Option<&Id>, session: Option<&Id>, action: &str, detail: &str) -> [u8; 32] {
    let (seq, at) = (seq.to_be_bytes(), at.to_be_bytes());
    let fields: [&[u8]; 6] = [&seq, &at, actor.map_or(&[], |a| a), session.map_or(&[], |s| s), action.as_bytes(), detail.as_bytes()];
    let mut b = prev.to_vec();
    for f in fields { b.extend((f.len() as u32).to_be_bytes()); b.extend(f); }
    ids::sha256(&[&b])
}

pub fn head(c: &Db) -> Result<(i64, [u8; 32])> {
    Ok(opt(c.query_row("SELECT seq, hash FROM audit_log ORDER BY seq DESC LIMIT 1", [], |r| Ok((r.get(0)?, r.get(1)?))))?.unwrap_or((0, [0; 32])))
}

/// `detail` says which file, setting or scope, never what a message or clipboard contained.
pub fn append(c: &Db, now: u64, actor: Option<&Id>, session: Option<&Id>, action: &str, detail: Value) -> Result<()> {
    let (seq, prev) = head(c)?;
    let (seq, at, detail) = (seq + 1, now as i64, detail.to_string());
    let hash = digest(&prev, seq, at, actor, session, action, &detail);
    c.prepare_cached("INSERT INTO audit_log (seq, at, actor_dev, session_id, action, detail, prev_hash, hash) VALUES (?,?,?,?,?,?,?,?)")?
        .execute(params![seq, at, actor, session, action, detail, prev, hash])?;
    Ok(())
}

fn row(r: &rusqlite::Row) -> rusqlite::Result<AuditRow> {
    Ok(AuditRow { seq: r.get(0)?, at: r.get(1)?, actor: r.get(2)?, session: r.get(3)?, action: r.get(4)?, detail: r.get(5)?, prev: r.get(6)?, hash: r.get(7)? })
}
pub fn list(c: &Db, before_seq: i64, limit: u32) -> Result<Vec<AuditRow>> {
    rows(c, "SELECT * FROM audit_log WHERE seq < ? ORDER BY seq DESC LIMIT ?", params![before_seq, limit], row)
}
pub fn count_since(c: &Db, actor: &Id, action: &str, since: u64) -> Result<u32> {
    Ok(c.prepare_cached("SELECT count(*) FROM audit_log WHERE actor_dev = ? AND action = ? AND at > ?")?.query_row(params![actor, action, since as i64], |r| r.get(0))?)
}

/// First broken entry, if any. `anchors` are checkpoints that other phones hold.
pub fn verify(c: &Db, anchors: &[(i64, [u8; 32])]) -> Result<Option<i64>> {
    let mut st = c.prepare("SELECT * FROM audit_log ORDER BY seq")?;
    let (mut want, mut prev) = (1i64, [0u8; 32]);
    let mut left: Vec<_> = anchors.to_vec();
    for e in st.query_map([], row)? {
        let e = e?;
        if e.seq != want || e.prev != prev || e.hash != digest(&prev, e.seq, e.at, e.actor.as_ref(), e.session.as_ref(), &e.action, &e.detail) { return Ok(Some(want)) }
        if left.iter().any(|a| a.0 == e.seq && a.1 != e.hash) { return Ok(Some(e.seq)) }
        left.retain(|a| a.0 != e.seq);
        (want, prev) = (e.seq + 1, e.hash);
    }
    Ok(left.iter().map(|a| a.0).min())
}

pub fn checkpoint(c: &Db, key: &SigningKey, me: &Id, now: u64) -> Result<pb::AuditHead> {
    let (seq, hash) = head(c)?;
    let mut h = pb::AuditHead { device_id: me.to_vec(), seq: seq as u64, hash: hash.to_vec(), at_ms: now, sig: vec![] };
    h.sig = sign::sign(key, sign::HEAD, &head_bytes(&h));
    save_head(c, &h)?;
    Ok(h)
}
fn head_bytes(h: &pb::AuditHead) -> Vec<u8> { [&h.device_id[..], &h.seq.to_be_bytes(), &h.hash, &h.at_ms.to_be_bytes()].concat() }
pub fn head_is_genuine(h: &pb::AuditHead, sign_pk: &[u8; 32]) -> bool { h.device_id == ids::device_id(sign_pk) && h.hash.len() == 32 && sign::verify(sign_pk, sign::HEAD, &head_bytes(h), &h.sig) }
pub fn save_head(c: &Db, h: &pb::AuditHead) -> Result<()> {
    c.execute("INSERT OR IGNORE INTO audit_head (device_id, seq, hash, signed_at, sig) VALUES (?,?,?,?,?)", params![h.device_id, h.seq as i64, h.hash, h.at_ms as i64, h.sig])?;
    Ok(())
}
pub fn heads(c: &Db, device: &Id) -> Result<Vec<pb::AuditHead>> {
    rows(c, "SELECT seq, hash, signed_at, sig FROM audit_head WHERE device_id = ? ORDER BY seq", [device], |r| Ok(pb::AuditHead {
        device_id: device.to_vec(), seq: r.get::<_, i64>(0)? as u64, hash: r.get(1)?, at_ms: r.get::<_, i64>(2)? as u64, sig: r.get(3)? }))
}

//! Settings, retention, Telegram, clipboard, notification rules and the record of remote sessions.
use crate::{opt, rows, Db, Result, StoreError};
use circle_proto::{pb, Id};
use rusqlite::params;
use serde::{de::DeserializeOwned, Serialize};

pub fn get<T: DeserializeOwned>(c: &Db, key: &str) -> Result<Option<T>> {
    let v: Option<String> = opt(c.prepare_cached("SELECT value FROM setting WHERE key = ?")?.query_row([key], |r| r.get(0)))?;
    v.map(|v| serde_json::from_str(&v).map_err(|_| StoreError::Damaged("setting"))).transpose()
}
pub fn set<T: Serialize>(c: &Db, key: &str, v: &T) -> Result<()> {
    let v = serde_json::to_string(v).map_err(|_| StoreError::Damaged("setting"))?;
    c.prepare_cached("INSERT INTO setting (key, value) VALUES (?,?) ON CONFLICT DO UPDATE SET value = excluded.value")?.execute([key, &v])?;
    Ok(())
}
pub fn unset(c: &Db, key: &str) -> Result<()> { c.execute("DELETE FROM setting WHERE key = ?", [key])?; Ok(()) }

pub fn keep_days(c: &Db, class: &str) -> Result<i64> { Ok(c.prepare_cached("SELECT keep_days FROM retention WHERE data_class = ?")?.query_row([class], |r| r.get(0))?) }
/// A shorter time also shortens the life of what is already stored on this phone.
pub fn set_keep_days(c: &Db, class: &str, days: i64, me: &Id) -> Result<()> {
    let old = keep_days(c, class)?;
    c.execute("UPDATE retention SET keep_days = ? WHERE data_class = ?", params![days, class])?;
    if class == "location" {
        for t in ["location_point", "trip", "visit"] { c.execute(&format!("UPDATE {t} SET purge_at = purge_at + (?) * 86400000 WHERE device_id = ?"), params![days - old, me])?; }
    }
    Ok(())
}
/// Deletes everything whose time is over. Runs at start and once a day.
pub fn purge(c: &Db, now: u64) -> Result<()> {
    let n = now as i64;
    for t in ["location_point", "trip", "visit", "place_event", "check_in"] { c.execute(&format!("DELETE FROM {t} WHERE purge_at <= ?"), [n])?; }
    c.execute("DELETE FROM location_point WHERE t > ? + 600000", [n])?;                 // from a time when the clock was wrong
    c.execute("DELETE FROM clip_item WHERE expires_at <= ?", [n])?;
    c.execute("DELETE FROM battery_sample WHERE t < ? - 172800000", [n])?;
    c.execute("DELETE FROM quiet_time WHERE to_at < ? - 90 * 86400000", [n])?;
    c.execute("DELETE FROM invite WHERE expires_at < ? - 86400000", [n])?;
    c.execute("DELETE FROM crash_event WHERE at < ? - 30 * 86400000", [n])?;
    c.execute("DELETE FROM sos_incident WHERE closed_at < ? - 90 * 86400000", [n])?;
    c.execute("DELETE FROM thumb WHERE used_at < ? - (SELECT keep_days FROM retention WHERE data_class = 'previews') * 86400000", [n])?;
    c.execute("DELETE FROM transfer WHERE finished_at < ? - 7 * 86400000", [n])?;
    Ok(())
}

// ------------------------------------------------------------------ Telegram
#[derive(Clone, Debug, PartialEq)]
pub struct Telegram { pub token_box: Vec<u8>, pub chat_id: i64, pub allowed: Vec<i64>, pub poller: Id, pub lease_until: u64, pub offset: i64 }
pub fn telegram(c: &Db) -> Result<Option<Telegram>> {
    opt(c.query_row("SELECT bot_token_box, chat_id, allowed_users, poller_dev, lease_until, update_offset FROM telegram_link", [], |r| Ok(Telegram {
        token_box: r.get(0)?, chat_id: r.get(1)?, allowed: serde_json::from_str(&r.get::<_, String>(2)?).unwrap_or_default(), poller: r.get(3)?, lease_until: r.get::<_, i64>(4)? as u64, offset: r.get(5)? })))
}
pub fn set_telegram(c: &Db, t: &Telegram, now: u64) -> Result<()> {
    c.execute("INSERT INTO telegram_link (one, bot_token_box, chat_id, allowed_users, poller_dev, lease_until, update_offset, consent_at) VALUES (1,?,?,?,?,?,?,?)
               ON CONFLICT DO UPDATE SET bot_token_box = excluded.bot_token_box, chat_id = excluded.chat_id, allowed_users = excluded.allowed_users, poller_dev = excluded.poller_dev, lease_until = excluded.lease_until, update_offset = max(update_offset, excluded.update_offset)",
        params![t.token_box, t.chat_id, serde_json::json!(t.allowed).to_string(), t.poller, t.lease_until as i64, t.offset, now as i64])?;
    Ok(())
}
pub fn drop_telegram(c: &Db) -> Result<()> { c.execute("DELETE FROM telegram_link", [])?; Ok(()) }

// ------------------------------------------------------------------ clipboard and notifications
#[derive(Clone, Debug)]
pub struct Clip { pub id: Id, pub from: Id, pub kind: String, pub body: String, pub at: u64, pub expires_at: u64 }
pub fn add_clip(c: &Db, x: &Clip) -> Result<()> {
    c.execute("INSERT OR IGNORE INTO clip_item (clip_id, from_dev, kind, body, created_at, expires_at) VALUES (?,?,?,?,?,?)", params![x.id, x.from, x.kind, x.body, x.at as i64, x.expires_at as i64])?;
    Ok(())
}
pub fn clips(c: &Db, now: u64) -> Result<Vec<Clip>> {
    rows(c, "SELECT * FROM clip_item WHERE expires_at > ? ORDER BY created_at DESC LIMIT 50", [now as i64], |r| Ok(Clip { id: r.get(0)?, from: r.get(1)?, kind: r.get(2)?, body: r.get(3)?, at: r.get::<_, i64>(4)? as u64, expires_at: r.get::<_, i64>(5)? as u64 }))
}
pub fn notif_rule(c: &Db, package: &str) -> Result<Option<String>> { opt(c.prepare_cached("SELECT mode FROM notif_rule WHERE package = ?")?.query_row([package], |r| r.get(0))) }
pub fn notif_rules(c: &Db) -> Result<Vec<(String, String, bool)>> { rows(c, "SELECT package, mode, locked FROM notif_rule ORDER BY package", [], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?))) }
pub fn set_notif_rule(c: &Db, package: &str, mode: Option<&str>, now: u64) -> Result<()> {
    match mode {
        Some(m) => c.execute("INSERT INTO notif_rule (package, mode, updated_at) VALUES (?,?,?) ON CONFLICT DO UPDATE SET mode = excluded.mode, updated_at = excluded.updated_at", params![package, m, now as i64])?,
        None => c.execute("DELETE FROM notif_rule WHERE package = ?", [package])?,
    };
    Ok(())
}
/// Banking, password and authenticator apps. Shipped with the app; the owner cannot unlock them.
pub fn protect_packages(c: &Db, list: &[&str], now: u64) -> Result<()> {
    for p in list { c.execute("INSERT INTO notif_rule (package, mode, locked, updated_at) VALUES (?1,'never',1,?2) ON CONFLICT DO UPDATE SET mode = 'never', locked = 1 WHERE locked = 0", params![p, now as i64])?; }
    Ok(())
}

// ------------------------------------------------------------------ remote sessions
#[derive(Clone, Debug)]
pub struct SessionRow { pub id: Id, pub viewed: bool, pub peer: Id, pub grant: Option<Id>, pub scopes: Vec<String>, pub via: String, pub started: u64, pub ended: Option<u64>, pub reason: Option<String>, pub bytes_out: u64, pub bytes_in: u64 }
pub fn start_session(c: &Db, s: &SessionRow) -> Result<()> {
    c.execute("INSERT INTO remote_session (session_id, dir, peer_dev, grant_id, scopes, via, started_at) VALUES (?,?,?,?,?,?,?)", params![s.id, if s.viewed { "viewed" } else { "viewing" }, s.peer, s.grant, serde_json::json!(s.scopes).to_string(), s.via, s.started as i64])?;
    Ok(())
}
pub fn end_session(c: &Db, id: &Id, reason: &str, bytes_out: u64, bytes_in: u64, now: u64) -> Result<bool> {
    Ok(c.execute("UPDATE remote_session SET ended_at = ?, end_reason = ?, bytes_out = ?, bytes_in = ? WHERE session_id = ? AND ended_at IS NULL", params![now as i64, reason, bytes_out as i64, bytes_in as i64, id])? == 1)
}
/// Sessions that were open when the app died. They are over.
pub fn close_stale_sessions(c: &Db, now: u64) -> Result<()> { c.execute("UPDATE remote_session SET ended_at = ?, end_reason = 'error' WHERE ended_at IS NULL", [now as i64])?; Ok(()) }
pub fn sessions(c: &Db, limit: u32) -> Result<Vec<SessionRow>> {
    rows(c, "SELECT * FROM remote_session ORDER BY started_at DESC LIMIT ?", [limit], |r| Ok(SessionRow {
        id: r.get(0)?, viewed: r.get::<_, String>(1)? == "viewed", peer: r.get(2)?, grant: r.get(3)?, scopes: serde_json::from_str(&r.get::<_, String>(4)?).unwrap_or_default(), via: r.get(5)?, started: r.get::<_, i64>(6)? as u64,
        ended: r.get::<_, Option<i64>>(7)?.map(|e| e as u64), reason: r.get(8)?, bytes_out: r.get::<_, i64>(9)? as u64, bytes_in: r.get::<_, i64>(10)? as u64 }))
}
pub fn bytes_today(c: &Db, peer: &Id, now: u64) -> Result<u64> { Ok(c.query_row("SELECT coalesce(sum(bytes_out), 0) FROM remote_session WHERE peer_dev = ? AND dir = 'viewed' AND started_at > ?", params![peer, now as i64 - 86_400_000], |r| r.get::<_, i64>(0))? as u64) }

pub fn role_from(s: &str) -> pb::Role { match s { "admin" => pb::Role::Admin, "minor" => pb::Role::Minor, _ => pb::Role::Member } }

//! Phone health, driving, emergencies, check-ins, escorts and the medical card.
use crate::{misc, opt, rows, Db, Result};
use circle_proto::{pb, Id, Message};
use rusqlite::params;

// ------------------------------------------------------------------ health
const NETS: [&str; 8] = ["offline", "offline", "wifi", "2g", "3g", "4g", "5g", "wired"];
const PERMS: [&str; 3] = ["denied", "while_using", "always"];
fn index(list: &[&str], s: &str) -> i32 { list.iter().rposition(|x| *x == s).unwrap_or(0) as i32 }

pub fn save_health(c: &Db, device: &Id, h: &pb::DeviceHealth, at: u64) -> Result<()> {
    c.prepare_cached("INSERT INTO device_health (device_id, at, battery, charging, empty_in_min, net, wifi_place, gps_on, loc_perm, loc_precise, notif_ok, battery_free, power_saver, monitor_armed, app_version, os_version) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
        ON CONFLICT DO UPDATE SET at = excluded.at, battery = excluded.battery, charging = excluded.charging, empty_in_min = excluded.empty_in_min, net = excluded.net, wifi_place = excluded.wifi_place, gps_on = excluded.gps_on, loc_perm = excluded.loc_perm,
        loc_precise = excluded.loc_precise, notif_ok = excluded.notif_ok, battery_free = excluded.battery_free, power_saver = excluded.power_saver, monitor_armed = excluded.monitor_armed, app_version = excluded.app_version, os_version = excluded.os_version WHERE excluded.at >= at")?
        .execute(params![device, at as i64, h.battery.min(100), h.charging, (h.empty_in_min > 0).then_some(h.empty_in_min), NETS.get(h.net as usize).unwrap_or(&"offline"), (h.wifi_place.len() == 16).then_some(&h.wifi_place), h.gps_on,
            PERMS.get(h.loc_perm as usize).unwrap_or(&"denied"), h.loc_precise, h.notif_ok, h.battery_exempt, h.power_saver, h.monitor_armed, h.app_version, h.os_version])?;
    Ok(())
}
pub fn health(c: &Db, device: &Id) -> Result<Option<(pb::DeviceHealth, u64)>> {
    opt(c.query_row("SELECT * FROM device_health WHERE device_id = ?", [device], |r| Ok((pb::DeviceHealth {
        battery: r.get::<_, Option<u32>>(2)?.unwrap_or(0), charging: r.get(3)?, empty_in_min: r.get::<_, Option<u32>>(4)?.unwrap_or(0), net: index(&NETS, &r.get::<_, String>(5)?).max(1), wifi_place: r.get::<_, Option<Vec<u8>>>(6)?.unwrap_or_default(),
        gps_on: r.get(7)?, loc_perm: index(&PERMS, &r.get::<_, String>(8)?), loc_precise: r.get(9)?, notif_ok: r.get(10)?, battery_exempt: r.get(11)?, power_saver: r.get(12)?, monitor_armed: r.get(13)?, app_version: r.get(14)?, os_version: r.get(15)? },
        r.get::<_, i64>(1)? as u64))))
}
pub fn add_battery(c: &Db, t: u64, pct: u32, charging: bool) -> Result<()> { c.execute("INSERT OR REPLACE INTO battery_sample (t, pct, charging) VALUES (?,?,?)", params![t as i64, pct.min(100), charging])?; Ok(()) }
pub fn battery_since(c: &Db, t: u64) -> Result<Vec<(u64, u32, bool)>> { rows(c, "SELECT t, pct, charging FROM battery_sample WHERE t >= ? ORDER BY t", [t as i64], |r| Ok((r.get::<_, i64>(0)? as u64, r.get(1)?, r.get(2)?))) }

// ------------------------------------------------------------------ driving and crashes
#[derive(Clone, Debug)]
pub struct DriveEvent { pub id: Id, pub trip: Id, pub kind: String, pub at: u64, pub lat_e7: Option<i32>, pub lon_e7: Option<i32>, pub value: i64, pub length_ms: u64 }
pub fn add_drive_event(c: &Db, e: &DriveEvent) -> Result<()> {
    c.execute("INSERT INTO drive_event (event_id, trip_id, kind, at, lat_e7, lon_e7, value, length_ms) SELECT ?1, trip_id, ?3, ?4, ?5, ?6, ?7, ?8 FROM trip WHERE trip_id = ?2", params![e.id, e.trip, e.kind, e.at as i64, e.lat_e7, e.lon_e7, e.value, e.length_ms as i64])?;
    Ok(())
}
pub fn drive_events(c: &Db, trip: &Id) -> Result<Vec<DriveEvent>> {
    rows(c, "SELECT * FROM drive_event WHERE trip_id = ? ORDER BY at", [trip], |r| Ok(DriveEvent { id: r.get(0)?, trip: r.get(1)?, kind: r.get(2)?, at: r.get::<_, i64>(3)? as u64, lat_e7: r.get(4)?, lon_e7: r.get(5)?, value: r.get::<_, Option<i64>>(6)?.unwrap_or(0), length_ms: r.get::<_, Option<i64>>(7)?.unwrap_or(0) as u64 }))
}
pub struct Crash { pub id: Id, pub at: u64, pub lat_e7: Option<i32>, pub lon_e7: Option<i32>, pub peak_mg: u32, pub delta_v_cms: u32, pub baro_pa: Option<i32>, pub before_cms: u32, pub after_cms: u32, pub score: u32 }
pub fn add_crash(c: &Db, x: &Crash) -> Result<()> {
    c.execute("INSERT INTO crash_event (event_id, at, lat_e7, lon_e7, peak_mg, delta_v_cms, baro_pa, speed_before, speed_after, score, outcome) VALUES (?,?,?,?,?,?,?,?,?,?,'counting')", params![x.id, x.at as i64, x.lat_e7, x.lon_e7, x.peak_mg, x.delta_v_cms, x.baro_pa, x.before_cms, x.after_cms, x.score.min(100)])?;
    Ok(())
}
pub fn crash_outcome(c: &Db, sent: bool) -> Result<()> { c.execute("UPDATE crash_event SET outcome = ? WHERE outcome = 'counting'", [if sent { "sent" } else { "cancelled" }])?; Ok(()) }

// ------------------------------------------------------------------ SOS
pub const CAUSES: [&str; 6] = ["hold", "button", "widget", "crash", "escort", "test"];
#[derive(Clone, Debug, PartialEq)]
pub struct Sos { pub id: Id, pub device: Id, pub cause: String, pub silent: bool, pub opened: u64, pub sent: Option<u64>, pub closed: Option<u64>, pub reason: Option<String> }
fn sos_row(r: &rusqlite::Row) -> rusqlite::Result<Sos> { Ok(Sos { id: r.get(0)?, device: r.get(1)?, cause: r.get(2)?, silent: r.get(3)?, opened: r.get::<_, i64>(4)? as u64, sent: r.get::<_, Option<i64>>(5)?.map(|t| t as u64), closed: r.get::<_, Option<i64>>(6)?.map(|t| t as u64), reason: r.get(8)? }) }
/// One open incident per phone. False if this one is already known.
pub fn open_sos(c: &Db, id: &Id, device: &Id, cause: &str, silent: bool, sent: Option<u64>, now: u64) -> Result<bool> {
    if opt(c.query_row("SELECT 1 FROM sos_incident WHERE sos_id = ?", [id], |_| Ok(())))?.is_some() { return Ok(false) }
    c.execute("UPDATE sos_incident SET closed_at = ?, close_reason = 'safe' WHERE device_id = ? AND closed_at IS NULL", params![now as i64, device])?;
    c.execute("INSERT INTO sos_incident (sos_id, device_id, cause, silent, opened_at, sent_at) VALUES (?,?,?,?,?,?)", params![id, device, cause, silent, now as i64, sent.map(|t| t as i64)])?;
    Ok(true)
}
pub fn sos_sent(c: &Db, id: &Id, now: u64) -> Result<()> { c.execute("UPDATE sos_incident SET sent_at = ? WHERE sos_id = ? AND sent_at IS NULL", params![now as i64, id])?; Ok(()) }
pub fn close_sos(c: &Db, id: &Id, by: &Id, reason: &str, now: u64) -> Result<bool> { Ok(c.execute("UPDATE sos_incident SET closed_at = ?, closed_by = ?, close_reason = ? WHERE sos_id = ? AND closed_at IS NULL", params![now as i64, by, reason, id])? == 1) }
pub fn sos(c: &Db, id: &Id) -> Result<Option<Sos>> { opt(c.query_row("SELECT * FROM sos_incident WHERE sos_id = ?", [id], sos_row)) }
pub fn open_incidents(c: &Db) -> Result<Vec<Sos>> { rows(c, "SELECT * FROM sos_incident WHERE closed_at IS NULL ORDER BY opened_at", [], sos_row) }
pub fn incidents(c: &Db, limit: u32) -> Result<Vec<Sos>> { rows(c, "SELECT * FROM sos_incident ORDER BY opened_at DESC LIMIT ?", [limit], sos_row) }

#[derive(Clone, Debug)]
pub struct Delivery { pub channel: String, pub target: Vec<u8>, pub state: String, pub at: u64, pub error: Option<String>, pub remote_ref: Option<String> }
/// An answer is never replaced by a mere delivery report.
pub fn delivery(c: &Db, sos: &Id, channel: &str, target: &[u8], state: &str, now: u64, error: Option<&str>, remote_ref: Option<&str>) -> Result<()> {
    c.execute("INSERT INTO sos_delivery (sos_id, channel, target, state, at, error, remote_ref) SELECT sos_id, ?2, ?3, ?4, ?5, ?6, ?7 FROM sos_incident WHERE sos_id = ?1
        ON CONFLICT DO UPDATE SET state = excluded.state, at = excluded.at, error = excluded.error, remote_ref = coalesce(excluded.remote_ref, remote_ref) WHERE NOT (state = 'answered' OR (state = 'seen' AND excluded.state <> 'answered'))",
        params![sos, channel, target, state, now as i64, error, remote_ref])?;
    Ok(())
}
pub fn deliveries(c: &Db, sos: &Id) -> Result<Vec<Delivery>> { rows(c, "SELECT channel, target, state, at, error, remote_ref FROM sos_delivery WHERE sos_id = ? ORDER BY at", [sos], |r| Ok(Delivery { channel: r.get(0)?, target: r.get(1)?, state: r.get(2)?, at: r.get::<_, i64>(3)? as u64, error: r.get(4)?, remote_ref: r.get(5)? })) }
pub fn is_answered(c: &Db, sos: &Id) -> Result<bool> { Ok(c.query_row("SELECT EXISTS (SELECT 1 FROM sos_delivery WHERE sos_id = ? AND state IN ('seen','answered'))", [sos], |r| r.get(0))?) }

/// The sound around an SOS arrives in pieces. Returns the whole recording once the last piece is there.
pub fn add_clip(c: &Db, sos: &Id, index: u32, count: u32, data: &[u8]) -> Result<Option<Vec<u8>>> {
    if index >= count || count > 64 { return Ok(None) }
    c.execute("INSERT OR IGNORE INTO sos_clip (sos_id, idx, total, data) SELECT sos_id, ?2, ?3, ?4 FROM sos_incident WHERE sos_id = ?1", params![sos, index, count, data])?;
    clip(c, sos)
}
pub fn clip(c: &Db, sos: &Id) -> Result<Option<Vec<u8>>> {
    let parts: Vec<(u32, Vec<u8>)> = rows(c, "SELECT total, data FROM sos_clip WHERE sos_id = ? ORDER BY idx", [sos], |r| Ok((r.get(0)?, r.get(1)?)))?;
    Ok((!parts.is_empty() && parts.len() == parts[0].0 as usize).then(|| parts.into_iter().flat_map(|p| p.1).collect()))
}

// ------------------------------------------------------------------ check-ins and escorts
#[derive(Clone, Debug)]
pub struct CheckIn { pub id: Id, pub circle: Id, pub device: Id, pub at: u64, pub lat_e7: Option<i32>, pub lon_e7: Option<i32>, pub note: String }
pub fn add_check_in(c: &Db, x: &CheckIn) -> Result<bool> {
    let keep = misc::keep_days(c, "alerts")?;
    Ok(c.execute("INSERT OR IGNORE INTO check_in (check_id, circle_id, device_id, at, lat_e7, lon_e7, note, purge_at) VALUES (?,?,?,?,?,?,?,?)", params![x.id, x.circle, x.device, x.at as i64, x.lat_e7, x.lon_e7, x.note, x.at as i64 + keep * 86_400_000])? == 1)
}
pub fn check_ins(c: &Db, circle: &Id, since: u64) -> Result<Vec<CheckIn>> {
    rows(c, "SELECT check_id, circle_id, device_id, at, lat_e7, lon_e7, coalesce(note, '') FROM check_in WHERE circle_id = ? AND at >= ? ORDER BY at DESC LIMIT 200", params![circle, since as i64], |r| Ok(CheckIn { id: r.get(0)?, circle: r.get(1)?, device: r.get(2)?, at: r.get::<_, i64>(3)? as u64, lat_e7: r.get(4)?, lon_e7: r.get(5)?, note: r.get(6)? }))
}

#[derive(Clone, Debug, PartialEq)]
pub struct Escort { pub id: Id, pub circle: Id, pub device: Id, pub place: Option<Id>, pub lat_e7: Option<i32>, pub lon_e7: Option<i32>, pub started: u64, pub due: u64, pub grace_s: u32, pub state: String }
fn escort_row(r: &rusqlite::Row) -> rusqlite::Result<Escort> {
    Ok(Escort { id: r.get(0)?, circle: r.get(1)?, device: r.get(2)?, place: r.get(3)?, lat_e7: r.get(4)?, lon_e7: r.get(5)?, started: r.get::<_, i64>(6)? as u64, due: r.get::<_, i64>(7)? as u64, grace_s: r.get(8)?, state: r.get(9)? })
}
pub fn save_escort(c: &Db, e: &Escort) -> Result<()> {
    c.execute("INSERT INTO escort (escort_id, circle_id, device_id, dest_place, dest_lat_e7, dest_lon_e7, started_at, due_at, grace_s, state) VALUES (?,?,?,?,?,?,?,?,?,?) ON CONFLICT DO UPDATE SET due_at = excluded.due_at, state = excluded.state WHERE device_id = excluded.device_id",
        params![e.id, e.circle, e.device, e.place, e.lat_e7, e.lon_e7, e.started as i64, e.due as i64, e.grace_s, e.state])?;
    Ok(())
}
pub fn escort(c: &Db, id: &Id) -> Result<Option<Escort>> { opt(c.query_row("SELECT * FROM escort WHERE escort_id = ?", [id], escort_row)) }
pub fn running_escorts(c: &Db) -> Result<Vec<Escort>> { rows(c, "SELECT * FROM escort WHERE state IN ('running','extended','overdue') ORDER BY due_at", [], escort_row) }
pub fn escort_state(c: &Db, id: &Id, state: &str) -> Result<()> { c.execute("UPDATE escort SET state = ? WHERE escort_id = ?", params![state, id])?; Ok(()) }

// ------------------------------------------------------------------ medical card
/// The newest version wins. An empty newer card erases the content of the copy.
pub fn save_ice(c: &Db, user: &Id, card: &pb::IceCard, now: u64) -> Result<bool> {
    Ok(c.execute("INSERT INTO ice_card (user_id, version, body, sig, updated_at) VALUES (?,?,?,?,?) ON CONFLICT DO UPDATE SET version = excluded.version, body = excluded.body, sig = excluded.sig, updated_at = excluded.updated_at WHERE excluded.version > version",
        params![user, card.version, card.encode_to_vec(), card.sig, now as i64])? == 1)
}
pub fn ice(c: &Db, user: &Id) -> Result<Option<pb::IceCard>> { Ok(opt(c.query_row("SELECT body FROM ice_card WHERE user_id = ?", [user], |r| r.get::<_, Vec<u8>>(0)))?.and_then(|b| pb::IceCard::decode(b.as_slice()).ok())) }

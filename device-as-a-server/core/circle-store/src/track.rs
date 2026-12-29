//! Positions, trips, stops, places and arrivals: this phone's own and the copies it holds of others.
use crate::{misc, opt, rows, Db, Result};
use circle_proto::{location::Point, pb, Id};
use rusqlite::params;

pub const DAY_MS: i64 = 86_400_000;

// ------------------------------------------------------------------ positions
/// Stores an own fix under the next number. Numbers are never reused, so others can tell what they miss.
pub fn add_own(c: &Db, me: &Id, p: &Point, battery: Option<u32>, source: u32, trip: Option<&Id>, now: u64) -> Result<u64> {
    let seq = misc::get::<u64>(c, "loc_seq")?.unwrap_or(0) + 1;
    misc::set(c, "loc_seq", &seq)?;
    let keep = misc::keep_days(c, "location")?;
    c.prepare_cached("INSERT INTO location_point (device_id, seq, t, lat_e7, lon_e7, acc_dm, speed_cms, activity, source, battery, trip_id, purge_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?)")?
        .execute(params![me, seq as i64, p.t as i64, p.lat_e7, p.lon_e7, p.acc_dm, p.speed_cms, p.activity, source, battery, trip, now as i64 + keep * DAY_MS])?;
    Ok(seq)
}
/// Stores what another phone sent. `seq` 0 marks a live position that is not part of the history and replaces the last one.
pub fn add_batch(c: &Db, from: &Id, pts: &[Point], battery: u32, source: u32, keep_days: u32, now: u64) -> Result<usize> {
    let keep = keep_days.clamp(1, 90) as i64;
    let mut new = 0;
    for p in pts {
        let purge = p.t as i64 + keep * DAY_MS;
        if purge <= now as i64 || p.t > now + 600_000 { continue }
        let sql = if p.seq == 0 { "INSERT INTO location_point (device_id, seq, t, lat_e7, lon_e7, acc_dm, speed_cms, activity, source, battery, purge_at) VALUES (?,?,?,?,?,?,?,?,?,?,?)
                                   ON CONFLICT DO UPDATE SET t = excluded.t, lat_e7 = excluded.lat_e7, lon_e7 = excluded.lon_e7, acc_dm = excluded.acc_dm, speed_cms = excluded.speed_cms, activity = excluded.activity, battery = excluded.battery, purge_at = excluded.purge_at WHERE excluded.t > t" }
                  else { "INSERT OR IGNORE INTO location_point (device_id, seq, t, lat_e7, lon_e7, acc_dm, speed_cms, activity, source, battery, purge_at) VALUES (?,?,?,?,?,?,?,?,?,?,?)" };
        new += c.prepare_cached(sql)?.execute(params![from, p.seq as i64, p.t as i64, p.lat_e7, p.lon_e7, p.acc_dm, p.speed_cms, p.activity, source, battery.min(100), purge])?;
    }
    if let (Some(a), Some(b)) = (pts.first(), pts.last()) && a.seq > 0 { add_range(c, from, "loc", a.seq, b.seq)?; }
    Ok(new)
}
fn point(r: &rusqlite::Row) -> rusqlite::Result<Point> {
    Ok(Point { seq: r.get::<_, i64>(0)? as u64, t: r.get::<_, i64>(1)? as u64, lat_e7: r.get(2)?, lon_e7: r.get(3)?, acc_dm: r.get(4)?, speed_cms: r.get::<_, Option<u32>>(5)?.unwrap_or(0), activity: r.get(6)? })
}
const POINT: &str = "SELECT seq, t, lat_e7, lon_e7, acc_dm, speed_cms, activity FROM location_point p WHERE device_id = ?1";
pub fn latest(c: &Db, device: &Id) -> Result<Option<Point>> { opt(c.prepare_cached(&format!("{POINT} ORDER BY t DESC LIMIT 1"))?.query_row([device], point)) }
pub fn points(c: &Db, device: &Id, from: u64, to: u64) -> Result<Vec<Point>> { rows(c, &format!("{POINT} AND t BETWEEN ?2 AND ?3 AND seq > 0 ORDER BY t"), params![device, from as i64, to as i64], point) }
/// Own points for one viewer, without the hours in which that person was not to see them.
pub fn points_for(c: &Db, me: &Id, viewer: &Id, from_seq: u64, to_seq: u64, limit: u32) -> Result<Vec<Point>> {
    rows(c, &format!("{POINT} AND seq BETWEEN ?2 AND ?3 AND NOT EXISTS (SELECT 1 FROM quiet_time q WHERE q.user_id = ?4 AND p.t >= q.from_at AND (q.to_at IS NULL OR p.t < q.to_at)) ORDER BY seq LIMIT ?5"),
        params![me, from_seq.max(1) as i64, to_seq.min(i64::MAX as u64) as i64, viewer, limit], point)
}
pub fn seq_at(c: &Db, device: &Id, from: u64, to: u64) -> Result<Option<(u64, u64)>> {
    let r: (Option<i64>, Option<i64>) = c.query_row("SELECT min(seq), max(seq) FROM location_point WHERE device_id = ? AND seq > 0 AND t BETWEEN ? AND ?", params![device, from as i64, to as i64], |r| Ok((r.get(0)?, r.get(1)?)))?;
    Ok(match r { (Some(a), Some(b)) => Some((a as u64, b as u64)), _ => None })
}
pub fn purge_author(c: &Db, author: &Id, up_to: u64) -> Result<()> {
    c.execute("DELETE FROM location_point WHERE device_id = ? AND seq <= ?", params![author, up_to as i64])?;
    c.execute("DELETE FROM trip WHERE device_id = ?1 AND started_at <= coalesce((SELECT min(t) FROM location_point WHERE device_id = ?1), 9223372036854775807)", [author])?;
    c.execute("DELETE FROM visit WHERE device_id = ?1 AND arrived_at <= coalesce((SELECT min(t) FROM location_point WHERE device_id = ?1), 9223372036854775807)", [author])?;
    Ok(())
}
/// Starts or ends the time in which a person sees no exact position.
pub fn set_quiet(c: &Db, user: &Id, on: bool, now: u64) -> Result<()> {
    if on { c.execute("INSERT INTO quiet_time (user_id, from_at) SELECT ?1, ?2 WHERE NOT EXISTS (SELECT 1 FROM quiet_time WHERE user_id = ?1 AND to_at IS NULL) ON CONFLICT DO NOTHING", params![user, now as i64])?; }
    else { c.execute("UPDATE quiet_time SET to_at = ? WHERE user_id = ? AND to_at IS NULL", params![now as i64, user])?; }
    Ok(())
}

// ------------------------------------------------------------------ which numbers this phone already has
/// Joins the new range with those that touch it.
pub fn add_range(c: &Db, author: &Id, feed: &str, from: u64, to: u64) -> Result<()> {
    let (from, to) = (from as i64, to.max(from) as i64);
    let (a, b): (Option<i64>, Option<i64>) = c.query_row("SELECT min(from_seq), max(to_seq) FROM replica_range WHERE author_dev = ? AND feed = ? AND from_seq <= ? + 1 AND to_seq >= ? - 1", params![author, feed, to, from], |r| Ok((r.get(0)?, r.get(1)?)))?;
    let (from, to) = (from.min(a.unwrap_or(from)), to.max(b.unwrap_or(to)));
    c.execute("DELETE FROM replica_range WHERE author_dev = ? AND feed = ? AND from_seq >= ? AND to_seq <= ?", params![author, feed, from, to])?;
    c.execute("INSERT INTO replica_range (author_dev, feed, from_seq, to_seq) VALUES (?,?,?,?)", params![author, feed, from, to])?;
    Ok(())
}
pub fn ranges(c: &Db, author: &Id, feed: &str) -> Result<Vec<(u64, u64)>> { rows(c, "SELECT from_seq, to_seq FROM replica_range WHERE author_dev = ? AND feed = ? ORDER BY from_seq", params![author, feed], |r| Ok((r.get::<_, i64>(0)? as u64, r.get::<_, i64>(1)? as u64))) }
/// The holes between the ranges this phone has. The author fills them on request.
pub fn gaps(c: &Db, author: &Id, feed: &str) -> Result<Vec<(u64, u64)>> { Ok(ranges(c, author, feed)?.windows(2).map(|w| (w[0].1 + 1, w[1].0 - 1)).collect()) }

// ------------------------------------------------------------------ trips and stops
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Trip {
    pub id: Id, pub device: Id, pub mode: u32, pub start: u64, pub end: Option<u64>, pub distance_m: u32, pub moving_ms: u64, pub polyline: Vec<u8>,
    pub drive: Option<Drive>, pub start_place: Option<Id>, pub end_place: Option<Id>,
}
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Drive { pub top_speed_cms: u32, pub hard_brakes: u32, pub rapid_accels: u32, pub phone_use_ms: u64 }

pub fn save_trip(c: &Db, t: &Trip, keep_days: i64) -> Result<()> {
    let d = t.drive;
    c.execute("INSERT INTO trip (trip_id, device_id, mode, started_at, ended_at, start_place, end_place, distance_m, moving_ms, top_speed_cms, hard_brakes, rapid_accels, phone_use_ms, polyline, purge_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
               ON CONFLICT DO UPDATE SET mode = excluded.mode, ended_at = excluded.ended_at, end_place = excluded.end_place, distance_m = excluded.distance_m, moving_ms = excluded.moving_ms, top_speed_cms = excluded.top_speed_cms,
               hard_brakes = excluded.hard_brakes, rapid_accels = excluded.rapid_accels, phone_use_ms = excluded.phone_use_ms, polyline = excluded.polyline WHERE device_id = excluded.device_id",
        params![t.id, t.device, t.mode, t.start as i64, t.end.map(|e| e as i64), t.start_place, t.end_place, t.distance_m, t.moving_ms as i64, d.map(|d| d.top_speed_cms), d.map(|d| d.hard_brakes), d.map(|d| d.rapid_accels), d.map(|d| d.phone_use_ms as i64), t.polyline, t.start as i64 + keep_days * DAY_MS])?;
    Ok(())
}
fn trip_row(r: &rusqlite::Row) -> rusqlite::Result<Trip> {
    let top: Option<u32> = r.get(9)?;
    Ok(Trip { id: r.get(0)?, device: r.get(1)?, mode: r.get(2)?, start: r.get::<_, i64>(3)? as u64, end: r.get::<_, Option<i64>>(4)?.map(|e| e as u64), start_place: r.get(5)?, end_place: r.get(6)?, distance_m: r.get(7)?, moving_ms: r.get::<_, i64>(8)? as u64,
        drive: match top { Some(t) => Some(Drive { top_speed_cms: t, hard_brakes: r.get(10)?, rapid_accels: r.get(11)?, phone_use_ms: r.get::<_, i64>(12)? as u64 }), None => None }, polyline: r.get::<_, Option<Vec<u8>>>(13)?.unwrap_or_default() })
}
pub fn trips(c: &Db, device: &Id, from: u64, to: u64) -> Result<Vec<Trip>> {
    rows(c, "SELECT * FROM trip WHERE device_id = ? AND started_at < ? AND coalesce(ended_at, started_at) >= ? ORDER BY started_at", params![device, to as i64, from as i64], trip_row)
}
/// The driving numbers of one trip, removed because the owner was a passenger.
pub fn was_passenger(c: &Db, trip: &Id) -> Result<()> {
    c.execute("UPDATE trip SET top_speed_cms = NULL, hard_brakes = NULL, rapid_accels = NULL, phone_use_ms = NULL WHERE trip_id = ?", [trip])?;
    c.execute("DELETE FROM drive_event WHERE trip_id = ?", [trip])?;
    Ok(())
}
#[derive(Clone, Debug, PartialEq)]
pub struct Visit { pub id: Id, pub device: Id, pub place: Option<Id>, pub lat_e7: i32, pub lon_e7: i32, pub arrived: u64, pub left: Option<u64> }
pub fn save_visit(c: &Db, v: &Visit, keep_days: i64) -> Result<()> {
    c.execute("INSERT INTO visit (visit_id, device_id, place_id, lat_e7, lon_e7, arrived_at, left_at, purge_at) VALUES (?,?,?,?,?,?,?,?) ON CONFLICT DO UPDATE SET place_id = excluded.place_id, left_at = excluded.left_at, lat_e7 = excluded.lat_e7, lon_e7 = excluded.lon_e7",
        params![v.id, v.device, v.place, v.lat_e7, v.lon_e7, v.arrived as i64, v.left.map(|l| l as i64), v.arrived as i64 + keep_days * DAY_MS])?;
    Ok(())
}
pub fn leave_visit(c: &Db, id: &Id, at: u64) -> Result<()> { c.execute("UPDATE visit SET left_at = max(arrived_at, ?) WHERE visit_id = ?", params![at as i64, id])?; Ok(()) }
pub fn visits(c: &Db, device: &Id, from: u64, to: u64) -> Result<Vec<Visit>> {
    rows(c, "SELECT visit_id, device_id, place_id, lat_e7, lon_e7, arrived_at, left_at FROM visit WHERE device_id = ? AND arrived_at < ? AND coalesce(left_at, 9223372036854775807) >= ? ORDER BY arrived_at", params![device, to as i64, from as i64], |r| Ok(Visit {
        id: r.get(0)?, device: r.get(1)?, place: r.get(2)?, lat_e7: r.get(3)?, lon_e7: r.get(4)?, arrived: r.get::<_, i64>(5)? as u64, left: r.get::<_, Option<i64>>(6)?.map(|l| l as u64) }))
}

// ------------------------------------------------------------------ places
#[derive(Clone, Debug, PartialEq)]
pub struct Place { pub id: Id, pub circle: Id, pub name: String, pub icon: String, pub lat_e7: i32, pub lon_e7: i32, pub radius_m: u32, pub exit_pad_m: u32, pub enter_dwell_s: u32, pub exit_dwell_s: u32, pub wifi_salt: Vec<u8>, pub version: u64, pub deleted: bool }

/// The highest version wins, then the higher author id, so all phones end up with the same place. True if it changed.
pub fn save_place(c: &Db, circle: &Id, d: &pb::PlaceDef, by: &Id, now: u64) -> Result<bool> {
    let changed = c.execute("INSERT INTO place (place_id, circle_id, name, icon, lat_e7, lon_e7, radius_m, exit_pad_m, enter_dwell_s, exit_dwell_s, wifi_salt, version, updated_by, deleted_at) VALUES (?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13,?14)
        ON CONFLICT DO UPDATE SET name = excluded.name, icon = excluded.icon, lat_e7 = excluded.lat_e7, lon_e7 = excluded.lon_e7, radius_m = excluded.radius_m, exit_pad_m = excluded.exit_pad_m, enter_dwell_s = excluded.enter_dwell_s,
        exit_dwell_s = excluded.exit_dwell_s, wifi_salt = excluded.wifi_salt, version = excluded.version, updated_by = excluded.updated_by, deleted_at = excluded.deleted_at
        WHERE circle_id = excluded.circle_id AND (excluded.version, excluded.updated_by) > (version, updated_by)",
        params![d.place_id, circle, d.name, d.icon, d.lat_e7, d.lon_e7, d.radius_m.clamp(100, 5000), d.exit_pad_m.min(500), d.enter_dwell_s.min(900), d.exit_dwell_s.min(900), d.wifi_salt, d.version as i64, by, d.deleted.then_some(now as i64)])? == 1;
    if changed {
        c.execute("DELETE FROM place_wifi WHERE place_id = ?", [&d.place_id])?;
        for h in d.bssid_hashes.iter().filter(|h| h.len() == 32).take(32) { c.execute("INSERT OR IGNORE INTO place_wifi (place_id, bssid_hash, confirmed_at) VALUES (?,?,?)", params![d.place_id, h, now as i64])?; }
        if d.deleted { c.execute("DELETE FROM geofence_state WHERE place_id = ?", [&d.place_id])?; c.execute("DELETE FROM place_alert WHERE place_id = ?", [&d.place_id])?; }
    }
    Ok(changed)
}
const PLACE: &str = "SELECT place_id, circle_id, name, icon, lat_e7, lon_e7, radius_m, exit_pad_m, enter_dwell_s, exit_dwell_s, coalesce(wifi_salt, x''), version, deleted_at IS NOT NULL FROM place";
fn place_row(r: &rusqlite::Row) -> rusqlite::Result<Place> {
    Ok(Place { id: r.get(0)?, circle: r.get(1)?, name: r.get(2)?, icon: r.get(3)?, lat_e7: r.get(4)?, lon_e7: r.get(5)?, radius_m: r.get(6)?, exit_pad_m: r.get(7)?, enter_dwell_s: r.get(8)?, exit_dwell_s: r.get(9)?, wifi_salt: r.get(10)?, version: r.get::<_, i64>(11)? as u64, deleted: r.get(12)? })
}
pub fn places(c: &Db) -> Result<Vec<Place>> { rows(c, &format!("{PLACE} WHERE deleted_at IS NULL ORDER BY name COLLATE NOCASE"), [], place_row) }
pub fn place(c: &Db, id: &[u8]) -> Result<Option<Place>> { opt(c.query_row(&format!("{PLACE} WHERE place_id = ?"), [id], place_row)) }
/// Including deleted ones, so that a phone which missed the deletion learns of it.
pub fn place_defs(c: &Db, circle: &Id) -> Result<Vec<pb::PlaceDef>> {
    rows(c, &format!("{PLACE} WHERE circle_id = ?"), [circle], place_row)?.into_iter().map(|p| def_of(c, &p)).collect()
}
pub fn def_of(c: &Db, p: &Place) -> Result<pb::PlaceDef> {
    Ok(pb::PlaceDef { place_id: p.id.to_vec(), name: p.name.clone(), icon: p.icon.clone(), lat_e7: p.lat_e7, lon_e7: p.lon_e7, radius_m: p.radius_m, exit_pad_m: p.exit_pad_m, enter_dwell_s: p.enter_dwell_s, exit_dwell_s: p.exit_dwell_s,
        wifi_salt: p.wifi_salt.clone(), bssid_hashes: routers(c, &p.id)?.into_iter().map(|h| h.to_vec()).collect(), version: p.version, deleted: p.deleted })
}
pub fn routers(c: &Db, place: &Id) -> Result<Vec<[u8; 32]>> { rows(c, "SELECT bssid_hash FROM place_wifi WHERE place_id = ?", [place], |r| r.get(0)) }
pub fn add_router(c: &Db, place: &Id, hash: &[u8; 32], now: u64) -> Result<()> { c.execute("INSERT INTO place_wifi (place_id, bssid_hash, confirmed_at) VALUES (?,?,?) ON CONFLICT DO UPDATE SET confirmed_at = excluded.confirmed_at", params![place, hash, now as i64])?; Ok(()) }
pub fn drop_router(c: &Db, place: &Id, hash: &[u8; 32]) -> Result<()> { c.execute("DELETE FROM place_wifi WHERE place_id = ? AND bssid_hash = ?", params![place, hash])?; Ok(()) }

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Fence { pub inside: bool, pub since: Option<u64>, pub good: u32 }
pub fn fence(c: &Db, place: &Id, device: &Id) -> Result<Option<Fence>> {
    opt(c.query_row("SELECT state, since, good_fixes FROM geofence_state WHERE place_id = ? AND device_id = ?", params![place, device], |r| {
        let (s, since): (String, i64) = (r.get(0)?, r.get(1)?);
        Ok(Fence { inside: matches!(s.as_str(), "inside" | "leaving"), since: matches!(s.as_str(), "entering" | "leaving").then_some(since as u64), good: r.get(2)? }) }))
}
pub fn save_fence(c: &Db, place: &Id, device: &Id, f: &Fence, now: u64) -> Result<()> {
    let state = match (f.inside, f.since) { (true, None) => "inside", (true, _) => "leaving", (false, None) => "outside", _ => "entering" };
    c.prepare_cached("INSERT INTO geofence_state (place_id, device_id, state, since, good_fixes) VALUES (?1,?2,?3,?4,?5) ON CONFLICT DO UPDATE SET since = CASE WHEN state = excluded.state THEN since ELSE excluded.since END, state = excluded.state, good_fixes = excluded.good_fixes")?
        .execute(params![place, device, state, f.since.unwrap_or(now) as i64, f.good])?;
    Ok(())
}
/// Where a phone is right now, in words the owner chose. The most recent arrival wins.
pub fn at_place(c: &Db, device: &Id) -> Result<Option<(Place, u64)>> {
    opt(c.query_row(&format!("SELECT p.*, s.since FROM ({PLACE} WHERE deleted_at IS NULL) p JOIN geofence_state s USING (place_id) WHERE s.device_id = ? AND s.state IN ('inside','leaving') ORDER BY p.radius_m LIMIT 1"), [device], |r| Ok((place_row(r)?, r.get::<_, i64>(13)? as u64))))
}

#[derive(Clone, Debug)]
pub struct Crossing { pub id: Id, pub place: Id, pub device: Id, pub arrived: bool, pub at: u64, pub source: String }
/// False if this arrival or departure was already known.
pub fn add_crossing(c: &Db, x: &Crossing) -> Result<bool> {
    let keep = misc::keep_days(c, "alerts")?;
    let new = c.execute("INSERT OR IGNORE INTO place_event (event_id, place_id, device_id, kind, at, source, purge_at) VALUES (?,?,?,?,?,?,?)", params![x.id, x.place, x.device, if x.arrived { "arrive" } else { "leave" }, x.at as i64, x.source, x.at as i64 + keep * DAY_MS])? == 1;
    if new { c.execute("INSERT INTO geofence_state (place_id, device_id, state, since) SELECT place_id, ?2, ?3, ?4 FROM place WHERE place_id = ?1 ON CONFLICT DO UPDATE SET state = excluded.state, since = excluded.since WHERE excluded.since >= since", params![x.place, x.device, if x.arrived { "inside" } else { "outside" }, x.at as i64])?; }
    Ok(new)
}
pub fn crossings(c: &Db, device: Option<&Id>, since: u64, limit: u32) -> Result<Vec<Crossing>> {
    rows(c, "SELECT event_id, place_id, device_id, kind = 'arrive', at, source FROM place_event WHERE (?1 IS NULL OR device_id = ?1) AND at >= ?2 ORDER BY at DESC LIMIT ?3", params![device, since as i64, limit], |r| Ok(Crossing { id: r.get(0)?, place: r.get(1)?, device: r.get(2)?, arrived: r.get(3)?, at: r.get::<_, i64>(4)? as u64, source: r.get(5)? }))
}

#[derive(Clone, Debug, PartialEq)]
pub struct Watch { pub place: Id, pub subject: Id, pub watcher: Id, pub on_arrive: bool, pub on_leave: bool, pub muted: bool }
pub fn save_watch(c: &Db, w: &pb::PlaceWatch) -> Result<()> {
    if w.off { c.execute("DELETE FROM place_alert WHERE place_id = ? AND subject_user = ? AND watcher_user = ?", params![w.place_id, w.subject, w.watcher])?; }
    else { c.execute("INSERT INTO place_alert (place_id, subject_user, watcher_user, on_arrive, on_leave) SELECT place_id, ?2, ?3, ?4, ?5 FROM place WHERE place_id = ?1 ON CONFLICT DO UPDATE SET on_arrive = excluded.on_arrive, on_leave = excluded.on_leave", params![w.place_id, w.subject, w.watcher, w.on_arrive, w.on_leave])?; }
    Ok(())
}
/// Every rule about any circle, so nobody is watched without seeing it.
pub fn watches(c: &Db) -> Result<Vec<Watch>> { rows(c, "SELECT place_id, subject_user, watcher_user, on_arrive, on_leave, muted FROM place_alert", [], |r| Ok(Watch { place: r.get(0)?, subject: r.get(1)?, watcher: r.get(2)?, on_arrive: r.get(3)?, on_leave: r.get(4)?, muted: r.get(5)? })) }
pub fn mute_watch(c: &Db, place: &Id, subject: &Id, watcher: &Id, on: bool) -> Result<()> { c.execute("UPDATE place_alert SET muted = ? WHERE place_id = ? AND subject_user = ? AND watcher_user = ?", params![on, place, subject, watcher])?; Ok(()) }
/// Who hears about an arrival or departure of `subject`.
pub fn watchers(c: &Db, place: &Id, subject: &Id, arrived: bool) -> Result<Vec<Id>> {
    rows(c, "SELECT watcher_user FROM place_alert WHERE place_id = ? AND subject_user = ? AND muted = 0 AND CASE WHEN ? THEN on_arrive ELSE on_leave END = 1 AND watcher_user <> subject_user", params![place, subject, arrived], |r| r.get(0))
}

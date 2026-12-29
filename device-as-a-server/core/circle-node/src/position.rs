//! Where this phone is, who may know it, and what the others have shared.
use crate::{api::*, node::*, people::*, recv::Msg, send::Post};
use circle_crypto::{derive, handle::Class, relaybox};
use circle_engine::{battery, crash::Detector, engine::{self, Shown}, geo, wifi::Learner, Activity, Context, Engine};
use circle_proto::{ids, location::{self, Point}, pb, Body, Id};
use circle_store::{circle, grants, misc, queue, ratchets, safety, track, Db};
use std::{collections::HashMap, time::Duration};

#[derive(uniffi::Enum, Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Motion { #[default] Unknown, Still, Walk, Run, Bike, Car }
impl Motion {
    fn from(n: u32) -> Self { [Self::Unknown, Self::Still, Self::Walk, Self::Run, Self::Bike, Self::Car].get(n as usize).copied().unwrap_or_default() }
    fn activity(self) -> Activity { Activity::from_code(self as u32) }
}
/// One reading of the phone's receiver.
#[derive(uniffi::Record, Clone, Debug, Default)]
pub struct GpsFix { pub at_ms: i64, pub lat: f64, pub lon: f64, pub accuracy_m: f64, pub speed_mps: Option<f64>, pub motion: Option<Motion>, pub mock: bool }
#[derive(uniffi::Enum, Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum LocationAccess { #[default] Denied, WhileUsing, Always }
/// What the phone knows about itself.
#[derive(uniffi::Record, Clone, Debug, Default, PartialEq)]
pub struct HealthReport { pub battery: i32, pub charging: bool, pub gps_on: bool, pub location: LocationAccess, pub precise: bool, pub notifications: bool, pub battery_exempt: bool, pub power_saver: bool, pub monitor_armed: bool }
#[derive(uniffi::Record, Clone, Debug)]
pub struct HealthInfo { pub report: HealthReport, pub empty_in_min: i32, pub net: Net, pub app_version: String, pub os_version: String, pub at_ms: i64 }
/// One phone on the map.
#[derive(uniffi::Record, Clone, Debug)]
pub struct Spot {
    pub device: String, pub user: String, pub name: String, pub phone: String, pub me: bool, pub has_position: bool,
    pub lat: f64, pub lon: f64, pub accuracy_m: f64, pub speed_mps: f64, pub motion: Motion, pub at_ms: i64,
    /// Name of the place it is in, by position or by Wi-Fi.
    pub place: String, pub place_since_ms: i64, pub sharing: Sharing, /** nothing heard for three heartbeats */ pub stale: bool, pub seen_ms: i64, pub health: Option<HealthInfo>,
}
#[derive(uniffi::Record, Clone, Copy, Debug, PartialEq)]
pub struct Coord { pub lat: f64, pub lon: f64, pub at_ms: i64 }
#[derive(uniffi::Record, Clone, Debug)]
pub struct DriveInfo { pub top_speed_mps: f64, pub hard_brakes: i32, pub rapid_accels: i32, pub phone_use_ms: i64 }
#[derive(uniffi::Record, Clone, Debug)]
pub struct TripInfo { pub id: String, pub motion: Motion, pub start_ms: i64, pub end_ms: i64, pub distance_m: i32, pub moving_ms: i64, pub path: Vec<Coord>, pub drive: Option<DriveInfo>, pub from_place: String, pub to_place: String }
#[derive(uniffi::Record, Clone, Debug)]
pub struct StopInfo { pub place: String, pub lat: f64, pub lon: f64, pub arrived_ms: i64, /** 0: still there */ pub left_ms: i64 }
#[derive(uniffi::Record, Clone, Debug)]
pub struct Timeline { pub points: Vec<Coord>, pub trips: Vec<TripInfo>, pub stops: Vec<StopInfo> }

/// The engine with everything it needs between two readings.
#[derive(Default)]
pub(crate) struct Follow {
    pub engine: Engine, pub crash: Detector, pub learner: Learner, loaded: bool, pub places: Vec<engine::Place>, pub wifi: Vec<Id>, pub router: Option<String>,
    pub last: Option<Shown>, sent: Tracking, battery: Option<u32>, charging: bool, limit: Option<f64>, in_hand: bool, pub drive: bool, pub crash_on: bool, inside: HashMap<Id, bool>,
}
/// Someone who follows this phone live.
pub(crate) struct Watcher { pub name: String, pub until: u64, pub sent: u64 }

const HISTORY_MS: u64 = 15 * MINUTE;
const STALE_MS: u64 = 45 * MINUTE;
pub(crate) fn net_code(n: Net) -> i32 { match n { Net::Offline => 1, Net::Wifi => 2, Net::Mobile2g => 3, Net::Mobile3g => 4, Net::Mobile4g => 5, Net::Mobile5g => 6, Net::Wired => 7 } }
fn net_from(n: i32) -> Net { [Net::Offline, Net::Offline, Net::Wifi, Net::Mobile2g, Net::Mobile3g, Net::Mobile4g, Net::Mobile5g, Net::Wired].get(n as usize).copied().unwrap_or_default() }
pub(crate) fn coord(lat_e7: i32, lon_e7: i32, at: u64) -> Coord { Coord { lat: geo::deg(lat_e7), lon: geo::deg(lon_e7), at_ms: at as i64 } }

#[uniffi::export]
impl Node {
    /// Readings of the receiver, oldest first. The answer is a `Track` event whenever the pace should change.
    pub fn fixes(&self, fixes: Vec<GpsFix>) -> Res<()> {
        if !self.has_identity() { return Ok(()) }
        for f in fixes {
            let now = self.now();
            let at = f.at_ms.max(0) as u64;
            if let Some(v) = f.speed_mps { let hit = { let mut g = self.follow.lock(); if g.crash_on { g.crash.speed(at, v) } else { None } }; if let Some(c) = hit { self.crashed(c)?; } }
            let fix = engine::Fix { t: at, lat: f.lat, lon: f.lon, acc_m: f.accuracy_m, speed: f.speed_mps, activity: f.motion.map(Motion::activity), mock: f.mock };
            let ev = self.step(|e, c, id| e.fix(now, &fix, c, id));
            if let Some(p) = ev.iter().rev().find_map(|e| if let engine::Event::Point { p, .. } = e { Some(*p) } else { None }) { self.follow.lock().last = Some(p); }
            self.record(ev)?;
            self.send_live();
        }
        self.learn_router()?;
        self.near_destination()?;
        self.replan();
        Ok(())
    }
    /// The system noticed a kind of movement, or the phone crossed a fence. Fixes should follow at once.
    pub fn motion(&self, m: Motion) { let now = self.now(); self.follow.lock().engine.hint(now, m.activity()); self.replan(); }
    /// The posted speed limit, if the map knows it, and whether the unlocked phone is in someone's hand.
    pub fn driving(&self, limit_mps: Option<f64>, in_hand: bool) { let mut g = self.follow.lock(); (g.limit, g.in_hand) = (limit_mps, in_hand); }
    /// How the phone should follow its position right now.
    pub fn tracking(&self) -> Tracking { self.replan(); self.follow.lock().sent.clone() }

    /// Call when any of it changes and at least with every position.
    pub fn health(&self, h: HealthReport) -> Res<()> {
        let (me, now, net) = (self.me()?, self.now(), self.mem.lock().net);
        let (wifi, old) = { let mut g = self.follow.lock(); let old = (g.battery, g.charging); (g.battery, g.charging) = (Some(h.battery.clamp(0, 100) as u32), h.charging); (g.wifi.first().map(|w| w.to_vec()).unwrap_or_default(), old) };
        self.write(|t, fx| {
            let before = safety::health(t, &me.device)?.map(|b| b.0);
            if old != (Some(h.battery as u32), h.charging) { safety::add_battery(t, now, h.battery.clamp(0, 100) as u32, h.charging)?; }
            let empty = if h.charging { None } else { battery::empty_in_min(&safety::battery_since(t, now - 12 * HOUR)?) };
            let new = pb::DeviceHealth { battery: h.battery.clamp(0, 100) as u32, charging: h.charging, empty_in_min: empty.unwrap_or(0), net: net_code(net), wifi_place: wifi, gps_on: h.gps_on, loc_perm: h.location as i32, loc_precise: h.precise, notif_ok: h.notifications,
                battery_exempt: h.battery_exempt, power_saver: h.power_saver, app_version: self.cfg.app_version.clone(), os_version: self.cfg.os_version.clone(), monitor_armed: h.monitor_armed };
            safety::save_health(t, &me.device, &new, now)?;
            fx.changed(What::Positions);
            // A phone that can no longer say where it is tells its circle at once, and again after ten minutes, then loudly.
            let blind = |x: &pb::DeviceHealth| !x.gps_on || x.loc_perm != 2 || !x.loc_precise;
            if before.as_ref().is_none_or(|b| blind(b) != blind(&new)) && (before.is_some() || blind(&new)) {
                self.tell_health(t, fx, &new, false)?;
                if blind(&new) { fx.then(move |n| n.set_timer(Timer::Blind, now + 10 * MINUTE)); }
            }
            let shift = before.as_ref().is_none_or(|b| b.charging != new.charging || b.battery / 10 != new.battery / 10 || b.wifi_place != new.wifi_place || b.monitor_armed != new.monitor_armed);
            if shift { fx.then(|n| n.publish_slots(false)); }
            Ok(())
        })?;
        self.replan();
        Ok(())
    }

    /// Everyone's last known position and state.
    pub fn map(&self, circle: String) -> Res<Vec<Spot>> {
        let (me, k, now) = (self.me()?, id(&circle)?, self.now());
        Ok(self.store.read(|c| {
            let mut out = vec![];
            let mut all: Vec<(Id, Id, String, Option<i64>)> = circle::peers_of_circle(c, &k)?.into_iter().map(|p| (p.device_id, p.user_id, p.label, p.last_seen)).collect();
            all.insert(0, (me.device, me.user, misc::get(c, "label")?.unwrap_or_default(), Some(now as i64)));
            for (d, u, phone, seen) in all {
                if circle::is_blocked(c, &u)? { continue }
                let (p, h) = (track::latest(c, &d)?, safety::health(c, &d)?);
                let (mode, ..) = circle::sharing(c, &k, &u, now)?;
                let wifi = match &h { Some((h, at)) if h.wifi_place.len() == 16 => track::place(c, &h.wifi_place)?.map(|x| (x.name, *at)), _ => None };
                let place = match &p { Some(p) if mode == "precise" => place_at(c, (geo::deg(p.lat_e7), geo::deg(p.lon_e7)))?.map(|x| (x.name, track::at_place(c, &d).ok().flatten().filter(|a| a.0.id == x.id).map_or(p.t, |a| a.1))), _ => None };
                let (place, since) = place.or(wifi).unwrap_or_default();
                let seen = seen.unwrap_or(0).max(p.map_or(0, |p| p.t as i64));
                let q = p.unwrap_or_default();
                out.push(Spot { device: hex(&d), user: hex(&u), name: circle::name_of(c, &u)?.unwrap_or_default().0, phone, me: d == me.device, has_position: p.is_some(), lat: geo::deg(q.lat_e7), lon: geo::deg(q.lon_e7), accuracy_m: q.acc_dm as f64 / 10.0,
                    speed_mps: q.speed_cms as f64 / 100.0, motion: Motion::from(q.activity), at_ms: q.t as i64, place, place_since_ms: since as i64, sharing: sharing_from(&mode), stale: d != me.device && now as i64 - seen > STALE_MS as i64, seen_ms: seen, health: h.map(|(h, at)| health_info(&h, at)) });
            }
            Ok(out)
        })?)
    }
    /// What this phone holds of a phone's past: its own, or what its owner shared.
    pub fn history(&self, device: String, from_ms: i64, to_ms: i64) -> Res<Timeline> {
        let (d, a, b) = (id(&device)?, from_ms.max(0) as u64, to_ms.max(0) as u64);
        Ok(self.store.read(|c| {
            let name = |p: &Option<Id>| -> String { p.and_then(|p| track::place(c, &p).ok().flatten()).filter(|p| !p.deleted).map(|p| p.name).unwrap_or_default() };
            Ok(Timeline {
                points: track::points(c, &d, a, b)?.iter().map(|p| coord(p.lat_e7, p.lon_e7, p.t)).collect(),
                trips: track::trips(c, &d, a, b)?.into_iter().map(|t| TripInfo { id: hex(&t.id), motion: Motion::from(t.mode), start_ms: t.start as i64, end_ms: t.end.unwrap_or(0) as i64, distance_m: t.distance_m as i32, moving_ms: t.moving_ms as i64,
                    path: geo::decode_path(&t.polyline).unwrap_or_default().into_iter().map(|p| Coord { lat: p.0, lon: p.1, at_ms: 0 }).collect(), from_place: name(&t.start_place), to_place: name(&t.end_place),
                    drive: t.drive.map(|d| DriveInfo { top_speed_mps: d.top_speed_cms as f64 / 100.0, hard_brakes: d.hard_brakes as i32, rapid_accels: d.rapid_accels as i32, phone_use_ms: d.phone_use_ms as i64 }) }).collect(),
                stops: track::visits(c, &d, a, b)?.into_iter().map(|v| StopInfo { place: Some(name(&v.place)).filter(|n| !n.is_empty()).unwrap_or_else(|| place_at(c, (geo::deg(v.lat_e7), geo::deg(v.lon_e7))).ok().flatten().map(|p| p.name).unwrap_or_default()), lat: geo::deg(v.lat_e7), lon: geo::deg(v.lon_e7), arrived_ms: v.arrived as i64, left_ms: v.left.unwrap_or(0) as i64 }).collect(),
            })
        })?)
    }
    /// The numbers of this drive are not about the owner of the phone.
    pub fn was_passenger(&self, trip: String) -> Res<()> {
        let (me, k) = (self.me()?, id(&trip)?);
        self.write(|t, fx| {
            track::was_passenger(t, &k)?;
            fx.changed(What::Trips);
            if let Some(x) = track::trips(t, &me.device, 0, u64::MAX >> 1)?.into_iter().find(|x| x.id == k) { self.send_trip(t, fx, &x, None)?; }
            Ok(())
        })
    }
    pub fn keep_days(&self) -> Res<i64> { Ok(self.store.read(|c| misc::keep_days(c, "location"))?) }
    /// 7, 30 or 90 days. Copies on other phones obey the same limit.
    pub fn set_keep_days(&self, days: i64) -> Res<()> {
        if ![7, 30, 90].contains(&days) { return Err(input("7, 30 or 90 days")) }
        let me = self.me()?;
        self.write(|t, _| { misc::set_keep_days(t, "location", days, &me.device)?; Ok(misc::purge(t, self.now())?) })
    }
    /// Deletes the own past here and on every phone that has a copy.
    pub fn erase_history(&self) -> Res<()> {
        let me = self.me()?;
        self.write(|t, fx| {
            let last = misc::get::<u64>(t, "loc_seq")?.unwrap_or(0);
            track::purge_author(t, &me.device, last)?;
            fx.changed(What::Trips);
            for k in circle::circles(t)? { self.post_circle(t, fx, &k.id, Body::HistoryPurge(pb::HistoryPurge { up_to_seq: last }), Post::control().merge("purge"))?; }
            Ok(())
        })
    }

    /// Exact, city level, or paused, for one circle; `until_ms` 0 means until changed. Emergencies stay exact.
    pub fn set_sharing(&self, circle: String, mode: Sharing, until_ms: i64, bot: bool) -> Res<()> {
        let (me, k) = (self.me()?, id(&circle)?);
        self.write(|t, fx| {
            circle::set_sharing(t, &k, &me.user, sharing_name(mode), (until_ms > 0).then_some(until_ms as u64), bot)?;
            self.sharing_changed(t, fx)
        })
    }
    /// Follows another phone live, as long as this is repeated by the app's screen being open.
    pub fn watch(&self, device: String, on: bool) -> Res<()> {
        let d = id(&device)?;
        { let mut m = self.mem.lock(); if on { m.watching.insert(d); } else if !m.watching.remove(&d) { return Ok(()) } }
        self.ask_live(&d, on);
        if on { self.sooner(Timer::Watching, self.now() + 45_000); }
        Ok(())
    }
    /// Measure drives (only for the owner, until someone gets `drive.read`) and watch for crashes. Both start off.
    pub fn set_driving(&self, drives: bool, crashes: bool) -> Res<()> {
        { let mut g = self.follow.lock(); (g.drive, g.crash_on) = (drives, crashes); }
        self.write(|t, fx| { fx.changed(What::Settings); Ok(misc::set(t, "driving", &(drives, crashes))?) })?;
        self.replan();
        Ok(())
    }
    pub fn driving_on(&self) -> Vec<bool> { let g = self.follow.lock(); vec![g.drive, g.crash_on] }
}

#[uniffi::export(async_runtime = "tokio")]
impl Node {
    /// Asks a phone for its past in this time. What comes is stored and shows up in `history`.
    pub async fn fetch_history(&self, device: String, from_ms: i64, to_ms: i64) -> Res<()> {
        let d = id(&device)?;
        let ranges = self.store.read(|c| track::gaps(c, &d, "loc"))?.into_iter().take(50).map(|(from, to)| pb::SeqRange { from, to }).collect();
        match self.ask(&d, Body::HistoryWant(pb::HistoryWant { author: d.to_vec(), ranges, from_ms: from_ms.max(0) as u64, to_ms: to_ms.max(0) as u64 }), Some(Class::Silent), Duration::from_secs(25)).await? {
            Body::HistoryHave(h) => { if let (Some(a), Some(b)) = (h.ranges.first(), h.ranges.last()) && b.to >= a.from { self.write(|t, _| Ok(track::add_range(t, &d, "loc", a.from, b.to)?))?; } Ok(()) }
            Body::SessionEnd(e) => Err(Fail::Refused { why: e.reason }),
            _ => Err(input("answer")),
        }
    }
}

pub(crate) fn health_info(h: &pb::DeviceHealth, at: u64) -> HealthInfo {
    HealthInfo { report: HealthReport { battery: h.battery as i32, charging: h.charging, gps_on: h.gps_on, location: match h.loc_perm { 2 => LocationAccess::Always, 1 => LocationAccess::WhileUsing, _ => LocationAccess::Denied }, precise: h.loc_precise, notifications: h.notif_ok, battery_exempt: h.battery_exempt, power_saver: h.power_saver, monitor_armed: h.monitor_armed },
        empty_in_min: h.empty_in_min as i32, net: net_from(h.net), app_version: h.app_version.clone(), os_version: h.os_version.clone(), at_ms: at as i64 }
}
/// The smallest place that contains a position.
pub(crate) fn place_at(c: &Db, at: geo::LatLon) -> Result<Option<track::Place>, circle_store::StoreError> {
    Ok(track::places(c)?.into_iter().filter(|p| geo::dist((geo::deg(p.lat_e7), geo::deg(p.lon_e7)), at) <= p.radius_m as f64).min_by_key(|p| p.radius_m))
}

impl Node {
    // -------------------------------------------------------------- the engine
    pub(crate) fn load_follow(&self) -> Res<()> {
        let (engine, learner, driving) = self.store.read(|c| Ok((misc::get(c, "engine").unwrap_or_default(), misc::get(c, "learner").unwrap_or_default(), misc::get(c, "driving")?)))?;
        let mut g = self.follow.lock();
        if !g.loaded { (g.engine, g.learner, g.loaded) = (engine.unwrap_or_default(), learner.unwrap_or_default(), true); }
        (g.drive, g.crash_on) = driving.unwrap_or_default();
        drop(g);
        self.load_places()
    }
    pub(crate) fn load_places(&self) -> Res<()> {
        let places = self.store.read(track::places)?.into_iter().map(|p| engine::Place { id: p.id, at: (geo::deg(p.lat_e7), geo::deg(p.lon_e7)), rule: circle_engine::fence::Rule { radius_m: p.radius_m as f64, pad_m: p.exit_pad_m as f64, enter_ms: p.enter_dwell_s as u64 * 1000, exit_ms: p.exit_dwell_s as u64 * 1000 } }).collect();
        self.follow.lock().places = places;
        Ok(())
    }
    pub(crate) fn step(&self, f: impl FnOnce(&mut Engine, &Context, &mut dyn FnMut() -> Id) -> Vec<engine::Event>) -> Vec<engine::Event> {
        let (live, sos) = { let m = self.mem.lock(); (!m.watchers.is_empty(), m.own_sos.is_some()) };
        let now = self.now();
        let g = &mut *self.follow.lock();
        let c = Context { places: &g.places, on_wifi_of: &g.wifi, battery: g.battery, charging: g.charging, live, sos, drive: g.drive, limit: g.limit, in_hand: g.in_hand };
        f(&mut g.engine, &c, &mut || ids::uuid7(now))
    }
    /// Stores what the engine found out and tells those who may know.
    pub(crate) fn record(&self, events: Vec<engine::Event>) -> Res<()> {
        if events.is_empty() { return Ok(()) }
        let (me, now) = (self.me()?, self.now());
        let (snapshot, battery, inside) = { let g = self.follow.lock(); (serde_json::to_value(&g.engine).unwrap_or_default(), g.battery, g.places.iter().map(|p| (p.id, g.engine.is_inside(&p.id))).collect::<Vec<_>>()) };
        self.write(|t, fx| {
            misc::set(t, "engine", &snapshot)?;
            let keep = misc::keep_days(t, "location")?;
            let mut trip: Option<Id> = misc::get(t, "trip")?;
            let (mut publish, mut ended, mut drive, mut left) = (false, None, None, None);
            for e in events {
                match e {
                    engine::Event::Point { p, publish: now_ } => {
                        let q = Point { seq: 0, t: p.t, lat_e7: geo::e7(p.at.0), lon_e7: geo::e7(p.at.1), acc_dm: (p.acc_m * 10.0) as u32, speed_cms: (p.speed * 100.0) as u32, activity: p.activity as u32 };
                        track::add_own(t, &me.device, &q, battery, 0, trip.as_ref(), now)?;
                        publish |= now_;
                        fx.changed(What::Positions);
                    }
                    engine::Event::Arrived { place, by, at } => { publish = true; self.crossed(t, fx, &me, &place, true, by, at)?; }
                    engine::Event::Left { place, by, at } => { publish = true; self.crossed(t, fx, &me, &place, false, by, at)?; }
                    engine::Event::Journey(s) => { use circle_engine::journey::Step::*; fx.changed(What::Trips); match s {
                        Arrived { visit, at, t: when } => track::save_visit(t, &track::Visit { id: visit, device: me.device, place: place_at(t, at)?.map(|p| p.id), lat_e7: geo::e7(at.0), lon_e7: geo::e7(at.1), arrived: when, left: None }, keep)?,
                        Departed { visit, t: when } => { track::leave_visit(t, &visit, when)?; left = Some(visit); }
                        Started { trip: id, t: when } => {
                            let from = track::visits(t, &me.device, 0, when + 1)?.into_iter().find(|v| Some(v.id) == left).and_then(|v| place_at(t, (geo::deg(v.lat_e7), geo::deg(v.lon_e7))).ok().flatten()).map(|p| p.id);
                            track::save_trip(t, &track::Trip { id, device: me.device, start: when, start_place: from, ..Default::default() }, keep)?;
                            (trip, _) = (Some(id), misc::set(t, "trip", &id)?);
                        }
                        Ended { trip: id, start, end, mode, distance_m, moving_ms } => {
                            let path: Vec<geo::LatLon> = track::points(t, &me.device, start, end)?.iter().map(|p| (geo::deg(p.lat_e7), geo::deg(p.lon_e7))).collect();
                            let polyline = geo::encode_path(&geo::simplify(&path, 10.0).into_iter().map(|i| path[i]).collect::<Vec<_>>());
                            let old = track::trips(t, &me.device, start.saturating_sub(DAY), end + 1)?.into_iter().find(|x| x.id == id).unwrap_or_default();
                            let end_place = path.last().and_then(|p| place_at(t, *p).ok().flatten()).map(|p| p.id);
                            ended = Some(track::Trip { id, device: me.device, mode: mode as u32, start, end: Some(end), distance_m, moving_ms, polyline, drive: None, start_place: old.start_place, end_place });
                            (trip, _) = (None, misc::unset(t, "trip")?);
                        }
                    } }
                    engine::Event::Drive(d) => if let Some(trip) = trip { safety::add_drive_event(t, &safety::DriveEvent { id: ids::uuid7(now), trip, kind: d.kind.name().into(), at: d.at, lat_e7: Some(geo::e7(d.pos.0)), lon_e7: Some(geo::e7(d.pos.1)), value: d.value, length_ms: d.length_ms })?; },
                    engine::Event::DriveSummary { top_mps, hard_brakes, rapid_accels, phone_use_ms } => drive = Some(track::Drive { top_speed_cms: (top_mps * 100.0) as u32, hard_brakes, rapid_accels, phone_use_ms }),
                }
            }
            if let Some(mut x) = ended { x.drive = drive; track::save_trip(t, &x, keep)?; self.send_trip(t, fx, &x, None)?; self.send_history(t, fx)?; }
            for (p, i) in inside { if self.follow.lock().inside.insert(p, i) != Some(i) && track::fence(t, &p, &me.device)?.is_none_or(|f| f.inside != i) { track::save_fence(t, &p, &me.device, &track::Fence { inside: i, since: None, good: 0 }, now)?; } }
            if publish { fx.then(|n| n.publish_slots(false)); }
            Ok(())
        })
    }
    /// Asks the phone for another pace if the situation changed, and sets the next heartbeat.
    pub(crate) fn replan(&self) {
        if !self.has_identity() { return }
        let (now, live, sos) = { let m = self.mem.lock(); (self.now(), !m.watchers.is_empty(), m.own_sos.is_some()) };
        let new = {
            let mut g = self.follow.lock();
            let c = Context { battery: g.battery, charging: g.charging, live, sos, ..Default::default() };
            let p = g.engine.plan(now, &c);
            let mut fences: Vec<(f64, OsFence)> = vec![];
            if let Some(l) = g.last {
                for x in &g.places { fences.push((geo::dist(x.at, l.at), OsFence { key: hex(&x.id), lat: x.at.0, lon: x.at.1, radius_m: x.rule.radius_m + 100.0 })); }
                fences.sort_by(|a, b| a.0.total_cmp(&b.0));
                fences.truncate(18);
                // Moves only when the phone has left it, or the system would restart it with every reading.
                let here = g.sent.fences.iter().find(|f| f.key == "here").filter(|f| geo::dist((f.lat, f.lon), l.at) < f.radius_m * 0.8).cloned();
                fences.push((0.0, here.unwrap_or(OsFence { key: "here".into(), lat: l.at.0, lon: l.at.1, radius_m: 200.0 })));
            } else { fences = g.places.iter().take(18).map(|x| (0.0, OsFence { key: hex(&x.id), lat: x.at.0, lon: x.at.1, radius_m: x.rule.radius_m + 100.0 })).collect(); }
            let new = Tracking { sample_ms: p.sample_ms as i64, precise: p.precise, live, sos, motion: g.crash_on && (g.crash.armed(now) || g.engine.activity(now) == Activity::Car), fences: fences.into_iter().map(|f| f.1).collect() };
            self.mem.lock().timers.insert(Timer::Heartbeat, now + p.publish_ms.max(MINUTE));
            if g.sent == new { None } else { g.sent = new.clone(); Some(new) }
        };
        if let Some(tracking) = new { self.host.event(Event::Track { tracking }); }
    }
    pub(crate) fn heartbeat(&self) -> Res<()> {
        let now = self.now();
        let ev = self.step(|e, c, id| e.tick(now, c, id));
        let quiet = !ev.iter().any(|e| matches!(e, engine::Event::Point { publish: true, .. }));
        self.record(ev)?;
        if quiet { self.publish_slots(false); }                                          // the health still counts
        self.replan();
        Ok(())
    }

    // -------------------------------------------------------------- the last position, for everyone who may know it
    /// Writes one encrypted note per circle and day; it replaces the one before.
    pub(crate) fn publish_slots(&self, _new_key: bool) {
        let n = self.arc();
        let soon = { let mut m = n.mem.lock(); let s = m.slot_soon; m.slot_soon = true; s };
        if soon { return }                                                              // several reasons at once, one note
        self.go(async move {
            tokio::time::sleep(Duration::from_millis(400)).await;
            n.mem.lock().slot_soon = false;
            let jobs = match n.write_sync(|t, fx| n.slots(t, fx)) { Ok(j) => j, Err(e) => return log::info!("position not published: {e}") };
            if n.mem.lock().net == Net::Offline { return }
            for (urls, e) in jobs { n.pool.publish(&urls, &e).await; }
        });
    }
    fn slots(&self, t: &Db, fx: &mut Fx) -> Res<Vec<(Vec<String>, circle_crypto::nostr::prelude::Event)>> {
        let (me, now) = (self.me()?, self.now());
        let (last, health) = (track::latest(t, &me.device)?, safety::health(t, &me.device)?);
        if last.is_none() && health.is_none() { return Ok(vec![]) }
        let (holders, keep) = (grants::holders(t, "loc.live", now)?, misc::keep_days(t, "location")? as u32);
        let mut out = vec![];
        for k in circle::circles(t)? {
            let Some(secret) = circle::recent_secrets(t, &k.id, now)?.first().copied() else { continue };
            let mut to = vec![];
            for p in circle::peers_of_circle(t, &k.id)? { if holders.contains(&p.device_id) && !circle::is_blocked(t, &p.user_id)? { to.push(p.device_id); } }
            if to.is_empty() { continue }
            let (mode, ..) = circle::sharing(t, &k.id, &me.user, now)?;
            let shown = last.and_then(|p| shown_as(&p, &mode));
            let mut b = location::pack(&me.device, shown.as_slice(), health.as_ref().map_or(0, |h| h.0.battery), 0, keep, mode == "city");
            b.health = health.as_ref().map(|(h, _)| pb::DeviceHealth { wifi_place: if mode == "precise" { h.wifi_place.clone() } else { vec![] }, net: net_code(self.mem.lock().net), ..h.clone() });
            self.share_group_key(t, fx, &me, &k, &to)?;
            let f = ratchets::seal_group(t, &k.id, &me.device, &pb::Envelope::new(Some(k.id), now, 0, Body::Location(b)))?;
            let (keys, day) = (derive::EpochKeys::new(&secret, &k.id), derive::day(now));
            let at = { let mut m = self.mem.lock(); let last = m.slot_at.entry(k.id).or_default(); *last = (now / 1000).max(*last + 1); *last };
            if let Some(e) = relaybox::slot(&keys.slot(&me.device, day), &keys.slot_name(&me.device, day), &f, at) { out.push((circle::circle_relays(t, &k.id)?, e)); }
        }
        Ok(out)
    }
    /// Everyone in `to` has the current broadcast key, and nobody else has it.
    fn share_group_key(&self, t: &Db, fx: &mut Fx, me: &Me, k: &circle::Circle, to: &[Id]) -> Res<()> {
        let (now, name) = (self.now(), format!("group:{}", hex(&k.id)));
        let mut g = ratchets::group_key(t, &k.id, &me.device, k.epoch, now)?;
        let (session, mut sent): (String, Vec<Id>) = misc::get(t, &name)?.unwrap_or_default();
        if session != hex(&g.session) { sent = vec![]; }
        if sent.iter().any(|d| !to.contains(d)) { ratchets::retire_group(t, &k.id, now)?; g = ratchets::group_key(t, &k.id, &me.device, k.epoch, now)?; sent = vec![]; }
        for d in to.iter().filter(|d| !sent.contains(d)).copied().collect::<Vec<_>>() {
            self.post(t, fx, &d, Some(k.id), Body::GroupKey(pb::GroupKey { session_id: g.session.clone(), session_key: g.key.clone(), epoch: k.epoch as u32 }), Post::new(queue::CONTROL).merge("group"))?;
            sent.push(d);
        }
        Ok(misc::set(t, &name, &(hex(&g.session), sent))?)
    }

    // -------------------------------------------------------------- live
    fn ask_live(&self, d: &Id, on: bool) {
        let circle = self.store.read(|c| Ok(circle::shared_circles(c, d)?.first().copied())).ok().flatten();
        self.live_soon(*d, circle, Body::Live(pb::LiveControl { on, interval_s: 2, for_s: 60 }), on.then_some(Class::Location));
    }
    pub(crate) fn keep_watching(&self) {
        let v: Vec<Id> = { let m = self.mem.lock(); if m.mode == Mode::Asleep { vec![] } else { m.watching.iter().copied().collect() } };
        if !v.is_empty() { self.set_timer(Timer::Watching, self.now() + 45_000); }
        for d in v { self.ask_live(&d, true); }
    }
    pub(crate) fn on_live(&self, t: &Db, fx: &mut Fx, m: &Msg, l: &pb::LiveControl) -> Res<()> {
        let me = self.me()?;
        if l.on {
            grants::allowed(t, m.dev(), "loc.live", m.now)?.ok_or(denied("loc.live"))?;
            if circle::mode_towards(t, &me.user, m.user(), m.now)? != "precise" { return Err(denied("not shared now")) }
        }
        let (dev, on, name) = (*m.dev(), l.on, circle::name_of(t, m.user())?.unwrap_or_default().0);
        fx.then(move |n| {
            let until = n.now() + 60_000;
            let new = { let mut m = n.mem.lock(); if on { m.watchers.insert(dev, Watcher { name, until, sent: 0 }).is_none() } else { m.watchers.remove(&dev).is_some() } };
            if on { n.sooner(Timer::LiveEnd, until + 100); }
            if new { n.tell_watched(); }
            n.send_live();
        });
        Ok(())
    }
    pub(crate) fn tell_watched(&self) {
        let mut by: Vec<String> = self.mem.lock().watchers.values().map(|w| w.name.clone()).collect();
        by.sort();
        by.dedup();
        self.host.event(Event::Watched { by });
        self.replan();
    }
    pub(crate) fn live_over(&self) {
        let now = self.now();
        let (gone, next) = { let mut m = self.mem.lock(); let n = m.watchers.len(); m.watchers.retain(|_, w| w.until > now); (m.watchers.len() != n, m.watchers.values().map(|w| w.until).min()) };
        if let Some(t) = next { self.sooner(Timer::LiveEnd, t + 100); }
        if gone { self.tell_watched(); }
    }
    /// Every reading over a direct link, or every ten seconds through a relay.
    pub(crate) fn send_live(&self) {
        let Some(p) = self.follow.lock().last else { return };
        let (Ok(me), now) = (self.me(), self.now()) else { return };
        let to: Vec<Id> = { let mut m = self.mem.lock(); let direct: Vec<Id> = m.conns.iter().filter(|c| c.1.iter().any(|c| c.is_open())).map(|c| *c.0).collect();
            m.watchers.iter_mut().filter(|(d, w)| w.until > now && w.sent + if direct.contains(d) { 1_500 } else { 9_500 } <= now).map(|(d, w)| { w.sent = now; *d }).collect() };
        let q = Point { seq: 0, t: p.t, lat_e7: geo::e7(p.at.0), lon_e7: geo::e7(p.at.1), acc_dm: (p.acc_m * 10.0) as u32, speed_cms: (p.speed * 100.0) as u32, activity: p.activity as u32 };
        let battery = self.follow.lock().battery.unwrap_or(0);
        for d in to { self.live_soon(d, None, Body::Location(location::pack(&me.device, &[q], battery, 0, 7, false)), None); }
    }

    // -------------------------------------------------------------- the past
    fn send_trip(&self, t: &Db, fx: &mut Fx, x: &track::Trip, only: Option<&Id>) -> Res<()> {
        let (me, now) = (self.me()?, self.now());
        let drives = grants::holders(t, "drive.read", now)?;
        for d in grants::holders(t, "loc.history", now)?.iter().filter(|d| only.is_none_or(|o| o == *d)) {
            let Some(p) = circle::peer(t, d)? else { continue };
            if circle::mode_towards(t, &me.user, &p.user_id, now)? != "precise" || x.end.is_none() { continue }
            let drive = x.drive.filter(|_| drives.contains(d)).map(|d| pb::DriveStats { top_speed_cms: d.top_speed_cms, hard_brakes: d.hard_brakes, rapid_accels: d.rapid_accels, phone_use_s: (d.phone_use_ms / 1000) as u32 });
            let b = pb::TripSummary { trip_id: x.id.to_vec(), start_ms: x.start, end_ms: x.end.unwrap_or(0), mode: x.mode, distance_m: x.distance_m, moving_s: (x.moving_ms / 1000) as u32, polyline: if x.polyline.len() < 4_500 { x.polyline.clone() } else { vec![] }, drive };
            self.post(t, fx, d, self.shared(t, d)?, Body::Trip(b), Post::bulk())?;
        }
        Ok(())
    }
    /// New points for everyone who may read the history, in batches of up to 128.
    pub(crate) fn send_history(&self, t: &Db, fx: &mut Fx) -> Res<()> {
        let (me, now) = (self.me()?, self.now());
        let last = misc::get::<u64>(t, "loc_seq")?.unwrap_or(0);
        for d in grants::holders(t, "loc.history", now)? {
            let Some(p) = circle::peer(t, &d)? else { continue };
            let key = format!("hist:{}", hex(&d));
            let from = misc::get::<u64>(t, &key)?.unwrap_or(last);
            misc::set(t, &key, &last)?;
            if from >= last || queue::waiting_for(t, &d)? > 60 { continue }                   // it asks for the hole when it is back
            self.send_points(t, fx, &me, &p, from + 1, last)?;
        }
        fx.then(|n| n.sooner(Timer::History, n.now() + HISTORY_MS));
        Ok(())
    }
    /// Returns how far it came; the rest is asked for again.
    fn send_points(&self, t: &Db, fx: &mut Fx, me: &Me, p: &circle::Peer, from: u64, to: u64) -> Res<u64> {
        let (keep, circle) = (misc::keep_days(t, "location")? as u32, self.shared(t, &p.device_id)?);
        let most = 128 * 40;
        let pts = track::points_for(t, &me.device, &p.user_id, from, to, most)?;
        for run in pts.chunk_by(|a, b| a.seq + 1 == b.seq) { for some in run.chunks(location::MAX_BATCH) {
            self.post(t, fx, &p.device_id, circle, Body::Location(location::pack(&me.device, some, 0, 0, keep, false)), Post::bulk())?;
        } }
        Ok(if pts.len() < most as usize { to } else { pts.last().map_or(to, |p| p.seq) })
    }
    pub(crate) fn on_history_want(&self, t: &Db, fx: &mut Fx, m: &Msg, w: &pb::HistoryWant) -> Res<()> {
        let me = self.me()?;
        let ok = grants::allowed(t, m.dev(), "loc.history", m.now)?.is_some() && w.author == me.device && circle::mode_towards(t, &me.user, m.user(), m.now)? == "precise";
        if !ok { self.answer(m, Body::SessionEnd(pb::SessionEnd { reason: "loc.history".into(), ..Default::default() })); return Err(denied("loc.history")) }
        let mut have = vec![];
        if let Some((a, b)) = track::seq_at(t, &me.device, w.from_ms, w.to_ms)? { let to = self.send_points(t, fx, &me, m.from, a, b)?; have.push(pb::SeqRange { from: a, to }); }
        for r in w.ranges.iter().take(50) { if r.from <= r.to { self.send_points(t, fx, &me, m.from, r.from, r.to)?; } }
        for x in track::trips(t, &me.device, w.from_ms, w.to_ms)? { self.send_trip(t, fx, &x, Some(m.dev()))?; }
        self.answer(m, Body::HistoryHave(pb::HistoryHave { author: me.device.to_vec(), ranges: have }));
        Ok(())
    }

    // -------------------------------------------------------------- what others send about themselves
    pub(crate) fn on_location(&self, t: &Db, fx: &mut Fx, m: &Msg, b: &pb::LocationBatch) -> Res<()> {
        let (dev, pts) = location::unpack(b).ok_or(input("positions"))?;
        if dev != *m.dev() { return Err(denied("positions of someone else")) }
        track::add_batch(t, &dev, &pts, b.battery, b.source, b.keep_days, m.now)?;
        if let Some(h) = &b.health { self.on_health(t, fx, m, h)?; }
        fx.changed(if b.first_seq > 0 { What::Trips } else { What::Positions });
        Ok(())
    }
    pub(crate) fn on_trip(&self, t: &Db, fx: &mut Fx, m: &Msg, x: &pb::TripSummary) -> Res<()> {
        let place = |c: Option<geo::LatLon>| c.and_then(|c| place_at(t, c).ok().flatten()).map(|p| p.id);
        let path = geo::decode_path(&x.polyline).unwrap_or_default();
        let trip = track::Trip { id: ids::id(&x.trip_id).ok_or(input("trip"))?, device: *m.dev(), mode: x.mode.min(5), start: x.start_ms, end: Some(x.end_ms.max(x.start_ms)), distance_m: x.distance_m, moving_ms: x.moving_s as u64 * 1000, polyline: x.polyline.clone(),
            drive: x.drive.map(|d| track::Drive { top_speed_cms: d.top_speed_cms, hard_brakes: d.hard_brakes, rapid_accels: d.rapid_accels, phone_use_ms: d.phone_use_s as u64 * 1000 }), start_place: place(path.first().copied()), end_place: place(path.last().copied()) };
        track::save_trip(t, &trip, misc::keep_days(t, "location")?)?;
        fx.changed(What::Trips);
        Ok(())
    }
    pub(crate) fn on_health(&self, t: &Db, fx: &mut Fx, m: &Msg, h: &pb::DeviceHealth) -> Res<()> {
        safety::save_health(t, m.dev(), h, m.env.sent_ms)?;
        fx.changed(What::Positions);
        // Told once per case, and only when it has lasted ten minutes.
        let key = format!("blind:{}", hex(m.dev()));
        let kind = if h.loc_perm != 2 { Some(NoticeKind::LocationOff) } else if !h.gps_on { Some(NoticeKind::GpsOff) } else if !h.loc_precise { Some(NoticeKind::PreciseOff) } else { None };
        let since: Option<(u64, bool)> = misc::get(t, &key)?;
        let n = Notice { what: m.from.label.clone(), ..self.about(t, m, kind.unwrap_or(NoticeKind::GpsOff), Level::Normal, key.clone())? };
        match (kind, since) {
            (None, Some((_, told))) => { misc::unset(t, &key)?; if told { fx.notify(Notice { gone: true, ..n }); } }
            (Some(_), None) => misc::set(t, &key, &(m.env.sent_ms, false))?,
            (Some(_), Some((at, false))) if m.env.sent_ms >= at + 9 * MINUTE => { misc::set(t, &key, &(at, true))?; fx.notify(n); }
            _ => {}
        }
        Ok(())
    }
    pub(crate) fn tell_health(&self, t: &Db, fx: &mut Fx, h: &pb::DeviceHealth, loud: bool) -> Res<()> {
        let now = self.now();
        for d in grants::holders(t, "health.read", now)? {
            if circle::shared_circles(t, &d)?.is_empty() { continue }
            self.post(t, fx, &d, self.shared(t, &d)?, Body::Health(h.clone()), if loud { Post::alert() } else { Post::control() })?;
        }
        Ok(())
    }
    pub(crate) fn still_blind(&self) -> Res<()> {
        let me = self.me()?;
        self.write(|t, fx| {
            if let Some((h, _)) = safety::health(t, &me.device)? && (!h.gps_on || h.loc_perm != 2 || !h.loc_precise) { self.tell_health(t, fx, &h, true)?; }
            Ok(())
        })
    }

    // -------------------------------------------------------------- how much is shared
    /// After every change of the own mode, and when a temporary one ends.
    pub(crate) fn sharing_changed(&self, t: &Db, fx: &mut Fx) -> Res<()> {
        let (me, now) = (self.me()?, self.now());
        let mut users: Vec<Id> = circle::peers(t)?.into_iter().map(|p| p.user_id).collect();
        users.sort();
        users.dedup();
        for u in users { track::set_quiet(t, &u, circle::mode_towards(t, &me.user, &u, now)? != "precise", now)?; }
        self.announce_sharing(t, fx, None, false)?;
        if let Some(end) = circle::sharing_ends(t, &me.user, now)? { fx.then(move |n| n.set_timer(Timer::SharingEnd, end + 1)); }
        fx.changed(What::People);
        fx.changed(What::Positions);
        fx.then(|n| {
            // Nobody keeps watching through a pause.
            let gone: Vec<Id> = { let w: Vec<Id> = n.mem.lock().watchers.keys().copied().collect(); w.into_iter().filter(|d| n.store.read(|c| Ok(match circle::peer(c, d)? { Some(p) => circle::mode_towards(c, &n.me().map_or([0; 16], |m| m.user), &p.user_id, n.now())? != "precise", None => true })).unwrap_or(true)).collect() };
            if !gone.is_empty() { let mut m = n.mem.lock(); for d in gone { m.watchers.remove(&d); } drop(m); n.tell_watched(); }
            n.publish_slots(false);
        });
        Ok(())
    }
    pub(crate) fn announce_sharing(&self, t: &Db, fx: &mut Fx, only: Option<&Id>, paused: bool) -> Res<()> {
        let (me, now) = (self.me()?, self.now());
        for k in circle::circles(t)? {
            let (mode, until, bot) = circle::sharing(t, &k.id, &me.user, now)?;
            let s = pb::SharingState { mode: if paused { 2 } else { match mode.as_str() { "city" => 1, "paused" => 2, _ => 0 } }, until_ms: if paused { 0 } else { until.unwrap_or(0) }, bot: bot && !paused };
            for p in circle::peers_of_circle(t, &k.id)?.iter().filter(|p| only.is_none_or(|o| *o == p.user_id)) {
                if circle::is_blocked(t, &p.user_id)? { continue }
                self.post(t, fx, &p.device_id, Some(k.id), Body::Sharing(s), Post::control().merge(format!("sharing:{}", hex(&k.id[..4]))))?;
            }
        }
        Ok(())
    }
    pub(crate) fn on_sharing(&self, t: &Db, fx: &mut Fx, m: &Msg, s: &pb::SharingState) -> Res<()> {
        let (k, mode) = (m.circle()?, match s.mode { 1 => "city", 2 => "paused", _ => "precise" });
        let old = circle::sharing(t, &k, m.user(), m.now)?.0;
        circle::set_sharing(t, &k, m.user(), mode, (s.until_ms > 0).then_some(s.until_ms), s.bot)?;
        if old != mode { fx.notify(Notice { what: mode.into(), number: s.until_ms as i64, ..self.about(t, m, NoticeKind::SharingChanged, Level::Quiet, format!("sharing:{}", hex(m.user())))? }); }
        fx.changed(What::People);
        fx.changed(What::Positions);
        Ok(())
    }
    /// A notice about the sender of a message.
    pub(crate) fn about(&self, t: &Db, m: &Msg, kind: NoticeKind, level: Level, key: String) -> Res<Notice> {
        let (who, verified) = circle::name_of(t, m.user())?.unwrap_or_else(|| (m.from.label.clone(), false));
        Ok(Notice { who, verified, user: hex(m.user()), device: hex(m.dev()), circle: m.circle.map(|c| hex(&c)).unwrap_or_default(), ..Notice::new(kind, level, key, m.env.sent_ms) })
    }
}
fn shown_as(p: &Point, mode: &str) -> Option<Point> {
    match mode {
        "precise" => Some(Point { seq: 0, ..*p }),
        "city" => { let c = geo::coarse((geo::deg(p.lat_e7), geo::deg(p.lon_e7))); Some(Point { seq: 0, t: p.t, lat_e7: geo::e7(c.0), lon_e7: geo::e7(c.1), acc_dm: 50_000, speed_cms: 0, activity: 0 }) }
        _ => None,
    }
}

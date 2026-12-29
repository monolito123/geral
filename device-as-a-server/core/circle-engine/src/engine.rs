//! Puts the parts together: readings go in, things worth storing, sending or announcing come out.
use crate::{drive::{Drive, DriveEvent}, fence::{Fence, Rule, VAGUE_M}, filter::Filter, geo::{self, LatLon}, journey::{Journey, Step}, motion::{self, Motion}, Activity, Id, Plan};
use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, Default)]
pub struct Fix { pub t: u64, pub lat: f64, pub lon: f64, pub acc_m: f64, pub speed: Option<f64>, pub activity: Option<Activity>, pub mock: bool }
#[derive(Clone, Copy, Debug)]
pub struct Place { pub id: Id, pub at: LatLon, pub rule: Rule }

/// What is true at this moment besides the reading itself.
#[derive(Clone, Copy, Debug, Default)]
pub struct Context<'a> {
    pub places: &'a [Place], pub on_wifi_of: &'a [Id], pub battery: Option<u32>, pub charging: bool, pub live: bool, pub sos: bool,
    /// The member switched driving numbers on; `limit` is their own reminder speed.
    pub drive: bool, pub limit: Option<f64>, pub in_hand: bool,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Shown { pub t: u64, pub at: LatLon, pub acc_m: f64, pub speed: f64, pub activity: Activity }
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum By { Gps, Wifi, Lan }
#[derive(Clone, Debug, PartialEq)]
pub enum Event {
    /// Goes into the history. `publish`: also tell the circle now.
    Point { p: Shown, publish: bool },
    Arrived { place: Id, by: By, at: u64 },
    Left { place: Id, by: By, at: u64 },
    Journey(Step),
    Drive(DriveEvent),
    /// Numbers of the trip that just ended.
    DriveSummary { top_mps: f64, hard_brakes: u32, rapid_accels: u32, phone_use_ms: u64 },
}

const OLD_MS: u64 = 10_000;
const NO_GOOD_FIX_MS: u64 = 5 * 60_000;

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct Engine {
    filter: Filter, motion: Motion, journey: Journey, drive: Drive,
    fences: Vec<(Id, Fence)>,
    last_good: Option<u64>,
    recorded: Option<(u64, LatLon)>, published: Option<(u64, LatLon)>, heading: Option<f64>,
    /// The last published position was only a rough one.
    rough: bool,
}

impl Engine {
    /// The app keeps this between runs, because the system may stop it at any time.
    pub fn plan(&self, now: u64, c: &Context) -> Plan { motion::plan(self.motion.state(now), c.battery.is_some_and(|b| b < 20) && !c.charging, c.live, c.sos) }
    pub fn activity(&self, now: u64) -> Activity { self.motion.state(now) }
    /// A motion sensor woke the phone.
    pub fn hint(&mut self, now: u64, a: Activity) { self.motion.hint(now, a); }
    pub fn is_inside(&self, place: &Id) -> bool { self.fences.iter().any(|f| f.0 == *place && f.1.inside) }
    pub fn trip(&self) -> Option<Id> { self.journey.trip().map(|t| t.id) }

    /// The phone's clock was wrong and has been set back: what was remembered with the wrong times is useless.
    fn check_clock(&mut self, now: u64) {
        let ahead = |t: Option<u64>| t.is_some_and(|t| t > now + 60_000);
        if ahead(self.last_good) || ahead(self.published.map(|p| p.0)) || ahead(self.recorded.map(|p| p.0)) {
            *self = Self { fences: self.fences.iter().map(|(id, f)| (*id, Fence { inside: f.inside, ..Default::default() })).collect(), ..Default::default() };
        }
    }

    pub fn fix(&mut self, now: u64, f: &Fix, c: &Context, new_id: &mut dyn FnMut() -> Id) -> Vec<Event> {
        self.check_clock(now);
        let mut out = vec![];
        if f.mock || !f.lat.is_finite() || !f.lon.is_finite() || f.lat.abs() > 90.0 || f.lon.abs() > 180.0 || f.acc_m <= 0.0 { return out }
        let plan = self.plan(now, c);
        if now.saturating_sub(f.t) > OLD_MS || f.acc_m > VAGUE_M {
            // Better a wide circle than nothing, but only when nothing better came for five minutes.
            let stale = self.last_good.is_none_or(|g| now.saturating_sub(g) > NO_GOOD_FIX_MS) && f.acc_m < 20_000.0;
            if stale && self.published.is_none_or(|p| f.t > p.0 && now.saturating_sub(p.0) >= plan.publish_ms.min(NO_GOOD_FIX_MS)) {
                (self.published, self.rough) = (Some((f.t, (f.lat, f.lon))), true);
                out.push(Event::Point { p: Shown { t: f.t, at: (f.lat, f.lon), acc_m: f.acc_m, speed: 0.0, activity: Activity::Unknown }, publish: true });
            }
            return out;
        }
        self.last_good = Some(now);
        let seen = self.motion.read(f.t, f.activity, f.speed, f.acc_m);
        let moving = self.motion.moving();
        let activity = if moving { seen } else { Activity::Still };
        let (at, shown) = self.filter.fix(f.t, (f.lat, f.lon), f.acc_m, activity);
        if std::mem::take(&mut self.filter.moved) { self.motion.relocated(f.t); }

        for p in c.places {
            let (d, wifi) = (geo::dist(p.at, at), c.on_wifi_of.contains(&p.id));
            match self.fences.iter_mut().find(|x| x.0 == p.id) {
                None => self.fences.push((p.id, Fence::first(d, &p.rule, wifi))),
                Some((_, s)) => match s.step(&p.rule, f.t, d, f.acc_m, wifi, self.motion.since_proof(f.t)) {
                    Some(true) => out.push(Event::Arrived { place: p.id, by: if wifi { By::Wifi } else { By::Gps }, at: f.t }),
                    Some(false) => out.push(Event::Left { place: p.id, by: By::Gps, at: f.t }),
                    None => {}
                },
            }
        }
        self.fences.retain(|x| c.places.iter().any(|p| p.id == x.0));

        // A fix that contradicts a resting phone by far says nothing about the stop until others agree with it.
        let odd = !moving && geo::dist(at, (f.lat, f.lon)) > 500.0;
        let steps = if odd { vec![] } else { self.journey.step(f.t, at, activity, moving, new_id) };
        self.finish_trip(steps, c, &mut out);
        if c.drive && moving && activity == Activity::Car && self.journey.trip().is_some() && let Some(v) = f.speed { out.extend(self.drive.read(f.t, v, at, c.limit, c.in_hand).into_iter().map(Event::Drive)); }

        let p = Shown { t: f.t, at: shown, acc_m: f.acc_m, speed: f.speed.unwrap_or(0.0), activity };
        let plan = self.plan(now, c);
        let far = |m: f64| self.published.is_none_or(|x| geo::dist(x.1, shown) >= m);
        let publish = std::mem::take(&mut self.rough) || self.published.is_none_or(|x| f.t.saturating_sub(x.0) >= plan.publish_ms) || (plan.publish_m > 0 && far(plan.publish_m as f64)) || (!moving && far(f.acc_m.max(30.0)));
        if publish || (moving && self.worth_keeping(f.t, shown)) {
            if let Some((_, q)) = self.recorded { let v = geo::to_xy(q, shown); if v[0].hypot(v[1]) > 5.0 { self.heading = Some(v[0].atan2(v[1])); } }
            self.recorded = Some((f.t, shown));
            if publish { self.published = Some((f.t, shown)); }
            out.push(Event::Point { p, publish });
        }
        out
    }

    /// One point every ten seconds of movement, more in curves: enough to draw the road, about 700 a day.
    fn worth_keeping(&self, t: u64, at: LatLon) -> bool {
        let Some((t0, p0)) = self.recorded else { return true };
        let v = geo::to_xy(p0, at);
        let d = v[0].hypot(v[1]);
        let turn = self.heading.map_or(0.0, |h| { let x = (v[0].atan2(v[1]) - h).abs(); x.min(std::f64::consts::TAU - x) });
        (d >= 20.0 && t.saturating_sub(t0) >= 10_000) || (d >= 15.0 && turn > 0.5)
    }

    fn finish_trip(&mut self, steps: Vec<Step>, c: &Context, out: &mut Vec<Event>) {
        for s in steps {
            let ended = matches!(s, Step::Ended { mode: Activity::Car, .. });
            let started = matches!(s, Step::Started { .. });
            out.push(Event::Journey(s));
            if ended && c.drive { let d = &self.drive; out.push(Event::DriveSummary { top_mps: d.top_mps, hard_brakes: d.hard_brakes, rapid_accels: d.rapid_accels, phone_use_ms: d.phone_use_ms }); }
            if ended || started { self.drive = Drive::default(); }
        }
    }

    /// Joined or left a network, or met a phone that lives at a place. No position is needed.
    pub fn joined(&mut self, now: u64, places: &[Id], by: By) -> Vec<Event> {
        let mut out = vec![];
        for id in places {
            let new = match self.fences.iter_mut().find(|f| f.0 == *id) { Some((_, f)) => f.joined(), None => { self.fences.push((*id, Fence { inside: true, ..Default::default() })); false } };
            if new { out.push(Event::Arrived { place: *id, by, at: now }); }
        }
        out
    }

    /// The timer: ends a trip after five minutes of rest, and sends the regular sign of life.
    pub fn tick(&mut self, now: u64, c: &Context, new_id: &mut dyn FnMut() -> Id) -> Vec<Event> {
        self.check_clock(now);
        let mut out = vec![];
        let steps = self.journey.rest(now, new_id);
        self.finish_trip(steps, c, &mut out);
        let due = self.published.is_none_or(|p| now.saturating_sub(p.0) >= self.plan(now, c).publish_ms);
        if due && self.motion.state(now) == Activity::Still && let (Some(at), Some(_)) = (self.filter.now(), self.last_good) {
            (self.recorded, self.published) = (Some((now, at)), Some((now, at)));
            out.push(Event::Point { p: Shown { t: now, at, acc_m: 30.0, speed: 0.0, activity: Activity::Still }, publish: true });
        }
        out
    }
}

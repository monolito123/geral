//! Trips and the stops between them.
use crate::{geo::{dist, LatLon}, Activity, Id};
use serde::{Deserialize, Serialize};

/// A trip begins this far from the last stop, and ends after this long without movement.
pub const LEAVE_M: f64 = 150.0;
pub const REST_MS: u64 = 5 * 60_000;

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Stop { pub id: Id, pub at: LatLon, pub since: u64, pub last_seen: u64 }
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Trip { pub id: Id, pub start: u64, pub from: LatLon, last: (u64, LatLon), last_move: u64, pub distance: f64, pub moving_ms: u64, modes: [u64; 6] }
#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct Journey { stop: Option<Stop>, trip: Option<Trip> }

#[derive(Clone, Debug, PartialEq)]
pub enum Step {
    Arrived { visit: Id, at: LatLon, t: u64 },
    Departed { visit: Id, t: u64 },
    Started { trip: Id, t: u64 },
    Ended { trip: Id, start: u64, end: u64, mode: Activity, distance_m: u32, moving_ms: u64 },
}

impl Journey {
    pub fn trip(&self) -> Option<&Trip> { self.trip.as_ref() }
    pub fn stop(&self) -> Option<&Stop> { self.stop.as_ref() }

    /// `at` is the filtered position. `new_id` makes identifiers.
    pub fn step(&mut self, t: u64, at: LatLon, activity: Activity, moving: bool, new_id: &mut dyn FnMut() -> Id) -> Vec<Step> {
        let mut out = vec![];
        if let Some(trip) = &mut self.trip {
            let (t0, p0) = trip.last;
            let d = dist(p0, at);
            if moving && d > 5.0 { trip.distance += d; trip.last = (t, at); } else { trip.last.0 = t; }
            if moving {
                let dt = t.saturating_sub(t0).min(60_000);
                trip.moving_ms += dt;
                trip.modes[activity as usize] += dt;
                trip.last_move = t;
            }
            out.extend(self.rest(t, new_id));
            return out;
        }
        let Some(stop) = &mut self.stop else {
            let s = Stop { id: new_id(), at, since: t, last_seen: t };
            out.push(Step::Arrived { visit: s.id, at, t });
            self.stop = Some(s);
            return out;
        };
        let d = dist(stop.at, at);
        if d <= LEAVE_M { stop.last_seen = t; return out }
        // Far from the stop: either on the way, or the phone was off and is now somewhere else.
        let left = stop.last_seen;
        if !moving && t.saturating_sub(left) < REST_MS { return out }
        out.push(Step::Departed { visit: stop.id, t: left });
        let trip = Trip { id: new_id(), start: left, from: stop.at, last: (t, at), last_move: t, distance: d, moving_ms: if moving { t - left } else { 0 }, modes: [0; 6] };
        self.stop = None;
        out.push(Step::Started { trip: trip.id, t: left });
        self.trip = Some(trip);
        if !moving { out.extend(self.finish(t, new_id)); }
        out
    }
    /// Also called by the timer, because a phone at rest produces no fixes.
    pub fn rest(&mut self, now: u64, new_id: &mut dyn FnMut() -> Id) -> Vec<Step> {
        match &self.trip { Some(t) if now.saturating_sub(t.last_move) >= REST_MS => { let end = t.last_move; self.finish(end, new_id) } _ => vec![] }
    }
    fn finish(&mut self, end: u64, new_id: &mut dyn FnMut() -> Id) -> Vec<Step> {
        let Some(t) = self.trip.take() else { return vec![] };
        let best = (0..6).max_by_key(|i| t.modes[*i]).filter(|i| t.modes[*i] > 0).unwrap_or(0);
        let s = Stop { id: new_id(), at: t.last.1, since: end, last_seen: t.last.0.max(end) };
        let out = vec![Step::Ended { trip: t.id, start: t.start, end, mode: Activity::from_code(best as u32), distance_m: t.distance.round() as u32, moving_ms: t.moving_ms }, Step::Arrived { visit: s.id, at: s.at, t: end }];
        self.stop = Some(s);
        out
    }
}

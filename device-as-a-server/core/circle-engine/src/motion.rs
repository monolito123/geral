//! Still or moving, and how often to ask for a position.
use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub enum Activity { #[default] Unknown = 0, Still = 1, Walk = 2, Run = 3, Bike = 4, Car = 5 }
impl Activity {
    pub fn from_code(n: u32) -> Self { [Self::Unknown, Self::Still, Self::Walk, Self::Run, Self::Bike, Self::Car].get(n as usize).copied().unwrap_or_default() }
    /// Used when the system does not say, or while its answer lags behind the speed.
    pub fn from_speed(v: f64) -> Self {
        match v { v if v < 0.6 => Self::Still, v if v < 2.3 => Self::Walk, v if v < 4.0 => Self::Run, v if v < 7.5 => Self::Bike, _ => Self::Car }
    }
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct Motion { run: u32, moved_at: Option<u64>, recent: Vec<u64>, proof: Option<u64>, activity: Activity, hint: Option<(Activity, u64)> }

/// How long a motion sensor's word counts before fixes confirm it.
const HINT_MS: u64 = 3 * 60_000;
/// This many moving readings within five minutes prove movement. Sensors are wrong now and then, not four times.
const PROOF: usize = 4;
const PROOF_MS: u64 = 5 * 60_000;

impl Motion {
    /// `acc` guards against a vague fix that pretends speed.
    pub fn read(&mut self, t: u64, system: Option<Activity>, speed: Option<f64>, acc: f64) -> Activity {
        let by_speed = speed.filter(|_| acc < 50.0).map(Activity::from_speed);
        let a = match (system.filter(|a| *a != Activity::Unknown), by_speed) {
            (Some(Activity::Still), Some(s)) if speed.is_some_and(|v| v > 3.0) => s,
            (Some(a), _) => a,
            (None, Some(s)) => s,
            (None, None) => if self.moving() { self.activity } else { Activity::Still },
        };
        self.run = if a == Activity::Still { 0 } else { self.run.saturating_add(1) };
        if a != Activity::Still { if self.recent.len() == PROOF { self.recent.remove(0); } self.recent.push(t); }
        if self.recent.len() == PROOF && t.saturating_sub(self.recent[0]) < PROOF_MS { self.proof = Some(t); }
        if self.moving() { self.moved_at = Some(t); self.activity = a; }
        a
    }
    /// Two moving readings in a row. One alone is often a phone being picked up.
    pub fn moving(&self) -> bool { self.run >= 2 }
    /// Milliseconds since the phone was last proven to move.
    pub fn since_proof(&self, now: u64) -> u64 { self.proof.map_or(u64::MAX, |p| now.saturating_sub(p)) }
    /// The position itself proves that the phone was moved.
    pub fn relocated(&mut self, t: u64) { self.proof = Some(t); }
    pub fn hint(&mut self, now: u64, a: Activity) { self.hint = (a != Activity::Still).then_some((a, now)); }
    pub fn moved_within(&self, now: u64, ms: u64) -> bool { self.moved_at.is_some_and(|m| now.saturating_sub(m) < ms) }
    pub fn state(&self, now: u64) -> Activity {
        if self.moving() && self.moved_within(now, HINT_MS) { return self.activity }
        match self.hint { Some((a, at)) if now.saturating_sub(at) < HINT_MS => if a == Activity::Unknown { Activity::Walk } else { a }, _ => Activity::Still }
    }
}

/// What the phone should do until something changes. `sample_ms` 0 switches the receiver off.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct Plan { pub sample_ms: u64, pub publish_ms: u64, pub publish_m: u32, pub precise: bool }

/// The table of the specification. The battery column applies below 20 % while not charging.
pub fn plan(state: Activity, low_battery: bool, live: bool, sos: bool) -> Plan {
    let p = |s: u64, pub_s: u64, m: u32, precise| Plan { sample_ms: s * 1000, publish_ms: pub_s * 1000, publish_m: m, precise };
    if sos { return p(1, 10, 0, true) }
    if live { return if low_battery { p(10, 30, 0, true) } else { p(2, 30, 0, true) } }
    match (state, low_battery) {
        (Activity::Still, false) => p(0, 900, 0, false), (Activity::Still, true) => p(0, 1800, 0, false),
        (Activity::Walk | Activity::Run | Activity::Unknown, false) => p(15, 60, 100, true), (Activity::Walk | Activity::Run | Activity::Unknown, true) => p(30, 120, 0, true),
        (Activity::Bike, false) => p(5, 45, 150, true), (Activity::Bike, true) => p(15, 120, 0, true),
        (Activity::Car, false) => p(2, 30, 0, true), (Activity::Car, true) => p(5, 60, 0, true),
    }
}

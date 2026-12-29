//! Arrivals and departures. Several agreeing fixes and real movement are needed, so one bad fix never raises an alert.
use serde::{Deserialize, Serialize};

pub const VAGUE_M: f64 = 100.0;
const FIXES: u32 = 3;
/// Nobody arrives or leaves without moving. Arriving gets more time, because buildings may hide the satellites at first.
const LEFT_MS: u64 = 5 * 60_000;
const CAME_MS: u64 = 30 * 60_000;

#[derive(Clone, Copy, Debug)]
pub struct Rule { pub radius_m: f64, pub pad_m: f64, pub enter_ms: u64, pub exit_ms: u64 }
impl Default for Rule { fn default() -> Self { Self { radius_m: 100.0, pad_m: 50.0, enter_ms: 60_000, exit_ms: 120_000 } } }

#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct Fence { pub inside: bool, pub since: Option<u64>, pub good: u32 }

impl Fence {
    /// The first look at a place sets the state without an alert.
    pub fn first(d: f64, rule: &Rule, on_wifi: bool) -> Self { Self { inside: on_wifi || d < rule.radius_m, since: None, good: 0 } }

    /// `d`: filtered distance to the centre. `still_for`: time since the phone was proven to move.
    /// Returns the new state when it changed.
    pub fn step(&mut self, rule: &Rule, now: u64, d: f64, acc: f64, on_wifi: bool, still_for: u64) -> Option<bool> {
        if acc > VAGUE_M { return None }
        let (want, need, moved) = if self.inside { (d - acc > rule.radius_m + rule.pad_m && !on_wifi, rule.exit_ms, still_for < LEFT_MS) }
                                  else { (d + 0.5 * acc < rule.radius_m || on_wifi, if on_wifi { 0 } else { rule.enter_ms }, on_wifi || still_for < CAME_MS) };
        if !want { (self.since, self.good) = (None, 0); return None }
        self.good += 1;
        let since = self.since.filter(|s| *s <= now).unwrap_or(now);
        self.since = Some(since);
        if now - since < need || self.good < if need == 0 { 1 } else { FIXES } || !moved { return None }
        *self = Self { inside: !self.inside, since: None, good: 0 };
        Some(self.inside)
    }
    /// The phone joined a known router of the place, or met a phone that lives there.
    pub fn joined(&mut self) -> bool { let new = !self.inside; *self = Self { inside: true, since: None, good: 0 }; new }
}

//! Driving numbers for members who switched them on: top speed, hard braking, rapid acceleration, phone use.
use crate::geo::LatLon;
use serde::{Deserialize, Serialize};

const HARD: f64 = 3.0;                  // m/s²
const BRAKE_MS: u64 = 1_000;
const ACCEL_MS: u64 = 2_000;
const USE_MPS: f64 = 15.0 / 3.6;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum Kind { HardBrake, RapidAccel, Speeding, PhoneUse }
impl Kind { pub fn name(self) -> &'static str { match self { Self::HardBrake => "hard_brake", Self::RapidAccel => "rapid_accel", Self::Speeding => "speeding", Self::PhoneUse => "phone_use" } } }
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct DriveEvent { pub kind: Kind, pub at: u64, pub pos: LatLon, pub value: i64, pub length_ms: u64 }

#[derive(Clone, Copy, Debug, Serialize, Deserialize)]
struct Run { at: u64, pos: LatLon, peak: f64, ms: u64 }

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct Drive {
    last: Option<(u64, f64)>,
    pub top_mps: f64, pub hard_brakes: u32, pub rapid_accels: u32, pub phone_use_ms: u64,
    brake: Option<Run>, accel: Option<Run>, over: Option<Run>, using: Option<Run>,
}

impl Drive {
    /// `limit`: a speed the member chose for a reminder, in m/s. `in_hand`: screen on or phone being handled.
    pub fn read(&mut self, t: u64, v: f64, pos: LatLon, limit: Option<f64>, in_hand: bool) -> Vec<DriveEvent> {
        let mut out = vec![];
        let Some((t0, v0)) = self.last.replace((t, v)) else { return out };
        let dt = t.saturating_sub(t0);
        if !(300..=5_000).contains(&dt) { self.brake = None; self.accel = None; return out }
        self.top_mps = self.top_mps.max(v.min(v0));                                  // two readings in a row, so one spike does not count
        let a = (v - v0) / (dt as f64 / 1000.0);
        let mut track = |run: &mut Option<Run>, on: bool, value: f64, min_ms: u64, kind: Kind, scale: f64| -> bool {
            if on { let r = run.get_or_insert(Run { at: t0, pos, peak: 0.0, ms: 0 }); r.ms += dt; r.peak = r.peak.max(value); return false }
            let Some(r) = run.take() else { return false };
            if r.ms >= min_ms { out.push(DriveEvent { kind, at: r.at, pos: r.pos, value: (r.peak * scale).round() as i64, length_ms: r.ms }); return true }
            false
        };
        self.hard_brakes += track(&mut self.brake, a <= -HARD, -a, BRAKE_MS, Kind::HardBrake, 100.0) as u32;
        self.rapid_accels += track(&mut self.accel, a >= HARD, a, ACCEL_MS, Kind::RapidAccel, 100.0) as u32;
        track(&mut self.over, limit.is_some_and(|l| v > l), v, 10_000, Kind::Speeding, 100.0);
        let using = in_hand && v > USE_MPS && v0 > USE_MPS;
        if using { self.phone_use_ms += dt; }
        track(&mut self.using, using, 0.0, 5_000, Kind::PhoneUse, 1.0);
        out
    }
}

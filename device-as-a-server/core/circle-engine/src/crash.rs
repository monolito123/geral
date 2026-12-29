//! Crash detection on the phone itself, without any network. Starting values, to be tuned on recorded drives.
use serde::{Deserialize, Serialize};
use std::collections::VecDeque;

const G: f64 = 9.80665;
const ARM_MPS: f64 = 24.0 / 3.6;
const ARM_MS: u64 = 30_000;
const PEAK_G: f64 = 4.0;
const DELTA_V: f64 = 8.0 / 3.6;
const WINDOW_MS: u64 = 150;
const STOP_MPS: f64 = 8.0 / 3.6;
const STOP_MS: u64 = 10_000;
const FALL_G: f64 = 0.3;
const KEEP_MS: u64 = 2_000;
pub const ACT: u32 = 70;

/// One reading of the motion sensors. Acceleration in g with gravity in it, rotation in °/s, pressure in Pa.
#[derive(Clone, Copy, Debug, Default, Serialize, Deserialize)]
pub struct Imu { pub t: u64, pub a: [f64; 3], pub spin: f64, pub pa: Option<f64> }

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub struct Impact { pub t: u64, pub peak_g: f64, pub delta_v: f64, pub spin: f64, pub pulse_pa: f64, pub before_mps: f64, pub dropped: bool }
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Crash { pub impact: Impact, pub after_mps: Option<f64>, pub score: u32 }

#[derive(Default)]
pub struct Detector { speeds: VecDeque<(u64, f64)>, imu: VecDeque<Imu>, hit: Option<Impact>, still_since: Option<u64>, shake: f64 }

fn size(a: [f64; 3]) -> f64 { (a[0] * a[0] + a[1] * a[1] + a[2] * a[2]).sqrt() }

impl Detector {
    /// True while the sensors should run at full rate.
    pub fn armed(&self, now: u64) -> bool { self.hit.is_some() || self.speeds.iter().any(|s| s.1 >= ARM_MPS && now.saturating_sub(s.0) <= ARM_MS) }

    pub fn speed(&mut self, t: u64, v: f64) -> Option<Crash> {
        self.speeds.push_back((t, v));
        while self.speeds.front().is_some_and(|s| t.saturating_sub(s.0) > ARM_MS) { self.speeds.pop_front(); }
        let h = self.hit?;
        if t <= h.t { return None }
        if v < STOP_MPS && t - h.t <= STOP_MS + 2_000 { return self.close(Some(v)) }
        if t - h.t > STOP_MS + 2_000 { self.hit = None; }                             // the car drove on
        None
    }

    pub fn motion(&mut self, s: Imu) -> Option<Crash> {
        self.imu.push_back(s);
        while self.imu.front().is_some_and(|x| s.t.saturating_sub(x.t) > KEEP_MS) { self.imu.pop_front(); }
        if let Some(h) = self.hit {
            // Without satellite speed, lying still for five seconds counts as the stop.
            self.shake += 0.02 * ((size(s.a) - 1.0).abs() - self.shake);
            if self.shake > 0.12 { self.still_since = None; } else if s.t > h.t + 1_000 { self.still_since.get_or_insert(s.t); }
            let blind = self.speeds.back().is_none_or(|x| x.0 <= h.t);
            if blind && self.still_since.is_some_and(|x| s.t - x >= 5_000) { return self.close(None) }
            if s.t > h.t + 60_000 { self.hit = None; }
            if s.t > h.t + WINDOW_MS { return None }
        }
        if size(s.a) < PEAK_G || !self.armed(s.t) { return None }
        let before = self.imu.iter().filter(|x| x.t + 400 < s.t);
        let n = before.clone().count().max(1) as f64;
        let rest = before.fold([0.0; 3], |g, x| [g[0] + x.a[0] / n, g[1] + x.a[1] / n, g[2] + x.a[2] / n]);
        let win: Vec<&Imu> = self.imu.iter().filter(|x| s.t - x.t <= WINDOW_MS).collect();
        let mut dv = [0.0; 3];
        for w in win.windows(2) { let dt = (w[1].t - w[0].t) as f64 / 1000.0; for i in 0..3 { dv[i] += (w[1].a[i] - rest[i]) * G * dt; } }
        let fall = self.imu.iter().filter(|x| s.t - x.t <= 700 && s.t - x.t > 10 && size(x.a) < FALL_G).map(|x| x.t);
        let fell = fall.clone().max().zip(fall.min()).is_some_and(|(b, a)| b - a >= WINDOW_MS);
        let base = self.imu.iter().filter_map(|x| x.pa).next();
        let pulse = base.map_or(0.0, |b| self.imu.iter().filter_map(|x| x.pa).map(|p| (p - b).abs()).fold(0.0, f64::max));
        let now = Impact { t: s.t, peak_g: size(s.a), delta_v: size(dv), spin: self.imu.iter().map(|x| x.spin).fold(0.0, f64::max), pulse_pa: pulse, before_mps: self.speeds.iter().map(|x| x.1).fold(0.0, f64::max), dropped: fell };
        let h = self.hit.get_or_insert(now);
        *h = Impact { t: h.t, peak_g: h.peak_g.max(now.peak_g), delta_v: h.delta_v.max(now.delta_v), spin: h.spin.max(now.spin), pulse_pa: h.pulse_pa.max(now.pulse_pa), dropped: h.dropped || now.dropped, ..*h };
        None
    }

    fn close(&mut self, after: Option<f64>) -> Option<Crash> {
        let h = self.hit.take()?;
        self.still_since = None;
        // Lying still is weaker evidence than a satellite speed, so the impact itself must then be twice as strong.
        if h.delta_v < DELTA_V * if after.is_none() { 2.0 } else { 1.0 } || (h.dropped && after.is_none_or(|v| v > STOP_MPS)) { return None }
        // Arming, impact and stop are all required and give 70. The rest only raises the confidence.
        let more = |x: f64, from: f64, to: f64, points: f64| ((x - from) / (to - from)).clamp(0.0, 1.0) * points;
        let score = 70.0 + more(h.peak_g, PEAK_G, 12.0, 12.0) + more(h.delta_v, DELTA_V, 12.0, 10.0) + more(h.spin, 200.0, 600.0, 4.0) + more(h.pulse_pa, 30.0, 300.0, 4.0) - if h.dropped { 25.0 } else { 0.0 };
        let score = score.round() as u32;
        (score >= ACT).then_some(Crash { impact: h, after_mps: after, score })
    }
}

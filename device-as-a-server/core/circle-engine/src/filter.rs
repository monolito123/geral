//! The anti-jitter filter: constant-velocity Kalman, outlier gate, stationary lock. Same rules as sim/track.py,
//! which stays the reference; a test compares both step by step.
use crate::{geo::{self, LatLon}, Activity};
use serde::{Deserialize, Serialize};

/// 99.9 % of honest fixes fall inside (chi-square, two degrees of freedom).
const GATE: f64 = 13.8;
/// Beyond this the local plane is moved along.
const RECENTRE_M: f64 = 10_000.0;

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct Filter {
    origin: Option<LatLon>,
    /// Position and speed, metres around the origin. Both axes share one covariance, because their noise is equal.
    x: Option<([f64; 2], [f64; 2])>,
    p: [f64; 3],
    t: f64,
    odd: Vec<(f64, [f64; 2])>,
    far: Vec<(f64, [f64; 2])>,
    anchor: Option<[f64; 2]>,
    w: f64,
    shown: Option<[f64; 2]>,
    /// The phone turned up somewhere else without having been seen moving.
    #[serde(skip)] pub moved: bool,
}

fn norm(a: [f64; 2], b: [f64; 2]) -> f64 { (a[0] - b[0]).hypot(a[1] - b[1]) }
fn noise(a: Activity) -> f64 { match a { Activity::Still => 0.02, Activity::Walk | Activity::Unknown => 0.6, Activity::Run | Activity::Bike => 1.2, Activity::Car => 3.0 } }

impl Filter {
    /// One fix in local metres. `acc` is the radius that holds 68 % of fixes; `t` is in seconds.
    pub fn update(&mut self, t: f64, z: [f64; 2], acc: f64, activity: Activity) -> [f64; 2] {
        let r = acc.max(3.0).powi(2) / 2.3;
        if activity == Activity::Still {
            // Weighted mean of all agreeing fixes: it gets steadier with time instead of drifting.
            if self.anchor.is_none() { self.anchor = Some(self.x.map_or(z, |x| x.0)); self.w = 1.0 / r; }
            let mut a = self.anchor.unwrap();
            let near = 3.0 * (2.0 * r).sqrt();
            if norm(z, a) < near {
                self.w += 1.0 / r;
                for i in 0..2 { a[i] += (z[i] - a[i]) / (r * self.w); }
                self.far.clear();
            } else {
                // Moved while switched off: three agreeing fixes far away, or a quarter of an hour of them.
                self.far.retain(|o| norm(z, o.1) < near);
                self.far.push((t, z));
                if self.far.len() >= 3 && (norm(z, a) > 500.0 || t - self.far[0].0 > 900.0) { (a, self.w) = (z, 1.0 / r); self.far.clear(); self.moved = true; }
            }
            self.anchor = Some(a);
            self.t = t;
            return a;
        }
        if self.x.is_none() || self.anchor.is_some() {
            if self.anchor.is_none() { self.t = t; }
            self.far.clear();
            self.x = Some((self.anchor.take().unwrap_or(z), [0.0; 2]));
            self.p = [r, 0.0, 25.0];
        }
        let dt = (t - self.t).max(1e-3);
        self.t = t;
        let q = noise(activity).powi(2);
        let (mut x, mut v) = self.x.unwrap();
        for i in 0..2 { x[i] += v[i] * dt; }
        let [a, b, c] = self.p;
        self.p = [a + 2.0 * b * dt + c * dt * dt + q * dt.powi(4) / 4.0, b + c * dt + q * dt.powi(3) / 2.0, c + q * dt * dt];
        let (y, s) = ([z[0] - x[0], z[1] - x[1]], self.p[0] + r);
        if (y[0] * y[0] + y[1] * y[1]) / s > GATE {
            // Coast on the last speed until three odd fixes agree with each other.
            self.x = Some((x, v));
            self.odd.retain(|o| norm(z, o.1) < 60.0 * (t - o.0) + 3.0 * r.sqrt());
            self.odd.push((t, z));
            if self.odd.len() < 3 { return x }
            let ((t0, z0), (tm, zm), (t1, z1)) = (self.odd[0], self.odd[1], self.odd[self.odd.len() - 1]);
            let speed = [(z1[0] - z0[0]) / (t1 - t0), (z1[1] - z0[1]) / (t1 - t0)];
            let mid = [z0[0] + speed[0] * (tm - t0), z0[1] + speed[1] * (tm - t0)];
            if speed[0].hypot(speed[1]) > 70.0 || norm(zm, mid) > 4.0 * r.sqrt() { self.odd.remove(0); return x }
            (self.x, self.p) = (Some((z, speed)), [r, 0.0, 25.0]);
            self.odd.clear();
            return z;
        }
        self.odd.clear();
        let (k0, k1) = (self.p[0] / s, self.p[1] / s);
        for i in 0..2 { x[i] += k0 * y[i]; v[i] += k1 * y[i]; }
        self.p = [(1.0 - k0) * self.p[0], (1.0 - k0) * self.p[1], self.p[2] - k1 * self.p[1]];
        self.x = Some((x, v));
        x
    }

    /// The same in degrees. Returns the filtered position and the one to show, which does not twitch while parked.
    pub fn fix(&mut self, t_ms: u64, at: LatLon, acc: f64, activity: Activity) -> (LatLon, LatLon) {
        let o = *self.origin.get_or_insert(at);
        let p = self.update(t_ms as f64 / 1000.0, geo::to_xy(o, at), acc, activity);
        if self.shown.is_none_or(|s| activity != Activity::Still || norm(p, s) > acc.max(30.0)) { self.shown = Some(p); }
        let out = (geo::from_xy(o, p), geo::from_xy(o, self.shown.unwrap()));
        if p[0].hypot(p[1]) > RECENTRE_M { self.recentre(o, out.0); }
        out
    }
    fn recentre(&mut self, from: LatLon, to: LatLon) {
        let by = geo::to_xy(from, to);
        let mv = |p: &mut [f64; 2]| { p[0] -= by[0]; p[1] -= by[1]; };
        if let Some((x, _)) = &mut self.x { mv(x); }
        if let Some(a) = &mut self.anchor { mv(a); }
        if let Some(s) = &mut self.shown { mv(s); }
        self.odd.iter_mut().chain(&mut self.far).for_each(|o| mv(&mut o.1));
        self.origin = Some(to);
    }
    /// The position at the last update, without a new fix.
    pub fn now(&self) -> Option<LatLon> { Some(geo::from_xy(self.origin?, self.shown?)) }
}

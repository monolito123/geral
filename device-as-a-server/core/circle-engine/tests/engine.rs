//! Whole days of a phone's life, compressed into milliseconds.
use circle_engine::{battery, crash::*, drive::*, engine::*, fence::*, filter::Filter, geo, journey::Step, motion::{self, Activity}, redact, sos, wifi::*, Id};
use std::f64::consts::TAU;

/// Small deterministic random source, so every run tests the same days.
struct Rng(u64, Option<f64>);
impl Rng {
    fn new(seed: u64) -> Self { Self(seed, None) }
    fn next(&mut self) -> f64 { self.0 = self.0.wrapping_add(0x9e3779b97f4a7c15); let mut z = self.0; z = (z ^ (z >> 30)).wrapping_mul(0xbf58476d1ce4e5b9); z = (z ^ (z >> 27)).wrapping_mul(0x94d049bb133111eb); ((z ^ (z >> 31)) >> 11) as f64 / (1u64 << 53) as f64 }
    fn range(&mut self, a: f64, b: f64) -> f64 { a + (b - a) * self.next() }
    fn normal(&mut self) -> f64 { if let Some(x) = self.1.take() { return x } let (r, a) = ((-2.0 * (1.0 - self.next()).ln()).sqrt(), TAU * self.next()); self.1 = Some(r * a.sin()); r * a.cos() }
}
fn activity(s: &str) -> Activity { match s { "still" => Activity::Still, "walk" => Activity::Walk, "bike" => Activity::Bike, _ => Activity::Car } }
fn ids() -> impl FnMut() -> Id { let mut n = 0u8; move || { n += 1; [n; 16] } }

#[test]
fn the_filter_equals_the_reference() {
    let rows: Vec<(f64, f64, f64, f64, String, f64, f64)> = serde_json::from_str(include_str!("../../vectors/track.json")).unwrap();
    let mut f = Filter::default();
    for (i, (t, x, y, acc, a, wx, wy)) in rows.iter().enumerate() {
        let p = f.update(*t, [*x, *y], *acc, activity(a));
        assert!((p[0] - wx).abs() < 1e-5 && (p[1] - wy).abs() < 1e-5, "step {i}: {p:?} instead of {wx} {wy}");
        if i % 50 == 0 { f = serde_json::from_str(&serde_json::to_string(&f).unwrap()).unwrap(); }          // the app was killed and came back
    }
    assert_eq!(rows.len(), 450);
}

/// The same days as in sim/geofence.py: drift, multipath jumps, a wrong motion reading now and then.
fn day(rng: &mut Rng, base: f64, commutes: bool, wifi: bool) -> (usize, usize, usize) {
    let (rule, mut track, mut fence) = (Rule::default(), Filter::default(), Fence::first(base, &Rule::default(), false));
    let (mut drift, mut jump): ([f64; 2], Option<(f64, f64, f64, f64)>) = ([0.0; 2], None);
    let (mut t, mut run, mut moved, mut proof, mut real, mut alerts, mut prev, mut late) = (0.0, 0, vec![-1e9; 4], -1e9, 0, 0, base < 100.0, 0);
    let mut changed = 0.0;
    while t < 86_400.0 {
        let h = t / 3600.0;
        let moving = commutes && ((8.0..8.5).contains(&h) || (18.0..18.5).contains(&h));
        let d = base + if !commutes { 0.0 } else if (8.0..8.5).contains(&h) { 9000.0 * (h - 8.0) * 2.0 } else if (8.5..18.0).contains(&h) { 9000.0 } else if (18.0..18.5).contains(&h) { 9000.0 * (18.5 - h) * 2.0 } else { 0.0 };
        let (dt, sig, tau) = if moving { (15.0, 5.0, 30.0) } else { (60.0, 22.0, 120.0) };
        let k = f64::exp(-dt / tau);
        for x in &mut drift { *x = k * *x + (1.0 - k * k).sqrt() * sig * rng.normal(); }
        if !moving && jump.is_none() && rng.next() < dt / 7200.0 { jump = Some((t + rng.range(60.0, 420.0), rng.range(80.0, 260.0), rng.range(0.0, TAU), rng.range(0.25, 1.0))); }
        let (mut off, mut acc) = ([0.0; 2], 1.5 * sig * rng.range(0.7, 1.4));
        match jump { Some(j) if t > j.0 => jump = None, Some(j) => { off = [j.1 * j.2.cos(), j.1 * j.2.sin()]; acc = f64::max(acc, j.1 * j.3); } None => {} }
        let z = [d + drift[0] + off[0] + 3.0 * rng.normal(), drift[1] + off[1] + 3.0 * rng.normal()];
        let still = !moving && rng.next() > 0.01;
        let home = wifi && d < 100.0 && base < 100.0 && rng.next() > 0.02;
        if (d < 100.0) != prev { real += 1; prev = !prev; changed = t; }
        run = if still { 0 } else { run + 1 };
        if !still { moved.remove(0); moved.push(t); if t - moved[0] < 300.0 { proof = t; } }
        let p = track.update(t, z, acc, if run < 2 { Activity::Still } else { Activity::Car });
        if std::mem::take(&mut track.moved) { proof = t; }
        if fence.step(&rule, (t * 1000.0) as u64, p[0].hypot(p[1]), acc, home, ((t - proof) * 1000.0) as u64).is_some() { alerts += 1; if t - changed > 300.0 { late += 1; } }
        t += dt;
    }
    (real, alerts, late)
}

/// Returns real crossings, alerts and slow alerts of every situation. `DAYS=20000` measures instead of testing.
fn all_days(days: u32) -> Vec<(&'static str, bool, usize, usize, usize, usize)> {
    let cases = [("asleep at home", 0.0, false), ("at the edge", 85.0, false), ("neighbour stays in", 210.0, false), ("neighbour commutes", 210.0, true), ("leaves and returns", 0.0, true)];
    std::thread::scope(|s| {
        let jobs: Vec<_> = cases.into_iter().enumerate().flat_map(|(i, c)| [(i, c, true), (i, c, false)]).map(|(i, (name, base, commutes), wifi)| s.spawn(move || {
            let mut rng = Rng::new(20261228 + i as u64 * 2 + wifi as u64);
            let mut sum = (name, wifi, 0, 0, 0, 0);
            for _ in 0..days { let d = day(&mut rng, base, commutes, wifi); sum.2 += d.0; sum.3 += d.1; sum.4 += d.2; sum.5 += (d.0 != d.1) as usize; }
            sum
        })).collect();
        jobs.into_iter().map(|j| j.join().unwrap()).collect()
    })
}
/// Measured over 200,000 days: 16 false alerts, all for a commuting neighbour 210 m away, and 2 of 80,000 crossings missed.
#[test]
fn alerts_are_right_on_ten_thousand_days() {
    if let Ok(n) = std::env::var("DAYS") { for r in all_days(n.parse().unwrap()) { println!("{:<20} wifi {:<5} real {:>6} alerts {:>6} slow {:>4} wrong days {}", r.0, r.1, r.2, r.3, r.4, r.5); } return }
    let mut wrong_days = 0;
    for (name, wifi, real, alerts, slow, wrong) in all_days(1_000) {
        assert_eq!(real, if name == "leaves and returns" { 2_000 } else { 0 });
        if name != "neighbour commutes" { assert_eq!((wrong, alerts), (0, real), "{name}, Wi-Fi {wifi}"); }
        assert!(real == 0 || slow * 100 <= alerts, "{name}: {slow} of {alerts} came after more than five minutes");
        wrong_days += wrong;
    }
    assert!(wrong_days <= 2, "{wrong_days} wrong days");
}

const HOME: geo::LatLon = (-23.5505, -46.6333);
/// A morning with a real commute: sleep, drive with a red light and a fuel stop, work.
#[test]
fn a_morning_becomes_a_trip_two_visits_and_two_alerts() {
    let work = geo::from_xy(HOME, [9_000.0, 0.0]);
    let places = [Place { id: [101; 16], at: HOME, rule: Rule::default() }, Place { id: [102; 16], at: work, rule: Rule::default() }];
    let (mut rng, mut e, mut id, mut ev) = (Rng::new(3), Engine::default(), ids(), vec![]);
    let (mut now, mut x) = (6 * 3_600_000u64, 0.0f64);
    let c = Context { places: &places, battery: Some(80), drive: true, ..Default::default() };
    let mut fix = |e: &mut Engine, ev: &mut Vec<Event>, now: u64, x: f64, v: f64, a: Activity| {
        let sig = if v > 0.0 { 4.0 } else { 12.0 };
        let p = geo::from_xy(HOME, [x + sig * rng.normal(), sig * rng.normal()]);
        ev.extend(e.fix(now, &Fix { t: now, lat: p.0, lon: p.1, acc_m: if v > 0.0 { 8.0 } else { 25.0 }, speed: Some(v), activity: Some(a), mock: false }, &c, &mut id));
    };
    for _ in 0..60 { fix(&mut e, &mut ev, now, x, 0.0, Activity::Still); now += 60_000; }                                  // an hour in bed
    let still_points = ev.iter().filter(|v| matches!(v, Event::Point { .. })).count();
    assert!(still_points <= 6, "{still_points} points for one hour of sleep");
    e.hint(now, Activity::Car);
    assert_eq!(e.plan(now, &c).sample_ms, 2_000);
    let start = now;
    let mut leg = |to: f64, e: &mut Engine, ev: &mut Vec<Event>, now: &mut u64| {
        let mut v = 0.0;
        while x < to { let stop = to - x; v = f64::min(v + 4.0, 14.0).min((2.0 * 2.0 * stop).sqrt().max(1.5)); x += v * 2.0; *now += 2_000; fix(e, ev, *now, x, v, Activity::Car); }
    };
    leg(3_000.0, &mut e, &mut ev, &mut now);
    now += 90_000;                                                                                                       // red light
    leg(6_000.0, &mut e, &mut ev, &mut now);
    now += 240_000;                                                                                                      // four minutes at the pump
    leg(9_000.0, &mut e, &mut ev, &mut now);
    let arrived = now;
    e = serde_json::from_str(&serde_json::to_string(&e).unwrap()).unwrap();
    let mut id2 = ids();
    for _ in 0..12 { now += 60_000; let p = geo::from_xy(HOME, [9_000.0, 0.0]); ev.extend(e.fix(now, &Fix { t: now, lat: p.0, lon: p.1, acc_m: 20.0, speed: Some(0.0), activity: Some(Activity::Still), mock: false }, &c, &mut id2)); }
    let alerts: Vec<_> = ev.iter().filter_map(|v| match v { Event::Left { place, at, .. } => Some(('L', place[0], *at)), Event::Arrived { place, at, .. } => Some(('A', place[0], *at)), _ => None }).collect();
    assert_eq!(alerts.iter().map(|a| (a.0, a.1)).collect::<Vec<_>>(), [('L', 101), ('A', 102)]);
    assert!(alerts[0].2 - start < 180_000 && alerts[1].2 - arrived <= 180_000, "{alerts:?} {start} {arrived}");
    let trips: Vec<_> = ev.iter().filter_map(|v| match v { Event::Journey(Step::Ended { start, end, mode, distance_m, moving_ms, .. }) => Some((*start, *end, *mode, *distance_m, *moving_ms)), _ => None }).collect();
    assert_eq!(trips.len(), 1, "a red light and a fuel stop do not cut the trip");
    let (s, end, mode, m, moving) = trips[0];
    assert!(mode == Activity::Car && (8_700..9_500).contains(&m) && s.abs_diff(start) <= 60_000 && end.abs_diff(arrived) <= 10_000 && moving < end - s - 200_000, "{:?}", trips[0]);
    let points = ev.iter().filter(|v| matches!(v, Event::Point { .. })).count() - still_points;
    assert!((40..140).contains(&points), "{points} points for 9 km");
    let visits = ev.iter().filter(|v| matches!(v, Event::Journey(Step::Arrived { .. }))).count();
    assert_eq!(visits, 2);
    let Some(Event::DriveSummary { top_mps, .. }) = ev.iter().find(|v| matches!(v, Event::DriveSummary { .. })) else { panic!() };
    assert!((top_mps - 14.0).abs() < 0.1);
}

#[test]
fn a_parked_phone_does_not_walk() {
    let mut total = 0.0;
    for seed in 0..50 {
        let (mut rng, mut e, mut id, mut drift, mut last): (_, _, _, [f64; 2], Option<geo::LatLon>) = (Rng::new(seed), Engine::default(), ids(), [0.0; 2], None);
        for i in 0..480u64 {
            for x in &mut drift { *x = 0.6 * *x + 0.8 * 22.0 * rng.normal(); }
            let p = geo::from_xy(HOME, drift);
            let now = i * 60_000;
            let c = Context { battery: Some(50), ..Default::default() };
            for ev in e.fix(now, &Fix { t: now, lat: p.0, lon: p.1, acc_m: 33.0, speed: None, activity: Some(Activity::Still), mock: false }, &c, &mut id) {
                if let Event::Point { p, .. } = ev { if let Some(l) = last { total += geo::dist(l, p.at); } last = Some(p.at); }
            }
        }
    }
    assert!(total / 50.0 < 60.0, "{} m a night", total / 50.0);
}

#[test]
fn vague_old_and_fake_fixes_are_not_believed() {
    let (mut e, mut id, c) = (Engine::default(), ids(), Context { places: &[Place { id: [1; 16], at: HOME, rule: Rule::default() }], ..Default::default() });
    let f = |t, acc| Fix { t, lat: HOME.0, lon: HOME.1, acc_m: acc, activity: Some(Activity::Still), ..Default::default() };
    assert!(e.fix(1_000_000, &Fix { mock: true, ..f(1_000_000, 5.0) }, &c, &mut id).is_empty());
    assert!(e.fix(1_000_000, &Fix { lat: f64::NAN, ..f(1_000_000, 5.0) }, &c, &mut id).is_empty());
    // With nothing better, a vague one is shown as what it is and moves no fence and no trip.
    let ev = e.fix(1_000_000, &f(1_000_000, 1500.0), &c, &mut id);
    assert!(matches!(ev[..], [Event::Point { p: Shown { acc_m: 1500.0, .. }, publish: true }]) && !e.is_inside(&[1; 16]));
    assert!(!e.fix(1_010_000, &f(1_010_000, 20.0), &c, &mut id).is_empty() && e.is_inside(&[1; 16]));
    assert!(e.fix(1_020_000, &f(1_020_000, 900.0), &c, &mut id).is_empty(), "a good fix is recent enough");
    assert!(e.fix(1_100_000, &f(1_050_000, 5.0), &c, &mut id).is_empty(), "fifty seconds old");
    // The sign of life comes without a new fix.
    assert!(e.tick(1_010_000 + 899_000, &c, &mut id).is_empty());
    assert!(matches!(e.tick(1_010_000 + 900_000, &c, &mut id)[..], [Event::Point { publish: true, .. }]));
}

#[test]
fn moved_while_switched_off() {
    let places = [Place { id: [1; 16], at: HOME, rule: Rule::default() }];
    let (mut e, mut id, c) = (Engine::default(), ids(), Context { places: &places, ..Default::default() });
    let mut at = |e: &mut Engine, t: u64, x: f64| { let p = geo::from_xy(HOME, [x, 0.0]); e.fix(t, &Fix { t, lat: p.0, lon: p.1, acc_m: 15.0, activity: Some(Activity::Still), ..Default::default() }, &c, &mut id) };
    for i in 0..5 { at(&mut e, i * 60_000, 0.0); }
    let mut ev = vec![];
    for i in 0..8 { ev.extend(at(&mut e, 7_200_000 + i * 60_000, 20_000.0)); }
    let steps: Vec<_> = ev.iter().filter_map(|v| match v { Event::Journey(s) => Some(s.clone()), _ => None }).collect();
    let [Step::Departed { t: 240_000, .. }, Step::Started { .. }, Step::Ended { mode: Activity::Unknown, distance_m, start: 240_000, .. }, Step::Arrived { .. }] = steps[..] else { panic!("{steps:?}") };
    assert!(distance_m.abs_diff(20_000) < 100);
    assert!(ev.iter().any(|v| matches!(v, Event::Left { .. })) && !e.is_inside(&[1; 16]), "home does not claim the phone for ever");
}

#[test]
fn the_plan_follows_the_table() {
    let p = |a, low, live, s| { let p = motion::plan(a, low, live, s); (p.sample_ms / 1000, p.publish_ms / 1000, p.publish_m) };
    assert_eq!((p(Activity::Still, false, false, false), p(Activity::Still, true, false, false)), ((0, 900, 0), (0, 1800, 0)));
    assert_eq!((p(Activity::Walk, false, false, false), p(Activity::Bike, false, false, false), p(Activity::Car, false, false, false)), ((15, 60, 100), (5, 45, 150), (2, 30, 0)));
    assert_eq!((p(Activity::Car, true, false, false).1, p(Activity::Still, false, true, false).0, p(Activity::Still, true, false, true)), (60, 2, (1, 10, 0)));
}

#[test]
fn joining_the_router_counts_at_once() {
    let mut e = Engine::default();
    let places = [Place { id: [1; 16], at: HOME, rule: Rule::default() }];
    let (c, mut id) = (Context { places: &places, ..Default::default() }, ids());
    let far = geo::from_xy(HOME, [900.0, 0.0]);
    e.fix(1, &Fix { t: 1, lat: far.0, lon: far.1, acc_m: 10.0, ..Default::default() }, &c, &mut id);
    assert_eq!(e.joined(5, &[[1; 16]], By::Wifi), [Event::Arrived { place: [1; 16], by: By::Wifi, at: 5 }]);
    assert!(e.joined(6, &[[1; 16]], By::Wifi).is_empty() && e.is_inside(&[1; 16]));
}

#[test]
fn routers_are_learned_on_two_days_and_dropped_when_they_move() {
    let (mut l, day) = (Learner::default(), 86_400_000u64);
    let stay = |l: &mut Learner, d: u64, minutes: u64| (0..=minutes).map(|m| l.look(d * day + m * 60_000, [1; 16], b"r", 10.0, true, false)).any(|v| v == Verdict::Learned);
    assert!(!stay(&mut l, 1, 30) && !stay(&mut l, 1, 30) && !stay(&mut l, 2, 5) && stay(&mut l, 3, 11));
    assert_eq!(l.look(5 * day, [1; 16], b"r", 1500.0, false, true), Verdict::Drop);
    assert_eq!(l.look(5 * day, [1; 16], b"r", 900.0, false, true), Verdict::Nothing);
}

#[test]
fn braking_counts_and_a_gps_spike_does_not() {
    let mut d = Drive::default();
    let speeds = [14.0, 14.0, 14.0, 40.0, 14.0, 14.0, 6.0, 1.0, 0.0, 0.0, 7.0, 14.0, 14.0];
    let ev: Vec<_> = speeds.iter().enumerate().flat_map(|(i, v)| d.read(i as u64 * 2_000, *v, HOME, None, i >= 10)).collect();
    // The spike looks like one acceleration and one braking; both are single readings that a real car cannot do, yet they are bounded.
    assert!((d.top_mps - 14.0).abs() < 1e-9, "top speed needs two readings");
    assert!(ev.iter().any(|e| e.kind == Kind::HardBrake && e.at == 10_000 && e.value == 400));
    assert_eq!(d.phone_use_ms, 4_000);
}

// ------------------------------------------------------------------ crashes
struct Scene { det: Detector, t: u64, rng: Rng, found: Option<Crash> }
impl Scene {
    fn new() -> Self { Self { det: Detector::default(), t: 0, rng: Rng::new(5), found: None } }
    /// 100 readings a second, speed once a second. `f` gives acceleration without gravity for the time since the start of the part.
    fn play(&mut self, ms: u64, speed: impl Fn(f64) -> Option<f64>, f: impl Fn(f64) -> [f64; 3], spin: f64, fall: bool) -> &mut Self {
        for i in 0..ms / 10 {
            let s = i as f64 / 100.0;
            if i % 100 == 0 && let Some(v) = speed(s) { self.found = self.found.or(self.det.speed(self.t, v)); }
            let a = f(s);
            let g = if fall { 0.0 } else { 1.0 };
            let n = |r: &mut Rng| 0.05 * r.normal();
            let imu = Imu { t: self.t, a: [a[0] + n(&mut self.rng), a[1] + n(&mut self.rng), a[2] + g + n(&mut self.rng)], spin, pa: None };
            self.found = self.found.or(self.det.motion(imu));
            self.t += 10;
        }
        self
    }
}
fn pulse(peak: f64, ms: f64) -> impl Fn(f64) -> [f64; 3] { move |s| if s * 1000.0 < ms { [-peak, 0.0, 0.0] } else { [0.0; 3] } }

#[test]
fn a_crash_is_found_and_everyday_bumps_are_not() {
    let quiet = |_: f64| [0.0; 3];
    let crash = |peak: f64, ms: f64, before: f64| { let mut s = Scene::new(); s.play(5_000, |_| Some(before), quiet, 5.0, false).play(300, |_| None, pulse(peak, ms), 300.0, false).play(8_000, |_| Some(0.5), quiet, 2.0, false); s.found };
    let hit = crash(12.0, 100.0, 14.0).expect("50 km/h into a wall");
    assert!(hit.score >= 85 && hit.impact.delta_v > 8.0, "{hit:?}");
    assert!(crash(5.0, 80.0, 12.0).is_some(), "a moderate collision");
    assert!(crash(12.0, 100.0, 3.0).is_none(), "slower than 24 km/h: not armed");
    assert!(crash(2.5, 200.0, 14.0).is_none(), "hard braking stays under 4 g");
    // A pothole: a sharp but short knock, and the car drives on.
    let mut s = Scene::new();
    s.play(5_000, |_| Some(14.0), quiet, 5.0, false).play(200, |_| None, pulse(6.0, 20.0), 50.0, false).play(20_000, |_| Some(14.0), quiet, 5.0, false);
    assert!(s.found.is_none());
    // The same knock right before a red light: too little change of speed.
    let mut s = Scene::new();
    s.play(5_000, |_| Some(10.0), quiet, 5.0, false).play(200, |_| None, pulse(6.0, 20.0), 50.0, false).play(8_000, |t| Some(10.0 - 1.5 * t), quiet, 5.0, false);
    assert!(s.found.is_none());
    // The phone falls into the footwell while the car keeps moving.
    let mut s = Scene::new();
    s.play(5_000, |_| Some(14.0), quiet, 5.0, false).play(350, |_| None, quiet, 400.0, true).play(200, |_| None, pulse(9.0, 60.0), 400.0, false).play(20_000, |_| Some(14.0), quiet, 5.0, false);
    assert!(s.found.is_none());
    // No satellites after the crash: lying still is the evidence.
    let mut s = Scene::new();
    s.play(5_000, |_| Some(25.0), quiet, 5.0, false).play(300, |_| None, pulse(15.0, 110.0), 500.0, false).play(9_000, |_| None, quiet, 0.0, false);
    assert!(s.found.is_some_and(|c| c.after_mps.is_none()));
}

#[test]
fn clocks_of_battery_escort_and_sos() {
    let s = |pct: &[u32]| pct.iter().enumerate().map(|(i, p)| (i as u64 * 600_000, *p, false)).collect::<Vec<_>>();
    assert_eq!(battery::empty_in_min(&s(&[60, 58, 56, 54, 52, 50])), Some(250));
    assert_eq!(battery::empty_in_min(&s(&[60, 59, 58])), None, "less than five percent used");
    let mut c = s(&[60, 50, 40]); c.push((1_800_000, 41, true));
    assert_eq!(battery::empty_in_min(&c), None);
    assert_eq!((sos::escort(1000, 300, 0), sos::escort(1000, 300, 1000), sos::escort(1000, 300, 301_000)), (sos::Escort::Wait(1000), sos::Escort::Ask, sos::Escort::Escalate));
    assert_eq!((sos::update_every(0, true), sos::update_every(0, false), sos::update_every(900_000, false)), (2_000, 10_000, 60_000));
}

#[test]
fn codes_are_hidden_and_ordinary_texts_are_not() {
    for t in ["Your code is 123456", "G-482913 is your Google verification code.", "Seu código de verificação: 482 913", "Use 4829-1307 as your security code", "OTP 9921", "Dein Sicherheitscode lautet 77 1234", "인증번호 [482913]", "验证码 839201，5分钟内有效"] { assert!(redact::has_code(t), "{t}"); }
    for t in ["Dinner at 19:30?", "I paid $1200 yesterday", "Call me: +55 11 91234-5678", "See you on 12/05/2026", "He ran 10000 m", "Room 204", "Total: 1.234,50 €", "Meeting 2026 plans", "Take pin 3 and 4", "The code review is done"] { assert!(!redact::has_code(t), "{t}"); }
    let n = |package| redact::Notice { package, title: "Ana", text: "code 123456", ..Default::default() };
    assert_eq!(redact::mirror(&n("com.whatsapp"), None, "hidden"), redact::Mirror::No("not allowed"));
    assert_eq!(redact::mirror(&n("com.whatsapp"), Some("mirror"), "hidden"), redact::Mirror::Yes { title: "Ana".into(), text: "hidden".into() });
    assert_eq!(redact::mirror(&n("com.nu.production"), Some("mirror"), "hidden"), redact::Mirror::No("protected app"));
    assert_eq!(redact::mirror(&n("net.mybank.app"), Some("mirror"), "hidden"), redact::Mirror::No("protected app"));
    assert!(matches!(redact::mirror(&redact::Notice { ongoing: true, ..n("a.b") }, Some("mirror"), ""), redact::Mirror::No(_)));
    assert!(redact::is_system_guard("com.android.settings", "com.android.settings.Settings$AccessibilitySettingsActivity") && !redact::is_system_guard("com.android.settings", "com.android.settings.Settings$DisplaySettingsActivity"));
    for ok in ["+55 11 91234-5678", "(11) 91234-5678"] { assert!(redact::sms_allowed(ok), "{ok}"); }
    for bad in ["40404", "0900 123456", "+1 900 555 0100", "123;456789", "1+1123456789"] { assert!(!redact::sms_allowed(bad), "{bad}"); }
    assert_eq!(redact::link_domain("https://Example.org:8443/a?b=c").as_deref(), Some("example.org"));
    for bad in ["http://example.org", "tel:123", "intent://x#Intent;end", "https://user@evil.org", "https://a b.org", "javascript:alert(1)", "https://localhost"] { assert!(redact::link_domain(bad).is_none(), "{bad}"); }
}

#[test]
fn distances_grid_and_paths() {
    let rio = (-22.9068, -43.1729);
    assert!((geo::dist(HOME, rio) - 360_750.0).abs() < 1_500.0);
    for p in [HOME, rio, (0.001, 179.9999), (64.1, -21.9), (-0.0001, -0.0001)] {
        let q = geo::from_xy(p, [1234.0, -567.0]);
        let v = geo::to_xy(p, q);
        assert!((v[0] - 1234.0).abs() < 1e-3 && (v[1] + 567.0).abs() < 1e-3 && (geo::dist(p, q) - 1357.98).abs() < 1.0, "{p:?}");
        let c = geo::coarse(p);
        assert!(geo::dist(p, c) < 3_700.0 && geo::coarse(c) == c, "{p:?}");
        assert_eq!(geo::coarse(geo::from_xy(c, [100.0, 100.0])), c, "small moves stay in the square");
    }
    let path: Vec<_> = (0..500).map(|i| geo::from_xy(HOME, if i < 250 { [i as f64 * 10.0, (i % 3) as f64] } else { [2500.0, (i - 250) as f64 * 10.0] })).collect();
    let keep = geo::simplify(&path, 10.0);
    assert!(keep.len() <= 4 && keep[0] == 0 && *keep.last().unwrap() == 499, "{keep:?}");
    assert_eq!(geo::encode_path(&[(38.5, -120.2), (40.7, -120.95), (43.252, -126.453)]), b"_p~iF~ps|U_ulLnnqC_mqNvxq`@");
    let back = geo::decode_path(&geo::encode_path(&path)).unwrap();
    assert!(back.iter().zip(&path).all(|(a, b)| geo::dist(*a, *b) < 1.0) && geo::decode_path(b"_p~").is_none());
}

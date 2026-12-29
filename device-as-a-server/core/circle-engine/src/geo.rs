//! Distances, the 5 km grid, and paths for the map.
const EARTH_M: f64 = 6_371_008.8;
pub type LatLon = (f64, f64);

pub fn dist(a: LatLon, b: LatLon) -> f64 {
    let (la, lb) = (a.0.to_radians(), b.0.to_radians());
    let h = ((lb - la) / 2.0).sin().powi(2) + la.cos() * lb.cos() * ((b.1 - a.1).to_radians() / 2.0).sin().powi(2);
    2.0 * EARTH_M * h.sqrt().min(1.0).asin()
}
pub fn e7(x: f64) -> i32 { (x * 1e7).round() as i32 }
pub fn deg(x: i32) -> f64 { x as f64 / 1e7 }

/// East and north metres around a point. Good to a few centimetres within 10 km.
pub fn to_xy(o: LatLon, p: LatLon) -> [f64; 2] {
    let dlon = (p.1 - o.1 + 540.0).rem_euclid(360.0) - 180.0;                    // also right across the date line
    [dlon.to_radians() * o.0.to_radians().cos() * EARTH_M, (p.0 - o.0).to_radians() * EARTH_M]
}
pub fn from_xy(o: LatLon, v: [f64; 2]) -> LatLon {
    let lat = (o.0 + (v[1] / EARTH_M).to_degrees()).clamp(-90.0, 90.0);
    let lon = o.1 + (v[0] / (EARTH_M * o.0.to_radians().cos().max(1e-6))).to_degrees();
    (lat, (lon + 540.0).rem_euclid(360.0) - 180.0)
}

/// City-level sharing: the centre of a fixed 5 km square. A fixed grid cannot be averaged out, random noise can.
pub fn coarse(p: LatLon) -> LatLon {
    let step = 5_000.0 / (EARTH_M * std::f64::consts::PI / 180.0);
    let lat = (((p.0 / step).floor() + 0.5) * step).clamp(-89.9, 89.9);
    let n = (360.0 / (step / lat.to_radians().cos().max(0.01))).floor().max(1.0);           // a whole number of squares around the globe
    (lat, ((((p.1 + 180.0) / 360.0 * n).floor().rem_euclid(n)) + 0.5) * 360.0 / n - 180.0)
}

/// Douglas–Peucker. Keeps the indices of the points that matter at this tolerance.
pub fn simplify(p: &[LatLon], tol_m: f64) -> Vec<usize> {
    if p.len() < 3 { return (0..p.len()).collect() }
    let mut keep = vec![false; p.len()];
    (keep[0], keep[p.len() - 1]) = (true, true);
    let mut todo = vec![(0, p.len() - 1)];
    while let Some((a, b)) = todo.pop() {
        let end = to_xy(p[a], p[b]);
        let len2 = end[0] * end[0] + end[1] * end[1];
        let (mut worst, mut at) = (tol_m, 0);
        for (i, q) in p.iter().enumerate().take(b).skip(a + 1) {
            let v = to_xy(p[a], *q);
            let k = if len2 > 0.0 { ((v[0] * end[0] + v[1] * end[1]) / len2).clamp(0.0, 1.0) } else { 0.0 };
            let d = (v[0] - k * end[0]).hypot(v[1] - k * end[1]);
            if d > worst { (worst, at) = (d, i); }
        }
        if at > 0 { keep[at] = true; todo.push((a, at)); todo.push((at, b)); }
    }
    (0..p.len()).filter(|i| keep[*i]).collect()
}

/// The usual text form of a path, five decimals.
pub fn encode_path(p: &[LatLon]) -> Vec<u8> {
    let (mut out, mut prev) = (vec![], (0i64, 0i64));
    for q in p {
        let now = ((q.0 * 1e5).round() as i64, (q.1 * 1e5).round() as i64);
        for d in [now.0 - prev.0, now.1 - prev.1] {
            let mut v = ((d << 1) ^ (d >> 63)) as u64;
            while v >= 0x20 { out.push((v as u8 & 0x1f | 0x20) + 63); v >>= 5; }
            out.push(v as u8 + 63);
        }
        prev = now;
    }
    out
}
pub fn decode_path(b: &[u8]) -> Option<Vec<LatLon>> {
    let (mut out, mut at, mut i) = (vec![], [0i64; 2], 0);
    while i < b.len() {
        for a in &mut at {
            let (mut v, mut shift) = (0u64, 0);
            loop {
                let c = b.get(i)?.checked_sub(63)? as u64;
                i += 1;
                if shift > 35 { return None }
                v |= (c & 0x1f) << shift;
                shift += 5;
                if c < 0x20 { break }
            }
            *a += (v >> 1) as i64 ^ -((v & 1) as i64);
        }
        out.push((at[0] as f64 / 1e5, at[1] as f64 / 1e5));
    }
    Some(out)
}

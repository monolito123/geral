//! Position batches: columns of differences, so 32 fixes take about 400 bytes.
use crate::{ids, pb, Id};

/// One position as the phone stores it. `activity`: 0 unknown, 1 still, 2 walk, 3 run, 4 bike, 5 car.
#[derive(Clone, Copy, Debug, PartialEq, Default)]
pub struct Point { pub seq: u64, pub t: u64, pub lat_e7: i32, pub lon_e7: i32, pub acc_dm: u32, pub speed_cms: u32, pub activity: u32 }

pub const MAX_BATCH: usize = 128;

/// Points must be in order of `seq`, without gaps.
pub fn pack(device: &Id, pts: &[Point], battery: u32, source: u32, keep_days: u32, coarse: bool) -> pb::LocationBatch {
    let mut b = pb::LocationBatch { device_id: device.to_vec(), battery, source, keep_days, coarse, ..Default::default() };
    let Some(first) = pts.first() else { return b };
    (b.first_seq, b.t0_ms) = (first.seq, first.t);
    let (mut t, mut lat, mut lon) = (first.t, 0i32, 0i32);
    for p in pts {
        let dt = ((p.t.saturating_sub(t) + 500) / 1000) as u32;
        b.dt_s.push(dt);
        t += dt as u64 * 1000;
        b.dlat_e7.push(p.lat_e7.wrapping_sub(lat));
        b.dlon_e7.push(p.lon_e7.wrapping_sub(lon));
        (lat, lon) = (p.lat_e7, p.lon_e7);
        b.acc_dm.push(p.acc_dm);
        b.speed_cms.push(p.speed_cms);
        b.activity.push(p.activity);
    }
    b
}

/// Refuses columns of different length and positions outside the globe.
pub fn unpack(b: &pb::LocationBatch) -> Option<(Id, Vec<Point>)> {
    let n = b.dt_s.len();
    let same = [b.dlat_e7.len(), b.dlon_e7.len(), b.acc_dm.len(), b.speed_cms.len(), b.activity.len()].iter().all(|l| *l == n);
    if !same || n > MAX_BATCH { return None }
    let (mut t, mut lat, mut lon) = (b.t0_ms, 0i32, 0i32);
    let mut out = Vec::with_capacity(n);
    for i in 0..n {
        t = t.checked_add(b.dt_s[i] as u64 * 1000)?;
        (lat, lon) = (lat.wrapping_add(b.dlat_e7[i]), lon.wrapping_add(b.dlon_e7[i]));
        if lat.unsigned_abs() > 900_000_000 || lon.unsigned_abs() > 1_800_000_000 || b.activity[i] > 5 { return None }
        out.push(Point { seq: b.first_seq.checked_add(i as u64)?, t, lat_e7: lat, lon_e7: lon, acc_dm: b.acc_dm[i], speed_cms: b.speed_cms[i], activity: b.activity[i] });
    }
    Some((ids::id(&b.device_id)?, out))
}

//! Time until the battery is empty, for systems that do not say it themselves.
const LOOK_BACK_MS: u64 = 3 * 3_600_000;
const MIN_DROP: u32 = 5;

/// `samples`: time, percent, charging; oldest first. None while charging or before five percent are used.
pub fn empty_in_min(samples: &[(u64, u32, bool)]) -> Option<u32> {
    let (now, pct, charging) = *samples.last()?;
    if charging { return None }
    let start = samples.iter().rposition(|s| s.2).map_or(0, |i| i + 1);
    let s: Vec<(f64, f64)> = samples[start..].iter().filter(|s| now.saturating_sub(s.0) <= LOOK_BACK_MS).map(|s| (s.0 as f64 / 60_000.0, s.1 as f64)).collect();
    if s.len() < 3 || s[0].1 - (pct as f64) < MIN_DROP as f64 { return None }
    let n = s.len() as f64;
    let (mx, my) = (s.iter().map(|p| p.0).sum::<f64>() / n, s.iter().map(|p| p.1).sum::<f64>() / n);
    let slope = s.iter().map(|p| (p.0 - mx) * (p.1 - my)).sum::<f64>() / s.iter().map(|p| (p.0 - mx).powi(2)).sum::<f64>();
    (slope < 0.0).then(|| (pct as f64 / -slope).round().min(20_000.0) as u32)
}

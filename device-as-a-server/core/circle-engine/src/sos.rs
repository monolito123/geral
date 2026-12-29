//! The clocks of emergencies and escorts.
pub const COUNTDOWN_MS: u64 = 10_000;
pub const CRASH_COUNTDOWN_MS: u64 = 30_000;
/// Nobody has answered: push again, offer the dialer and a prepared SMS.
pub const NO_ANSWER_MS: u64 = 60_000;
const BUSY_MS: u64 = 15 * 60_000;

/// Time between position updates, on a direct link and through relays.
pub fn update_every(since_sent: u64, direct: bool) -> u64 { match (since_sent < BUSY_MS, direct) { (true, true) => 2_000, (true, false) => 10_000, _ => 60_000 } }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Escort { Wait(u64), Ask, Escalate }
/// Both the traveller's and the watchers' phones run this clock, so the alarm does not depend on the traveller's battery.
pub fn escort(due: u64, grace_s: u32, now: u64) -> Escort {
    let last = due + grace_s as u64 * 1000;
    if now >= last { Escort::Escalate } else if now >= due { Escort::Ask } else { Escort::Wait(due) }
}

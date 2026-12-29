//! Learns the routers of a place. Only hashes under the place's own random key reach this code.
use crate::Id;
use serde::{Deserialize, Serialize};

const STAY_MS: u64 = 10 * 60_000;
const DAYS: usize = 2;
const FAR_M: f64 = 1_000.0;
const MAX_SEEN: usize = 200;

#[derive(Clone, Debug, Serialize, Deserialize)]
struct Seen { place: Id, hash: Vec<u8>, since: u64, last: u64, days: Vec<u64> }
#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct Learner { seen: Vec<Seen> }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Verdict { Nothing, Learned, Drop }

impl Learner {
    /// One look at the router in use, for one place. `inside`: the fence says the phone is there. `known`: already learned.
    pub fn look(&mut self, now: u64, place: Id, hash: &[u8], dist_m: f64, inside: bool, known: bool) -> Verdict {
        if dist_m > FAR_M { self.seen.retain(|s| s.place != place || s.hash != hash); return if known { Verdict::Drop } else { Verdict::Nothing } }
        if known || !inside { return Verdict::Nothing }
        if self.seen.len() >= MAX_SEEN { self.seen.sort_by_key(|s| s.last); self.seen.drain(..MAX_SEEN / 4); }
        let i = self.seen.iter().position(|s| s.place == place && s.hash == hash).unwrap_or_else(|| { self.seen.push(Seen { place, hash: hash.into(), since: now, last: now, days: vec![] }); self.seen.len() - 1 });
        let s = &mut self.seen[i];
        if now.saturating_sub(s.last) > 20 * 60_000 || s.last > now { s.since = now; } // the stay was interrupted
        s.last = now;
        let day = now / 86_400_000;
        if now - s.since >= STAY_MS && !s.days.contains(&day) { s.days.push(day); }
        if s.days.len() >= DAYS { self.seen.remove(i); return Verdict::Learned }
        Verdict::Nothing
    }
}

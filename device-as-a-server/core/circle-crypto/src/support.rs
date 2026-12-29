//! Helping someone outside the circle: twelve digits read aloud become a strong shared key.
//! Six digits find the mailbox, six are the password of a SPAKE2 exchange that allows one guess per run.
use circle_proto::{ids, invite::Shared};
use nostr::prelude::{Keys, SecretKey};
use spake2::{Ed25519Group, Identity, Password, Spake2};

pub const WINDOW_MS: u64 = 10 * 60_000;
pub const MAX_RUNS: u32 = 3;

#[derive(Clone, PartialEq)]
pub struct Code(String);
impl Code {
    pub fn random() -> Self {
        let n = u64::from_be_bytes(ids::random()) % 1_000_000_000_000;                // the bias of 2^64 mod 10^12 is below 1 in 10^7
        Self(format!("{n:012}"))
    }
    /// Accepts spaces and dashes, because people type what they hear.
    pub fn parse(s: &str) -> Option<Self> {
        let d: String = s.chars().filter(|c| !matches!(c, ' ' | '-' | '\u{a0}')).collect();
        (d.len() == 12 && d.bytes().all(|b| b.is_ascii_digit())).then_some(Self(d))
    }
    pub fn show(&self) -> String { self.0.as_bytes().chunks(4).map(|c| std::str::from_utf8(c).unwrap()).collect::<Vec<_>>().join(" ") }
    /// Where both phones meet. Anyone can compute it, so it protects nothing; the password does.
    pub fn mailbox(&self, now_ms: u64) -> Keys {
        let window = (now_ms / WINDOW_MS).to_be_bytes();
        (0u8..=255).find_map(|n| SecretKey::from_slice(&ids::sha256(&[b"circle/1 support\0", self.0[..6].as_bytes(), &window, &[n]])).ok()).map(Keys::new).expect("one of 256 values is valid")
    }
}

/// One run of the exchange. The owner of the phone that needs help is the host.
pub struct Run { state: Spake2<Ed25519Group>, pub message: Vec<u8> }
impl Run {
    pub fn new(code: &Code, host: bool) -> Self {
        let (pw, h, g) = (Password::new(&code.0.as_bytes()[6..]), Identity::new(b"circle/1 host"), Identity::new(b"circle/1 helper"));
        let (state, message) = if host { Spake2::start_a(&pw, &h, &g) } else { Spake2::start_b(&pw, &h, &g) };
        Self { state, message }
    }
    /// The two keys match only if both sides typed the same digits. The first sealed message shows whether they do.
    pub fn finish(self, their_message: &[u8]) -> Option<Shared> { Some(Shared::new(&self.state.finish(their_message).ok()?, b"circle/1 support")) }
}

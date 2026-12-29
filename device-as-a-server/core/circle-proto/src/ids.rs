//! Identifiers. A phone or person is known by a hash of its public key, so an id cannot be claimed without the key.
use sha2::{Digest, Sha256};

pub type Id = [u8; 16];

pub fn random<const N: usize>() -> [u8; N] {
    let mut b = [0u8; N];
    getrandom::fill(&mut b).expect("the operating system has no randomness");
    b
}

/// UUIDv7: the first 48 bits are the time, so ids sort by age.
pub fn uuid7(now_ms: u64) -> Id {
    let mut b: Id = random();
    b[..6].copy_from_slice(&now_ms.to_be_bytes()[2..]);
    b[6] = (b[6] & 0x0f) | 0x70;
    b[8] = (b[8] & 0x3f) | 0x80;
    b
}

pub fn sha256(parts: &[&[u8]]) -> [u8; 32] {
    let mut h = Sha256::new();
    for p in parts { h.update(p); }
    h.finalize().into()
}

fn short(label: &str, key: &[u8]) -> Id {
    sha256(&[label.as_bytes(), &[0], key])[..16].try_into().unwrap()
}
pub fn user_id(pk: &[u8; 32]) -> Id { short("circle/1 user", pk) }
pub fn device_id(pk: &[u8; 32]) -> Id { short("circle/1 device", pk) }

pub fn id(b: &[u8]) -> Option<Id> { b.try_into().ok() }
pub fn key32(b: &[u8]) -> Option<[u8; 32]> { b.try_into().ok() }

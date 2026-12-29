//! The number two people compare to be sure nobody sits between their phones.
use sha2::{Digest, Sha512};

fn half(pk: &[u8; 32], user_id: &[u8; 16]) -> String {
    let mut h: Vec<u8> = [&[0u8, 1][..], pk, user_id].concat();
    for _ in 0..5200 {
        let mut d = Sha512::new();
        d.update(&h);
        d.update(pk);
        h = d.finalize().to_vec();
    }
    (0..30).step_by(5).map(|i| format!("{:05}", h[i..i + 5].iter().fold(0u64, |n, b| n << 8 | *b as u64) % 100_000)).collect::<Vec<_>>().join(" ")
}

/// Sixty digits in twelve groups, the same on both phones.
pub fn safety_number(a_pk: &[u8; 32], b_pk: &[u8; 32]) -> String {
    let mut n = [half(a_pk, &crate::ids::user_id(a_pk)), half(b_pk, &crate::ids::user_id(b_pk))];
    n.sort();
    n.join("  ")
}

//! Keys that every member can compute from the circle's current secret.
use circle_proto::Id;
use hkdf::Hkdf;
use hmac::{Hmac, KeyInit, Mac};
use nostr::prelude::{Keys, SecretKey};
use sha2::Sha256;

pub struct EpochKeys { hk: Hkdf<Sha256> }

impl EpochKeys {
    pub fn new(secret: &[u8; 32], circle: &Id) -> Self { Self { hk: Hkdf::new(Some(circle), secret) } }
    fn out(&self, label: &str, rest: &[&[u8]]) -> [u8; 32] {
        let mut b = [0u8; 32];
        self.hk.expand(&[label.as_bytes(), &rest.concat()].concat(), &mut b).expect("32 bytes are always possible");
        b
    }
    pub fn lan(&self) -> [u8; 32] { self.out("circle/1 lan", &[]) }
    pub fn ble(&self) -> [u8; 32] { self.out("circle/1 ble", &[]) }
    /// The relay address of one phone's last position for one day. The first counter that gives a valid key wins.
    pub fn slot(&self, device: &Id, day: u32) -> Keys {
        (0u8..=255).find_map(|n| SecretKey::from_slice(&self.out("circle/1 slot", &[device, &day.to_be_bytes(), &[n]])).ok()).map(Keys::new).expect("one of 256 values is valid")
    }
    pub fn slot_name(&self, device: &Id, day: u32) -> String {
        self.out("circle/1 slot name", &[device, &day.to_be_bytes()])[..8].iter().map(|b| format!("{b:02x}")).collect()
    }
}

pub fn day(now_ms: u64) -> u32 { (now_ms / 86_400_000) as u32 }

/// What a phone shows on the LAN or over BLE. Without the circle key two sightings cannot be linked.
pub fn tag(key: &[u8; 32], salt: &[u8], device: &Id) -> [u8; 8] {
    let m = Hmac::<Sha256>::new_from_slice(key).expect("any length").chain_update(salt).chain_update(device).finalize().into_bytes();
    m[..8].try_into().unwrap()
}

/// Router addresses are kept only as this hash, under a random key of the place.
pub fn router_hash(place_salt: &[u8], bssid: &str) -> [u8; 32] {
    Hmac::<Sha256>::new_from_slice(place_salt).expect("any length").chain_update(bssid.to_ascii_lowercase()).finalize().into_bytes().into()
}

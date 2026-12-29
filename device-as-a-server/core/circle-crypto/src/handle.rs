//! Sealed push handles. A phone encrypts its push token to the gateway and gives each peer its own copy.
//! Peers cannot read the token, and the gateway stores nothing: everything it needs arrives with the request.
use circle_proto::ids;
use hpke::{aead::ChaCha20Poly1305, kdf::HkdfSha256, kem::X25519HkdfSha256, Deserializable, Kem as _, OpModeR, OpModeS, Serializable};
use serde::{Deserialize, Serialize};

type Kem = X25519HkdfSha256;
const INFO: &[u8] = b"circle/1 push";
/// Every handle has this size, so its length says nothing about the phone.
pub const HANDLE_LEN: usize = 512;
const PLAIN_LEN: usize = HANDLE_LEN - 4 - 32 - 16;
pub const HANDLE_DAYS: u64 = 7;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Class { Location = 1, Silent = 2, Alert = 3, Critical = 4, Call = 5 }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Service { Fcm = 1, Apns = 2, ApnsSandbox = 3 }

/// What the gateway reads out of a handle.
#[derive(Clone, Debug, PartialEq)]
pub struct Handle { pub service: Service, pub app: String, pub token: String, pub classes: Vec<Class>, pub until_s: u64 }

impl Handle {
    fn encode(&self) -> Option<Vec<u8>> {
        let mask = self.classes.iter().fold(0u8, |m, c| m | 1 << *c as u8);
        let mut b = vec![1, self.service as u8, mask];
        b.extend(self.until_s.to_be_bytes());
        for s in [&self.app, &self.token] { b.extend((s.len() as u16).to_be_bytes()); b.extend(s.as_bytes()); }
        if b.len() > PLAIN_LEN { return None }
        b.resize(PLAIN_LEN, 0);
        Some(b)
    }
    fn decode(b: &[u8]) -> Option<Self> {
        if b.len() != PLAIN_LEN || b[0] != 1 { return None }
        let service = match b[1] { 1 => Service::Fcm, 2 => Service::Apns, 3 => Service::ApnsSandbox, _ => return None };
        let classes = [Class::Location, Class::Silent, Class::Alert, Class::Critical, Class::Call].into_iter().filter(|c| b[2] & 1 << *c as u8 != 0).collect();
        let until_s = u64::from_be_bytes(b[3..11].try_into().ok()?);
        let mut at = 11;
        let mut text = || { let n = u16::from_be_bytes(b.get(at..at + 2)?.try_into().ok()?) as usize; let s = String::from_utf8(b.get(at + 2..at + 2 + n)?.to_vec()).ok(); at += 2 + n; s };
        Some(Self { service, classes, until_s, app: text()?, token: text()? })
    }
}

/// The gateway's key pair. Its public half is published at /v1/keys.
pub struct GatewayKey { sk: <Kem as hpke::Kem>::PrivateKey, pub pk: [u8; 32] }
impl GatewayKey {
    pub fn derive(seed: &[u8; 32]) -> Self { let (sk, pk) = Kem::derive_keypair(seed); Self { sk, pk: pk.to_bytes().into() } }
    pub fn id(&self) -> [u8; 4] { key_id(&self.pk) }
    pub fn open(&self, sealed: &[u8]) -> Option<Handle> {
        if sealed.len() != HANDLE_LEN || sealed[..4] != self.id() { return None }
        let enc = <Kem as hpke::Kem>::EncappedKey::from_bytes(&sealed[4..36]).ok()?;
        let plain = hpke::single_shot_open::<ChaCha20Poly1305, HkdfSha256, Kem>(&OpModeR::Base, &self.sk, &enc, INFO, &sealed[36..], &sealed[..4]).ok()?;
        Handle::decode(&plain)
    }
}
pub fn key_id(pk: &[u8; 32]) -> [u8; 4] { ids::sha256(&[pk])[..4].try_into().unwrap() }

pub fn seal(gateway_pk: &[u8; 32], h: &Handle) -> Option<Vec<u8>> {
    let pk = <Kem as hpke::Kem>::PublicKey::from_bytes(gateway_pk).ok()?;
    let id = key_id(gateway_pk);
    let (enc, ct) = hpke::single_shot_seal::<ChaCha20Poly1305, HkdfSha256, Kem>(&OpModeS::Base, &pk, INFO, &h.encode()?, &id).ok()?;
    Some([&id[..], &enc.to_bytes(), &ct].concat())
}

// ------------------------------------------------------------------ the three calls of the gateway, as JSON
#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct WakeRequest {
    /// base64 of the sealed handle
    pub handle: String,
    pub class: Class,
    /// base64 of a sealed `Frame`, empty for a plain wake
    #[serde(default)]
    pub frame: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub collapse: Option<String>,
    pub ttl_s: u32,
}
#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct TurnRequest { pub handle: String }
#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
pub struct TurnReply { pub urls: Vec<String>, pub username: String, pub credential: String, pub ttl_s: u32 }
#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
pub struct KeysReply { pub current: String, pub next: Option<String>, pub renew_after_s: u64 }

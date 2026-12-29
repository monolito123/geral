//! Joining: the invitation in a QR code or link, and the sealed box both sides use before they know each other's keys.
use crate::{ids, pb, Id};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD as B64, Engine};
use chacha20poly1305::{aead::{Aead, Payload}, ChaCha20Poly1305, KeyInit};
use hkdf::Hkdf;
use prost::Message;
use sha2::Sha256;

pub const LINK: &str = "circle1://join#";
pub const IN_PERSON_MS: u64 = 10 * 60_000;
pub const FROM_AFAR_MS: u64 = 24 * 3_600_000;

pub fn to_link(i: &pb::Invite) -> String { format!("{LINK}{}", B64.encode(i.encode_to_vec())) }
pub fn from_link(s: &str) -> Option<pb::Invite> {
    let i = pb::Invite::decode(B64.decode(s.trim().strip_prefix(LINK)?).ok()?.as_slice()).ok()?;
    let ok = i.circle_id.len() == 16 && i.user_pk.len() == 32 && i.sign_pk.len() == 32 && i.secret.len() == 32 && !i.relays.is_empty();
    ok.then_some(i)
}

/// Keys that come from a shared secret: a scanned invitation, or a support code after SPAKE2.
#[derive(Clone)]
pub struct Shared { key: [u8; 32], mailbox: [u8; 32], tag: [u8; 8] }

impl Shared {
    pub fn new(secret: &[u8], context: &[u8]) -> Self {
        let hk = Hkdf::<Sha256>::new(Some(context), secret);
        let out = |info: &str| { let mut b = [0u8; 32]; hk.expand(info.as_bytes(), &mut b).unwrap(); b };
        Self { key: out("circle/1 join key"), mailbox: out("circle/1 join mailbox"), tag: out("circle/1 join tag")[..8].try_into().unwrap() }
    }
    pub fn of(i: &pb::Invite) -> Self { Self::new(&i.secret, &i.circle_id) }
    /// Seed of the relay mailbox where the first message waits.
    pub fn mailbox(&self) -> [u8; 32] { self.mailbox }
    pub fn tag(&self) -> [u8; 8] { self.tag }

    /// `from_host` separates the two directions, so a message cannot be reflected to its sender.
    pub fn seal(&self, from: Id, from_host: bool, e: &pb::Envelope) -> pb::Frame {
        let nonce: [u8; 12] = ids::random();
        let aad = [&[from_host as u8][..], &from].concat();
        let ct = ChaCha20Poly1305::new(&self.key.into()).encrypt(&nonce.into(), Payload { msg: &e.encode_to_vec(), aad: &aad }).expect("seal");
        pb::Frame { version: crate::VERSION, from_dev: from.to_vec(), endpoint: 0, session: self.tag.to_vec(), cipher: pb::Cipher::Invite as i32, ct: [&nonce[..], &ct].concat() }
    }
    pub fn open(&self, from_host: bool, f: &pb::Frame) -> Option<pb::Envelope> {
        if f.cipher != pb::Cipher::Invite as i32 || f.session != self.tag || f.ct.len() < 28 { return None }
        let aad = [&[from_host as u8][..], &f.from_dev].concat();
        let nonce: [u8; 12] = f.ct[..12].try_into().unwrap();
        let p = ChaCha20Poly1305::new(&self.key.into()).decrypt(&nonce.into(), Payload { msg: &f.ct[12..], aad: &aad }).ok()?;
        pb::Envelope::decode(p.as_slice()).ok()
    }
}

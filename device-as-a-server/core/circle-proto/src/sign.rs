//! Labelled signatures. The label is part of what is signed, so a signature made for one purpose is useless for another.
use crate::{ids, pb, Id};
use ed25519_dalek::{Signature, Signer, SigningKey, VerifyingKey};
use prost::Message;

pub const CERT: &str = "circle/1 cert";
pub const LOG: &str = "circle/1 log";
pub const OPEN: &str = "circle/1 open";
pub const HEAD: &str = "circle/1 head";
pub const ICE: &str = "circle/1 ice";
pub const JOIN: &str = "circle/1 join";
pub const WIPE: &str = "circle/1 wipe";

pub fn labelled(label: &str, data: &[u8]) -> Vec<u8> {
    [label.as_bytes(), &[0], data].concat()
}
pub fn sign(key: &SigningKey, label: &str, data: &[u8]) -> Vec<u8> {
    key.sign(&labelled(label, data)).to_bytes().to_vec()
}
pub fn verify(pk: &[u8], label: &str, data: &[u8], sig: &[u8]) -> bool {
    let (Some(pk), Ok(sig)) = (ids::key32(pk), Signature::from_slice(sig)) else { return false };
    VerifyingKey::from_bytes(&pk).is_ok_and(|k| k.verify_strict(&labelled(label, data), &sig).is_ok())
}
/// ECDSA over P-256 with SHA-256, from the phone's hardware. Accepts the 64-byte form and the DER form both systems produce.
pub fn verify_hw(pk: &[u8], message: &[u8], sig: &[u8]) -> bool {
    use p256::ecdsa::{signature::Verifier, Signature as S, VerifyingKey as K};
    let Ok(key) = K::from_sec1_bytes(pk) else { return false };
    let Some(sig) = hw_raw(sig).and_then(|r| S::from_slice(&r).ok()) else { return false };
    key.verify(message, &sig).is_ok()
}
/// Keystore and Secure Enclave return DER; tokens carry 64 raw bytes.
pub fn hw_raw(sig: &[u8]) -> Option<Vec<u8>> {
    use p256::ecdsa::Signature as S;
    if sig.len() == 64 { return Some(sig.to_vec()) }
    S::from_der(sig).ok().map(|s| s.to_bytes().to_vec())
}

/// A checked certificate: which keys belong to which phone, and to whom the phone belongs.
#[derive(Clone, Debug, PartialEq)]
pub struct Cert {
    pub user_id: Id,
    pub device_id: Id,
    pub user_pk: [u8; 32],
    pub sign_pk: [u8; 32],
    pub dh_pk: [u8; 32],
    pub hw_pk: Vec<u8>,
    pub platform: String,
    pub label: String,
    pub features: u64,
    pub signed: pb::SignedCert,
}

pub fn make_cert(user: &SigningKey, device: &SigningKey, dh_pk: [u8; 32], hw_pk: &[u8], platform: &str, label: &str, features: u64, now_ms: u64) -> pb::SignedCert {
    let half = half_cert(&user.verifying_key().to_bytes(), device, dh_pk, hw_pk, platform, label, features, now_ms);
    pb::SignedCert { user_sig: sign(user, CERT, &half.cert), ..half }
}
/// What a further phone of the same person sends to the first one, which adds the person's signature with `vouch`.
pub fn half_cert(user_pk: &[u8; 32], device: &SigningKey, dh_pk: [u8; 32], hw_pk: &[u8], platform: &str, label: &str, features: u64, now_ms: u64) -> pb::SignedCert {
    let cert = pb::DeviceCert {
        user_pk: user_pk.to_vec(), sign_pk: device.verifying_key().to_bytes().to_vec(),
        dh_pk: dh_pk.to_vec(), hw_pk: hw_pk.to_vec(), platform: platform.into(), label: label.into(), at_ms: now_ms, features,
    }.encode_to_vec();
    pb::SignedCert { user_sig: vec![], device_sig: sign(device, CERT, &cert), cert }
}
pub fn vouch(user: &SigningKey, half: &pb::SignedCert) -> Option<pb::SignedCert> {
    let whole = pb::SignedCert { user_sig: sign(user, CERT, &half.cert), ..half.clone() };
    check_cert(&whole).filter(|c| c.user_pk == user.verifying_key().to_bytes()).map(|c| c.signed)
}

pub fn check_cert(c: &pb::SignedCert) -> Option<Cert> {
    let d = pb::DeviceCert::decode(c.cert.as_slice()).ok()?;
    let (user_pk, sign_pk, dh_pk) = (ids::key32(&d.user_pk)?, ids::key32(&d.sign_pk)?, ids::key32(&d.dh_pk)?);
    let sane = d.hw_pk.len() == 65 && matches!(d.platform.as_str(), "android" | "ios") && d.label.chars().count() <= 60;
    if !sane || !verify(&user_pk, CERT, &c.cert, &c.user_sig) || !verify(&sign_pk, CERT, &c.cert, &c.device_sig) { return None }
    Some(Cert {
        user_id: ids::user_id(&user_pk), device_id: ids::device_id(&sign_pk), user_pk, sign_pk, dh_pk, hw_pk: d.hw_pk,
        platform: d.platform, label: d.label, features: d.features, signed: c.clone(),
    })
}

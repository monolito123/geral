//! Capability tokens: COSE_Sign1 around CWT-style claims, always in deterministic CBOR.
//! The phone being accessed signs every token and is the only one that checks it.
use crate::{ids, sign, Id};
use ciborium::Value;
use ed25519_dalek::{Signature, Signer, SigningKey, VerifyingKey};
use hmac::{Hmac, KeyInit, Mac};
use std::collections::BTreeMap;

const SCOPES: i64 = -65537;
const EPOCH: i64 = -65538;
const MODE: i64 = -65539;
const HWSIG: i64 = -65537;
/// `{ alg: Ed25519 }` = `{ 1: -19 }`
const PROTECTED: [u8; 3] = [0xa1, 0x01, 0x32];
pub const MAX_TOKEN: usize = 4096;
/// Accepted clock difference at the start of a token's life.
pub const SKEW_S: u64 = 120;
pub const CHALLENGE_S: u64 = 120;

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Limits {
    pub folders: Vec<Vec<u8>>,
    pub lan_only: bool,
    pub bytes_per_day: Option<u64>,
    pub minutes: Option<u32>,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Claims {
    pub issuer: Id,
    pub holder: Id,
    pub expires_s: u64,
    pub not_before_s: u64,
    pub grant_id: Id,
    pub holder_pk: [u8; 32],
    pub scopes: BTreeMap<String, Limits>,
    pub epoch: u64,
    pub trusted: bool,
}

/// Why a token was refused. The text goes to the audit log, never to the caller.
#[derive(Clone, Copy, Debug, PartialEq, Eq, thiserror::Error)]
pub enum Refused {
    #[error("too large")] TooLarge,
    #[error("format")] Format,
    #[error("not canonical")] NotCanonical,
    #[error("signature")] Signature,
    #[error("audience")] Audience,
    #[error("holder")] Holder,
    #[error("expired")] Expired,
    #[error("revoked")] Revoked,
    #[error("scope")] Scope,
    #[error("hardware signature")] Hardware,
    #[error("challenge")] Challenge,
    #[error("proof")] Proof,
    #[error("used")] Used,
    #[error("code")] Code,
}

fn int(n: i64) -> Value { Value::Integer(n.into()) }
fn cbor(v: &Value) -> Vec<u8> {
    let mut b = vec![];
    ciborium::into_writer(v, &mut b).expect("a Vec never runs out of room");
    b
}
/// Sorts every map by its encoded keys, so equal content always gives equal bytes.
fn canonical(v: Value) -> Value {
    match v {
        Value::Map(m) => {
            let mut m: Vec<_> = m.into_iter().map(|(k, v)| (canonical(k), canonical(v))).collect();
            m.sort_by_key(|(k, _)| cbor(k));
            Value::Map(m)
        }
        Value::Array(a) => Value::Array(a.into_iter().map(canonical).collect()),
        Value::Tag(t, v) => Value::Tag(t, Box::new(canonical(*v))),
        v => v,
    }
}
fn parse(b: &[u8]) -> Result<Value, Refused> {
    let mut rest = b;
    let v: Value = ciborium::from_reader(&mut rest).map_err(|_| Refused::Format)?;
    if !rest.is_empty() { return Err(Refused::Format) }
    if cbor(&canonical(v.clone())) != b { return Err(Refused::NotCanonical) }
    Ok(v)
}
fn sig_input(payload: &[u8]) -> Vec<u8> {
    cbor(&Value::Array(vec![Value::Text("Signature1".into()), Value::Bytes(PROTECTED.into()), Value::Bytes(vec![]), Value::Bytes(payload.into())]))
}

impl Limits {
    fn to_value(&self) -> Value {
        let mut m = vec![];
        if !self.folders.is_empty() { m.push((int(1), Value::Array(self.folders.iter().cloned().map(Value::Bytes).collect()))) }
        if self.lan_only { m.push((int(2), Value::Bool(true))) }
        if let Some(n) = self.bytes_per_day { m.push((int(3), Value::Integer(n.into()))) }
        if let Some(n) = self.minutes { m.push((int(4), Value::Integer(n.into()))) }
        Value::Map(m)
    }
    fn from_value(v: Value) -> Option<Self> {
        let mut l = Self::default();
        for (k, v) in v.into_map().ok()? {
            match (i64::try_from(k.into_integer().ok()?).ok()?, v) {
                (1, Value::Array(a)) if !a.is_empty() => l.folders = a.into_iter().map(|f| f.into_bytes().ok()).collect::<Option<_>>()?,
                (2, Value::Bool(b)) => l.lan_only = b,
                (3, Value::Integer(n)) => l.bytes_per_day = Some(n.try_into().ok()?),
                (4, Value::Integer(n)) => l.minutes = Some(n.try_into().ok()?),
                _ => return None,
            }
        }
        Some(l)
    }
}

impl Claims {
    /// The bytes that get signed. The hardware key signs `signing_input(&payload())` as well.
    pub fn payload(&self) -> Vec<u8> {
        let okp = Value::Map(vec![(int(1), int(1)), (int(-1), int(6)), (int(-2), Value::Bytes(self.holder_pk.into()))]);
        cbor(&canonical(Value::Map(vec![
            (int(1), Value::Bytes(self.issuer.into())), (int(2), Value::Bytes(self.holder.into())), (int(3), Value::Bytes(self.issuer.into())),
            (int(4), Value::Integer(self.expires_s.into())), (int(5), Value::Integer(self.not_before_s.into())),
            (int(7), Value::Bytes(self.grant_id.into())), (int(8), Value::Map(vec![(int(1), okp)])),
            (int(SCOPES), Value::Map(self.scopes.iter().map(|(s, l)| (Value::Text(s.clone()), l.to_value())).collect())),
            (int(EPOCH), Value::Integer(self.epoch.into())), (int(MODE), int(self.trusted as i64)),
        ])))
    }

    fn parse(payload: &[u8]) -> Result<Self, Refused> {
        let mut m = BTreeMap::new();
        for (k, v) in parse(payload)?.into_map().map_err(|_| Refused::Format)? {
            m.insert(i64::try_from(k.into_integer().map_err(|_| Refused::Format)?).map_err(|_| Refused::Format)?, v);
        }
        let f = || -> Option<Self> {
            let mut m = m;
            if m.len() != 10 { return None }
            let mut take = |k: i64| m.remove(&k);
            let bytes = |v: Option<Value>| v?.into_bytes().ok();
            let uint = |v: Option<Value>| u64::try_from(v?.into_integer().ok()?).ok();
            let issuer = ids::id(&bytes(take(1))?)?;
            let holder = ids::id(&bytes(take(2))?)?;
            if ids::id(&bytes(take(3))?)? != issuer { return None }
            let (expires_s, not_before_s) = (uint(take(4))?, uint(take(5))?);
            let grant_id = ids::id(&bytes(take(7))?)?;
            let cnf = take(8)?.into_map().ok()?;
            let [(one, okp)] = <[_; 1]>::try_from(cnf).ok()?;
            let okp = okp.into_map().ok()?;
            let [(a, kty), (b, crv), (c, x)] = <[_; 3]>::try_from(okp).ok()?;
            if (one, a, kty, b, crv, c) != (int(1), int(1), int(1), int(-1), int(6), int(-2)) { return None }
            let holder_pk = ids::key32(&x.into_bytes().ok()?)?;
            let scopes: BTreeMap<_, _> = take(SCOPES)?.into_map().ok()?.into_iter()
                .map(|(s, l)| Some((s.into_text().ok()?, Limits::from_value(l)?))).collect::<Option<_>>()?;
            let epoch = uint(take(EPOCH))?;
            let trusted = match uint(take(MODE))? { 0 => false, 1 => true, _ => return None };
            (!scopes.is_empty()).then_some(Self { issuer, holder, expires_s, not_before_s, grant_id, holder_pk, scopes, epoch, trusted })
        };
        f().ok_or(Refused::Format)
    }

    pub fn hash(token: &[u8]) -> [u8; 32] { ids::sha256(&[token]) }
}

/// What the phone's hardware key must sign for a standing grant with sensitive scopes.
pub fn signing_input(c: &Claims) -> Vec<u8> { sig_input(&c.payload()) }

/// `hw_sig`: 64 bytes or DER, from the P-256 key that biometrics release.
pub fn issue(device: &SigningKey, c: &Claims, hw_sig: Option<&[u8]>) -> Option<Vec<u8>> {
    let payload = c.payload();
    let sig = device.sign(&sig_input(&payload)).to_bytes();
    let unprotected = match hw_sig { Some(s) => vec![(int(HWSIG), Value::Bytes(sign::hw_raw(s)?))], None => vec![] };
    Some(cbor(&Value::Tag(18, Box::new(Value::Array(vec![Value::Bytes(PROTECTED.into()), Value::Map(unprotected), Value::Bytes(payload), Value::Bytes(sig.into())])))))
}

/// The holder reads its own token to show what it may do. This proves nothing about validity.
pub fn peek(token: &[u8]) -> Result<Claims, Refused> { Ok(open(token)?.1) }

type Opened = (Option<Vec<u8>>, Claims, Vec<u8>, Vec<u8>);
fn open(token: &[u8]) -> Result<Opened, Refused> {
    if token.len() > MAX_TOKEN { return Err(Refused::TooLarge) }
    let Value::Tag(18, inner) = parse(token)? else { return Err(Refused::Format) };
    let [prot, un, payload, sig] = <[Value; 4]>::try_from(inner.into_array().map_err(|_| Refused::Format)?).map_err(|_| Refused::Format)?;
    let (Value::Bytes(prot), Value::Map(un), Value::Bytes(payload), Value::Bytes(sig)) = (prot, un, payload, sig) else { return Err(Refused::Format) };
    if prot != PROTECTED || sig.len() != 64 { return Err(Refused::Format) }
    let hw = match <[_; 1]>::try_from(un) {
        Ok([(k, Value::Bytes(b))]) if k == int(HWSIG) && b.len() == 64 => Some(b),
        Err(v) if v.is_empty() => None,
        _ => return Err(Refused::Format),
    };
    let claims = Claims::parse(&payload)?;
    Ok((hw, claims, payload, sig))
}

/// Everything the target knows when a token arrives.
pub struct Judge<'a> {
    pub my_sign_pk: &'a [u8; 32],
    pub my_hw_pk: &'a [u8],
    pub peer_pk: &'a [u8; 32],
    pub now_s: u64,
    pub epoch: u64,
    pub wanted: &'a [String],
    pub enabled: &'a dyn Fn(&str) -> bool,
    pub tier: &'a dyn Fn(&str) -> u8,
    pub revoked: &'a dyn Fn(&Id) -> bool,
}

impl Judge<'_> {
    /// Checks 1 to 7 of the specification, in that order. The first failure ends it.
    pub fn check(&self, token: &[u8]) -> Result<Claims, Refused> {
        let need = |ok: bool, why| if ok { Ok(()) } else { Err(why) };
        let (hw, c, payload, sig) = open(token)?;
        let m = sig_input(&payload);
        let sig = Signature::from_slice(&sig).map_err(|_| Refused::Signature)?;
        VerifyingKey::from_bytes(self.my_sign_pk).ok().and_then(|k| k.verify_strict(&m, &sig).ok()).ok_or(Refused::Signature)?;
        need(c.issuer == ids::device_id(self.my_sign_pk), Refused::Audience)?;
        need(c.holder_pk == *self.peer_pk && c.holder == ids::device_id(self.peer_pk), Refused::Holder)?;
        need(self.now_s + SKEW_S >= c.not_before_s && self.now_s < c.expires_s, Refused::Expired)?;
        need(c.epoch == self.epoch && !(self.revoked)(&c.grant_id), Refused::Revoked)?;
        need(!self.wanted.is_empty() && self.wanted.iter().all(|s| c.scopes.contains_key(s) && (self.enabled)(s)), Refused::Scope)?;
        if c.trusted && c.scopes.keys().any(|s| (self.tier)(s) >= 2) {
            need(hw.is_some_and(|s| sign::verify_hw(self.my_hw_pk, &m, &s)), Refused::Hardware)?;
        }
        Ok(c)
    }
}

/// Ties one use of a token to one challenge, one session and one connection.
#[derive(Clone, Copy)]
pub struct Opening<'a> { pub token: &'a [u8], pub challenge: &'a [u8; 32], pub session_id: &'a Id, pub binding: &'a [u8; 32] }

impl Opening<'_> {
    fn transcript(&self) -> Vec<u8> { [&Claims::hash(self.token)[..], self.challenge, self.session_id, self.binding].concat() }
    pub fn prove(&self, holder: &SigningKey) -> Vec<u8> { sign::sign(holder, sign::OPEN, &self.transcript()) }
    pub fn check_proof(&self, peer_pk: &[u8; 32], proof: &[u8]) -> Result<(), Refused> {
        if sign::verify(peer_pk, sign::OPEN, &self.transcript(), proof) { Ok(()) } else { Err(Refused::Proof) }
    }
    fn mac(&self, code: &str) -> Hmac<sha2::Sha256> {
        Hmac::<sha2::Sha256>::new_from_slice(code.as_bytes()).expect("any length").chain_update(sign::labelled(sign::OPEN, &self.transcript()))
    }
    pub fn code_mac(&self, code: &str) -> Vec<u8> { self.mac(code).finalize().into_bytes().to_vec() }
    pub fn check_code(&self, code: &str, mac: &[u8]) -> Result<(), Refused> { self.mac(code).verify_slice(mac).map_err(|_| Refused::Code) }
}

/// WebRTC sessions are bound to both DTLS certificates.
pub fn dtls_binding(target_fp: &[u8; 32], helper_fp: &[u8; 32]) -> [u8; 32] { ids::sha256(&[b"circle/1 dtls\0", target_fp, helper_fp]) }

/// The first `a=fingerprint:sha-256` line of an SDP.
pub fn fingerprint(sdp: &str) -> Option<[u8; 32]> {
    let line = sdp.lines().find_map(|l| l.trim().strip_prefix("a=fingerprint:"))?;
    let (alg, hex) = line.split_once(' ')?;
    if !alg.eq_ignore_ascii_case("sha-256") { return None }
    hex::decode(hex.trim().replace(':', "")).ok()?.try_into().ok()
}

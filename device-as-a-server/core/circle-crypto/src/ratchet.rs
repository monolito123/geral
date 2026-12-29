//! Double Ratchet between two phones and Megolm for one phone's broadcasts, from vodozemac.
//! State goes in and out as bytes, so the store can commit it together with the message it belongs to.
use crate::CryptoError;
use base64::{engine::general_purpose::STANDARD_NO_PAD as B64, Engine};
use circle_proto::pb::Cipher;
use serde::{de::DeserializeOwned, Serialize};
use vodozemac::{megolm, olm, Curve25519PublicKey};

fn save<T: Serialize>(p: T) -> Vec<u8> { serde_json::to_vec(&p).expect("key state always serialises") }
fn load<T: DeserializeOwned>(b: &[u8]) -> Result<T, CryptoError> { serde_json::from_slice(b).map_err(|_| CryptoError::State) }
fn short_id(id: String) -> Vec<u8> { B64.decode(id.trim_end_matches('=')).ok().filter(|b| b.len() >= 8).map(|b| b[..8].to_vec()).unwrap_or_else(|| id.into_bytes()[..8].to_vec()) }

/// The ratchet identity of one app process, with its unused one-time keys.
pub struct Account(olm::Account);
impl Default for Account { fn default() -> Self { Self::new() } }
impl Account {
    pub fn new() -> Self { Self(olm::Account::new()) }
    pub fn load(b: &[u8]) -> Result<Self, CryptoError> { Ok(Self(olm::Account::from_pickle(load(b)?))) }
    pub fn save(&self) -> Vec<u8> { save(self.0.pickle()) }
    pub fn dh_pk(&self) -> [u8; 32] { self.0.curve25519_key().to_bytes() }
    /// Fresh keys for one peer. Each peer gets its own batch, so nobody can use up another's.
    pub fn one_time_keys(&mut self, n: usize) -> Vec<Vec<u8>> {
        self.0.generate_one_time_keys(n);
        let keys = self.0.one_time_keys().values().map(|k| k.to_bytes().to_vec()).collect();
        self.0.mark_keys_as_published();
        keys
    }
    /// Used when no one-time key is left, and for a first message from afar.
    pub fn new_fallback(&mut self) -> Vec<u8> {
        self.0.generate_fallback_key();
        let k = self.0.fallback_key().values().next().map(|k| k.to_bytes().to_vec()).unwrap_or_default();
        self.0.mark_keys_as_published();
        k
    }
}

/// One Double Ratchet session.
pub struct Pair(olm::Session);
impl Pair {
    pub fn load(b: &[u8]) -> Result<Self, CryptoError> { Ok(Self(olm::Session::from_pickle(load(b)?))) }
    pub fn save(&self) -> Vec<u8> { save(self.0.pickle()) }
    pub fn id(&self) -> Vec<u8> { short_id(self.0.session_id()) }
    pub fn start(me: &Account, their_dh: &[u8], their_key: &[u8]) -> Result<Self, CryptoError> {
        let k = |b: &[u8]| Curve25519PublicKey::from_slice(b).map_err(|_| CryptoError::Key);
        me.0.create_outbound_session(olm::SessionConfig::version_2(), k(their_dh)?, k(their_key)?).map(Self).map_err(|_| CryptoError::Key)
    }
    /// The first message of a session the other side started. Uses up a one-time key of `me`.
    pub fn accept(me: &mut Account, their_dh: &[u8], ct: &[u8]) -> Result<(Self, Vec<u8>), CryptoError> {
        let olm::OlmMessage::PreKey(m) = olm::OlmMessage::from_parts(0, ct).map_err(|_| CryptoError::Open)? else { return Err(CryptoError::Open) };
        let their = Curve25519PublicKey::from_slice(their_dh).map_err(|_| CryptoError::Key)?;
        let r = me.0.create_inbound_session(olm::SessionConfig::version_2(), their, &m).map_err(|_| CryptoError::Open)?;
        Ok((Self(r.session), r.plaintext))
    }
    pub fn seal(&mut self, plain: &[u8]) -> Result<(Cipher, Vec<u8>), CryptoError> {
        let (kind, ct) = self.0.encrypt(plain).map_err(|_| CryptoError::State)?.to_parts();
        Ok((if kind == 0 { Cipher::OlmPrekey } else { Cipher::Olm }, ct))
    }
    pub fn open(&mut self, cipher: Cipher, ct: &[u8]) -> Result<Vec<u8>, CryptoError> {
        let kind = match cipher { Cipher::OlmPrekey => 0, Cipher::Olm => 1, _ => return Err(CryptoError::Open) };
        self.0.decrypt(&olm::OlmMessage::from_parts(kind, ct).map_err(|_| CryptoError::Open)?).map_err(|_| CryptoError::Open)
    }
}

/// The sending half of a broadcast session. Replaced after a day, 100 messages or a membership change.
pub struct GroupOut(megolm::GroupSession);
impl Default for GroupOut { fn default() -> Self { Self::new() } }
impl GroupOut {
    pub fn new() -> Self { Self(megolm::GroupSession::new(megolm::SessionConfig::version_2())) }
    pub fn load(b: &[u8]) -> Result<Self, CryptoError> { Ok(Self(megolm::GroupSession::from_pickle(load(b)?))) }
    pub fn save(&self) -> Vec<u8> { save(self.0.pickle()) }
    pub fn id(&self) -> Vec<u8> { short_id(self.0.session_id()) }
    /// Opens messages from now on, not earlier ones.
    pub fn key(&self) -> Vec<u8> { self.0.session_key().to_bytes() }
    pub fn messages(&self) -> u32 { self.0.message_index() }
    pub fn seal(&mut self, plain: &[u8]) -> Vec<u8> { self.0.encrypt(plain).to_bytes() }
}
pub struct GroupIn(megolm::InboundGroupSession);
impl GroupIn {
    pub fn new(key: &[u8]) -> Result<Self, CryptoError> {
        let k = megolm::SessionKey::from_bytes(key).map_err(|_| CryptoError::Key)?;
        Ok(Self(megolm::InboundGroupSession::new(&k, megolm::SessionConfig::version_2())))
    }
    pub fn load(b: &[u8]) -> Result<Self, CryptoError> { Ok(Self(megolm::InboundGroupSession::from_pickle(load(b)?))) }
    pub fn save(&self) -> Vec<u8> { save(self.0.pickle()) }
    pub fn id(&self) -> Vec<u8> { short_id(self.0.session_id()) }
    pub fn open(&mut self, ct: &[u8]) -> Result<Vec<u8>, CryptoError> {
        let m = megolm::MegolmMessage::from_bytes(ct).map_err(|_| CryptoError::Open)?;
        self.0.decrypt(&m).map(|d| d.plaintext).map_err(|_| CryptoError::Open)
    }
}

//! Everything that encrypts. Keys live in the encrypted store; this crate turns them into sealed bytes and back.
pub mod derive;
pub mod handle;
pub mod ratchet;
pub mod relaybox;
pub mod support;

pub use nostr;

#[derive(Debug, thiserror::Error)]
pub enum CryptoError {
    #[error("stored key state is damaged")] State,
    #[error("message cannot be opened")] Open,
    #[error("key is malformed")] Key,
}

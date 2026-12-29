//! Everything that touches a socket. Nothing here knows what a message means.
pub mod ble;
pub mod dial;
pub mod gateway;
pub mod http;
pub mod link;
pub mod relay;
pub mod telegram;

#[derive(Debug, thiserror::Error)]
pub enum NetError {
    #[error("cannot reach {0}")] Unreachable(String),
    #[error("not an address this app may use")] Address,
    #[error("the other side is not who it should be")] WrongPeer,
    #[error("connection closed")] Closed,
    #[error("too large")] TooLarge,
    #[error("refused: {0}")] Refused(String),
    #[error("{0}")] Io(#[from] std::io::Error),
}
pub type Result<T> = std::result::Result<T, NetError>;

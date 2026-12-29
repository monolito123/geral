//! The app logic: what a phone does with every message, reading and tap. The phone's own code draws the screens and
//! talks to the operating system through the `Host` trait; every decision is made here, once for both systems.
uniffi::setup_scaffolding!("circle");

mod api;
mod consent;
mod device;
mod files;
mod later;
mod links;
mod node;
mod people;
mod places;
mod position;
mod recv;
mod rtc;
mod safety;
mod sessions;
mod share;
mod support;
mod send;

pub use api::*;
pub use links::Found;
pub use node::{Mode, Node};
pub use people::*;
pub use places::*;
pub use position::*;
pub use consent::*;
pub use device::{RemoteDiagnosis, WipeOrder};
pub use files::{FileItem, FileQuery, FolderKind, OutFile, RemoteFile, RemotePage, SharedFolder, TransferInfo, TransferState};
pub use rtc::RtcState;
pub use safety::*;
pub use sessions::{PastSession, SessionInfo, SessionPhase};
pub use share::*;
pub use support::SupportCode;

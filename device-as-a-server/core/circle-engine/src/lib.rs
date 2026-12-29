//! What the readings of the phone mean: position, movement, arrivals, trips, driving, crashes, emergencies.
//! Everything here is plain calculation. The time is always passed in, so a year can be tested in a second.
pub mod battery;
pub mod crash;
pub mod drive;
pub mod engine;
pub mod fence;
pub mod filter;
pub mod geo;
pub mod journey;
pub mod motion;
pub mod redact;
pub mod sos;
pub mod wifi;

pub use engine::{Context, Engine, Event, Fix, Place};
pub use motion::{Activity, Plan};
pub type Id = [u8; 16];

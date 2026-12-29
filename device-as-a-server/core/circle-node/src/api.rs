//! What crosses the boundary between the core and the phone. Ids cross as lowercase hex text, times as Unix
//! milliseconds, because both Kotlin and Swift compare and sort those without help.
use circle_proto::Id;
use circle_store::StoreError;

pub(crate) type Res<T> = Result<T, Fail>;

#[derive(uniffi::Error, thiserror::Error, Debug, Clone, PartialEq)]
pub enum Fail {
    #[error("not found: {what}")] NotFound { what: String },
    #[error("not allowed: {why}")] NotAllowed { why: String },
    #[error("wrong input: {what}")] Input { what: String },
    #[error("no connection")] Offline,
    #[error("no answer")] Timeout,
    #[error("refused: {why}")] Refused { why: String },
    #[error("storage: {why}")] Storage { why: String },
}
impl From<StoreError> for Fail {
    fn from(e: StoreError) -> Self { match e { StoreError::NotFound(w) => Fail::NotFound { what: w.into() }, e => Fail::Storage { why: e.to_string() } } }
}
impl From<circle_crypto::CryptoError> for Fail { fn from(e: circle_crypto::CryptoError) -> Self { StoreError::from(e).into() } }
impl From<circle_proto::log::LogError> for Fail { fn from(e: circle_proto::log::LogError) -> Self { denied(e) } }
impl From<HostError> for Fail { fn from(e: HostError) -> Self { let HostError::Failed { why } = e; Fail::Refused { why } } }
pub(crate) fn missing(what: &str) -> Fail { Fail::NotFound { what: what.into() } }
pub(crate) fn denied(why: impl ToString) -> Fail { Fail::NotAllowed { why: why.to_string() } }
pub(crate) fn input(what: &str) -> Fail { Fail::Input { what: what.into() } }

pub(crate) fn hex(b: &[u8]) -> String { hex::encode(b) }
pub(crate) fn id(s: &str) -> Res<Id> { hex::decode(s).ok().and_then(|b| b.try_into().ok()).ok_or(input("id")) }

/// Something the phone could not do, with the reason in words for the log.
#[derive(uniffi::Error, thiserror::Error, Debug, Clone)]
pub enum HostError { #[error("{why}")] Failed { why: String } }
impl From<uniffi::UnexpectedUniFFICallbackError> for HostError { fn from(e: uniffi::UnexpectedUniFFICallbackError) -> Self { Self::Failed { why: e.reason } } }

#[derive(uniffi::Record, Clone, Debug, Default)]
pub struct Config {
    /// Folder that only this app can read.
    pub dir: String,
    /// 32 bytes, opened by the phone's hardware key just before.
    pub db_key: Vec<u8>,
    /// `android` or `ios`
    pub platform: String,
    pub app_version: String,
    pub os_version: String,
    /// Address of the push gateway, empty for none.
    pub gateway: String,
    /// Suggested for new circles.
    pub relays: Vec<String>,
    pub stun: Vec<String>,
    /// Empty: the real one.
    pub telegram_api: String,
    /// Allows unencrypted addresses. For tests only.
    pub plain: bool,
}

/// The phone's own P-256 key, which never leaves its chip.
#[derive(uniffi::Record, Clone, Debug)]
pub struct HardwareKey { pub public_key: Vec<u8>, pub alias: String, /** `strongbox`, `tee`, `secure_enclave` or `software` */ pub level: String }

#[derive(uniffi::Enum, Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Net { #[default] Offline, Wifi, Mobile2g, Mobile3g, Mobile4g, Mobile5g, Wired }

/// What a screen shows may be out of date.
#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum What { People, Positions, Places, Trips, Safety, Access, Sessions, Files, Transfers, Clips, Settings }

#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq)]
pub enum Level { Quiet, Normal, Urgent, Critical }

/// The app turns these into sentences in the owner's language.
#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq)]
pub enum NoticeKind {
    Joined, JoinFailed, NewPhone, Left, YouAreOut, SharingChanged,
    Arrived, Departed, WatchedByRule,
    LocationOff, GpsOff, PreciseOff, NotificationsOff,
    SosOpen, SosAnswer, SosClosed, SosNoAnswer, CrashSuspected, CheckIn, CheckInAsked,
    EscortStarted, EscortArrived, EscortDue, EscortOverdue, EscortCancelled,
    ClipArrived, LinkArrived, SettingChanged, Rang, Locked, WipeAsked,
    FileOffered, FileArrived, FileSent, FileFailed,
    AccessGranted, AccessEnded, AccessExpires, SessionRefused, SessionEnded, FirstUse, NightUse, BulkCopy, WrongCode, WeeklySummary, AuditBroken, /** someone else still receives this phone's notifications */ StillMirrored,
}

/// One notification. `key` replaces an older one with the same key; `gone` removes it.
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct Notice {
    pub key: String, pub kind: NoticeKind, pub level: Level, pub gone: bool,
    /// Name of the person it is about, and whether their safety number has been compared.
    pub who: String, pub verified: bool,
    pub user: String, pub device: String, pub circle: String,
    /// Name of a place, file, scope or setting.
    pub what: String,
    /// Words written by a person.
    pub text: String,
    pub reference: String, pub number: i64, pub at_ms: i64,
}
impl Notice {
    pub(crate) fn new(kind: NoticeKind, level: Level, key: String, at: u64) -> Self {
        Self { key, kind, level, gone: false, who: String::new(), verified: false, user: String::new(), device: String::new(), circle: String::new(), what: String::new(), text: String::new(), reference: String::new(), number: 0, at_ms: at as i64 }
    }
}

/// How the phone should follow its own position from now on.
#[derive(uniffi::Record, Clone, Debug, PartialEq, Default)]
pub struct Tracking {
    /// 0: receiver off; fences, motion and Wi-Fi keep watch.
    pub sample_ms: i64,
    pub precise: bool,
    /// Someone watches live, or an SOS is open: keep a foreground service.
    pub live: bool, pub sos: bool,
    /// High-rate motion sensors for crash detection.
    pub motion: bool,
    /// Circles for the operating system to watch: the nearest places, enlarged, and one around the phone.
    pub fences: Vec<OsFence>,
}
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct OsFence { pub key: String, pub lat: f64, pub lon: f64, pub radius_m: f64 }

#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct LanAdvert { pub service: String, pub name: String, pub port: i32, /** TXT record: key and value */ pub txt: std::collections::HashMap<String, Vec<u8>> }

#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Media { Screen, Camera, Listen, Voice }
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct IceServer { pub urls: Vec<String>, pub username: String, pub credential: String }
/// Orders to the WebRTC library inside the app.
#[derive(uniffi::Enum, Clone, Debug, PartialEq)]
pub enum Rtc {
    /// Make a connection, open the fixed channels, prepare `send` and `receive`, and report the offer.
    Offer { servers: Vec<IceServer>, relay_only: bool, send: Vec<Media>, receive: Vec<Media>, restart: bool },
    /// The same, starting from the other side's offer.
    Answer { sdp: String, servers: Vec<IceServer>, relay_only: bool, send: Vec<Media>, receive: Vec<Media> },
    Accept { sdp: String },
    Candidate { candidate: String },
    Send { channel: i32, data: Vec<u8> },
    Close,
}

/// A question only the owner can answer.
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct Ask {
    pub session: String, pub user: String, pub who: String, pub verified: bool, /** from outside the circle */ pub guest: bool,
    pub phone: String, pub scopes: Vec<String>, pub reason: String,
    /// A standing permission exists; only the tap is missing. Otherwise a code appears after Allow.
    pub standing: bool, pub minutes: i32,
}

#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq)]
pub enum Setting { Wifi, Bluetooth, Brightness, Volume, BatterySaver, Location, AppPermissions }
#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq)]
pub enum Outcome { Done, PanelShown, NotPossible, Refused }

/// A mirrored notification from another phone. Shown, never stored.
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct Mirrored { pub key: String, pub device: String, pub phone: String, pub app: String, pub title: String, pub text: String, pub at_ms: i64, pub actions: Vec<String>, pub can_reply: bool, pub removed: bool, pub icon: Vec<u8> }

/// Everything the core wants shown or done.
#[derive(uniffi::Enum, Clone, Debug, PartialEq)]
pub enum Event {
    Changed { what: What },
    Notify { notice: Notice },
    Track { tracking: Tracking },
    /// Ask the system for an exact wake-up; 0 cancels it. Then call `wake`.
    WakeAt { at_ms: i64 },
    /// Offer this service in the local network and look for others; None stops both.
    Advertise { advert: Option<LanAdvert> },
    /// Names of those who watch the live position.
    Watched { by: Vec<String> },
    Mirror { notif: Mirrored },
    /// Put this on the clipboard: it was copied on the owner's other phone.
    Paste { clip: crate::share::ClipInfo },
    Ring { on: bool, seconds: i32, flash: bool, by: String },
    Lock { message: String, by: String },
    /// Destroy the hardware key first, then the files.
    Wipe,
    Ask { ask: Ask },
    /// The owner reads this code to the helper.
    ShowCode { session: String, code: String },
    /// The helper must type the code.
    NeedCode { session: String },
    SessionStart { session: String, device: String, viewed: bool, media: Vec<Media>, scopes: Vec<String>, until_ms: i64 },
    SessionStop { session: String, reason: String },
    Rtc { session: String, step: Rtc },
    /// A decoded message of an open session: touches, strokes, media controls.
    Input { session: String, seq: i32, t_ms: i32, input: Input },
    Draw { session: String, stroke: Stroke },
    Control { session: String, what: MediaWish, value: i32 },
    /// Sealed bytes for nearby phones over Bluetooth.
    Beacon { to_tag: Vec<u8>, frame: Vec<u8> },
}
#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq)]
pub enum MediaWish { FlipCamera, Torch, Mute, Pause, MaxKbps, MaxFps }
#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq)]
pub enum Phase { Down, Move, Up, Cancel }
/// 0 to 65535 across the shared picture.
#[derive(uniffi::Record, Clone, Copy, Debug, PartialEq)]
pub struct Finger { pub id: i32, pub x: i32, pub y: i32 }
#[derive(uniffi::Enum, Clone, Debug, PartialEq)]
pub enum Input { Touch { phase: Phase, fingers: Vec<Finger>, frame_id: i32 }, Nav { key: i32 }, Text { text: String }, Key { code: i32 } }
#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq)]
pub enum Shape { Freehand, Arrow, Box, TapHere }
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct Stroke { pub shape: Shape, pub xy: Vec<i32>, pub color: i64, pub lives_ms: i32, pub frame_id: i32, pub clear: bool }

#[derive(uniffi::Record, Clone, Debug, Default, PartialEq)]
pub struct AppInfo { pub package: String, pub label: String, pub version: String, pub bytes: i64 }
#[derive(uniffi::Record, Clone, Debug, Default, PartialEq)]
pub struct Diagnosis { pub disk_free: i64, pub disk_total: i64, pub ram_free: i64, pub ram_total: i64, pub os: String, pub model: String, pub net: String, pub uptime_h: i32 }
#[derive(uniffi::Record, Clone, Debug, Default, PartialEq)]
pub struct Sms { pub id: i64, pub address: String, pub body: String, pub at_ms: i64, pub sent: bool }
#[derive(uniffi::Enum, Clone, Debug, PartialEq)]
pub enum FileChange { Rename { name: String }, Delete, NewFolder { name: String } }

/// Services only the phone can provide. The core calls them from its own threads and never while holding a lock.
#[uniffi::export(foreign)]
pub trait Host: Send + Sync {
    /// Seals and opens small secrets with the phone's hardware key.
    fn wrap(&self, plain: Vec<u8>) -> Result<Vec<u8>, HostError>;
    fn unwrap(&self, sealed: Vec<u8>) -> Result<Vec<u8>, HostError>;
    /// Must return at once.
    fn event(&self, event: Event);
    /// A file descriptor that belongs to the core from then on.
    fn open_file(&self, os_ref: String, write: bool) -> Result<i32, HostError>;
    /// A new hidden file for something that is about to arrive, in one of the shared folders (`root`) or, if that is
    /// empty, where received files go. `folder` is a path below it. Returns the reference.
    fn new_file(&self, name: String, mime: String, root: String, folder: String) -> Result<String, HostError>;
    /// Makes a received file visible, or throws it away. Returns the final reference.
    fn finish_file(&self, os_ref: String, keep: bool) -> Result<String, HostError>;
    /// May ask the owner on the screen before it returns. A new folder is made inside `os_ref`; returns the new reference.
    fn change_file(&self, os_ref: String, change: FileChange) -> Result<String, HostError>;
    fn thumbnail(&self, os_ref: String, mime: String, edge_px: i32) -> Result<Vec<u8>, HostError>;
    /// A two-second piece of a video in a size the viewer can play.
    fn preview(&self, os_ref: String, from_ms: i64, edge_px: i32, max_kbps: i32) -> Result<Vec<u8>, HostError>;
    fn apps(&self) -> Vec<AppInfo>;
    fn diagnose(&self) -> Diagnosis;
    fn change_setting(&self, setting: Setting, value: i32) -> Outcome;
    fn sms_page(&self, before_ms: i64, limit: i32) -> Result<Vec<Sms>, HostError>;
    fn sms_send(&self, address: String, body: String, sim_slot: i32) -> Result<(), HostError>;
    /// Answers or dismisses one of this phone's own notifications.
    fn notif_action(&self, key: String, action: i32, reply: String, dismiss: bool);
}

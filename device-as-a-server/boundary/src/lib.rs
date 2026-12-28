//! The whole surface between the Rust core and the native apps. Bodies here are stand-ins that
//! prove the shape of the boundary: callbacks in both directions, async, records, enums, errors.
use std::sync::{Arc, Mutex};
uniffi::setup_scaffolding!();

// ------------------------------------------------------- implemented in Kotlin and in Swift
/// Services only the phone can provide. The core calls them and never touches an OS API itself.
#[uniffi::export(foreign)]
#[async_trait::async_trait]
pub trait Platform: Send + Sync {
    /// Keystore or Secure Enclave opens a wrapped key. The hardware key stays in the chip.
    fn unwrap_key(&self, wrapped: Vec<u8>) -> Result<Vec<u8>, PlatformError>;
    /// Shows the biometric prompt and returns a P-256 signature.
    async fn co_sign(&self, reason: String, message: Vec<u8>) -> Result<Vec<u8>, PlatformError>;
    /// The owner's tap. A tier 3 session cannot start without `Decision::Allow`.
    async fn ask_owner(&self, request: ConsentRequest) -> Decision;
    /// Shows, updates or (with None) removes the session banner and its STOP ALL button.
    fn show_banner(&self, banner: Option<SessionBanner>);
    /// Starts or stops the location service or session and sets its sampling.
    fn set_tracking(&self, mode: TrackingMode);
    /// Local alarm for escorts and heartbeats.
    fn wake_me_at(&self, at_ms: u64);
    /// MediaStore, folder or PhotoKit item as a file descriptor the core then owns.
    async fn open_file(&self, handle: Vec<u8>) -> Result<i32, PlatformError>;
}

// ------------------------------------------------------- implemented once, in Rust
#[derive(uniffi::Object)]
pub struct Core { platform: Arc<dyn Platform>, live: Mutex<u32> }

#[uniffi::export(async_runtime = "tokio")]
impl Core {
    #[uniffi::constructor]
    pub async fn open(dir: String, wrapped_db_key: Vec<u8>, platform: Arc<dyn Platform>) -> Result<Arc<Self>, CoreError> {
        let key = platform.unwrap_key(wrapped_db_key).map_err(|_| CoreError::Locked)?;
        if dir.is_empty() || key.len() != 32 { return Err(CoreError::Storage { detail: "key".into() }); }
        Ok(Arc::new(Self { platform, live: Mutex::new(0) }))
    }

    // Events from the operating system
    pub fn on_fix(&self, fix: Fix) {
        self.platform.set_tracking(if fix.speed_cms > 500 { TrackingMode::Driving } else { TrackingMode::Moving });
    }
    pub fn on_network(&self, link: Link) { let _ = link; }
    /// Must finish inside `budget_ms`: 30 s in an iOS extension, 10 s after an Android push.
    pub async fn on_push(&self, payload: Vec<u8>, budget_ms: u32) -> PushResult {
        tokio::time::sleep(std::time::Duration::from_millis(budget_ms.min(5) as u64)).await;
        if payload.is_empty() { PushResult::Nothing } else { PushResult::Alert { title: "Ana".into(), body: "Arrived home".into(), critical: false } }
    }

    // Questions from the screens
    pub async fn timeline(&self, device: Vec<u8>, from_ms: u64, to_ms: u64) -> Result<Vec<TimelineItem>, CoreError> {
        if device.len() != 16 { return Err(CoreError::NotAllowed { scope: "loc.history".into() }); }
        Ok(vec![TimelineItem::Stop { place: Some("Home".into()), from_ms, to_ms }])
    }
    /// Target side: ask, co-sign if needed, show the banner, and only then report the session as live.
    pub async fn accept_session(&self, request: ConsentRequest) -> Result<bool, CoreError> {
        let who = request.peer_name.clone();
        let scopes = request.scopes.clone();
        if self.platform.ask_owner(request).await != Decision::Allow { return Ok(false); }
        self.platform.co_sign(format!("Allow {who}"), scopes.join(",").into_bytes()).await
            .map_err(|_| CoreError::NotAllowed { scope: scopes.join(",") })?;
        self.platform.show_banner(Some(SessionBanner { peer_name: who, verified: true, scopes }));
        *self.live.lock().unwrap() += 1;
        Ok(true)
    }
    /// Serves one block of a shared file. File bytes never cross the language border.
    pub async fn serve_block(&self, handle: Vec<u8>, index: u32) -> Result<Vec<u8>, CoreError> {
        use std::os::fd::FromRawFd; use std::os::unix::fs::FileExt; use sha2::Digest;
        let fd = self.platform.open_file(handle).await.map_err(|_| CoreError::NotAllowed { scope: "file.read".into() })?;
        // SAFETY: the platform hands over ownership of a freshly opened descriptor.
        let file = unsafe { std::fs::File::from_raw_fd(fd) };
        let mut block = vec![0u8; 1 << 20];
        let n = file.read_at(&mut block, (index as u64) << 20).map_err(|e| CoreError::Storage { detail: e.to_string() })?;
        Ok(sha2::Sha256::digest(&block[..n]).to_vec())
    }
    /// Works offline and never waits for the network. Returns how many sessions ended.
    pub fn stop_all(&self) -> u32 {
        self.platform.show_banner(None);
        std::mem::take(&mut *self.live.lock().unwrap())
    }
}

// ------------------------------------------------------- plain data that crosses the line
#[derive(uniffi::Record, Clone)] pub struct Fix { pub t_ms: u64, pub lat_e7: i32, pub lon_e7: i32, pub acc_dm: u32, pub speed_cms: u32 }
#[derive(uniffi::Record, Clone)] pub struct ConsentRequest { pub peer_name: String, pub verified: bool, pub scopes: Vec<String>, pub reason: String, pub minutes: u32 }
#[derive(uniffi::Record, Clone)] pub struct SessionBanner { pub peer_name: String, pub verified: bool, pub scopes: Vec<String> }
#[derive(uniffi::Enum, Clone, PartialEq, Debug)] pub enum Decision { Allow, Deny, TimedOut }
#[derive(uniffi::Enum, Clone, PartialEq, Debug)] pub enum TrackingMode { Off, Still, Moving, Driving, Live, Sos }
#[derive(uniffi::Enum, Clone, PartialEq, Debug)] pub enum Link { Offline, Lan { trusted: bool }, Mobile, Other }
#[derive(uniffi::Enum, Clone)] pub enum TimelineItem {
    Trip { mode: u32, from_ms: u64, to_ms: u64, distance_m: u32, polyline: Vec<u8> },
    Stop { place: Option<String>, from_ms: u64, to_ms: u64 },
}
#[derive(uniffi::Enum, Clone)] pub enum PushResult { Nothing, Alert { title: String, body: String, critical: bool }, IncomingCall { peer_name: String } }
#[derive(uniffi::Error, thiserror::Error, Debug)] pub enum PlatformError {
    #[error("cancelled")] Cancelled, #[error("locked")] Locked, #[error("not possible: {detail}")] NotPossible { detail: String },
}
impl From<uniffi::UnexpectedUniFFICallbackError> for PlatformError {
    fn from(e: uniffi::UnexpectedUniFFICallbackError) -> Self { Self::NotPossible { detail: e.reason } }
}
#[derive(uniffi::Error, thiserror::Error, Debug)] pub enum CoreError {
    #[error("phone not unlocked since restart")] Locked,
    #[error("not allowed: {scope}")] NotAllowed { scope: String },
    #[error("storage: {detail}")] Storage { detail: String },
}

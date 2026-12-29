//! Simulated phones: the real core with a stand-in for the operating system.
#![allow(dead_code)]
use circle_node::*;
use parking_lot::Mutex;
use p256::ecdsa::{signature::Signer, Signature, SigningKey};
use std::{collections::HashMap, sync::{Arc, Weak}, time::{Duration, Instant}};

#[derive(Default)]
pub struct Os { pub events: Mutex<Vec<Event>>, pub files: Mutex<HashMap<String, String>>, pub settings: Mutex<Vec<(Setting, i32)>>, pub sent_sms: Mutex<Vec<(String, String)>>, pub actions: Mutex<Vec<(String, i32, String, bool)>>, pub dir: Mutex<String>, pub node: Mutex<Weak<Node>>, pub wire: Mutex<Option<Arc<dyn Fn(&Event) + Send + Sync>>> }
fn no(why: &str) -> HostError { HostError::Failed { why: why.into() } }
impl Host for Os {
    fn wrap(&self, plain: Vec<u8>) -> Result<Vec<u8>, HostError> { Ok([&b"box"[..], &plain].concat()) }
    fn unwrap(&self, sealed: Vec<u8>) -> Result<Vec<u8>, HostError> { sealed.strip_prefix(b"box").map(|b| b.to_vec()).ok_or(no("not sealed here")) }
    fn event(&self, event: Event) { if std::env::var("SHOW").is_ok() { eprintln!("{:?}", event); } let w = self.wire.lock().clone(); if let Some(w) = w { w(&event); } if !matches!(event, Event::Rtc { step: Rtc::Send { .. }, .. }) { self.events.lock().push(event); } }
    fn open_file(&self, os_ref: String, write: bool) -> Result<i32, HostError> {
        use std::os::fd::IntoRawFd;
        std::fs::OpenOptions::new().read(true).write(write).open(&os_ref).map(|f| f.into_raw_fd()).map_err(|e| no(&e.to_string()))
    }
    fn new_file(&self, name: String, _mime: String, root: String, folder: String) -> Result<String, HostError> {
        let dir = if root.is_empty() { format!("{}/in/{folder}", self.dir.lock()) } else { format!("{root}/{folder}") };
        std::fs::create_dir_all(&dir).map_err(|e| no(&e.to_string()))?;
        let p = format!("{dir}/.{name}.part");
        std::fs::File::create(&p).map_err(|e| no(&e.to_string()))?;
        Ok(p)
    }
    fn finish_file(&self, os_ref: String, keep: bool) -> Result<String, HostError> {
        if !keep { let _ = std::fs::remove_file(&os_ref); return Ok(String::new()) }
        let (dir, name) = os_ref.rsplit_once('/').unwrap();
        let done = format!("{dir}/{}", name.trim_start_matches('.').trim_end_matches(".part"));
        std::fs::rename(&os_ref, &done).map_err(|e| no(&e.to_string()))?;
        Ok(done)
    }
    fn change_file(&self, os_ref: String, change: FileChange) -> Result<String, HostError> {
        let up = os_ref.rsplit_once('/').map(|x| x.0).unwrap_or("").to_string();
        match change {
            FileChange::Rename { name } => { let new = format!("{up}/{name}"); std::fs::rename(&os_ref, &new).map(|_| new) }
            FileChange::Delete => std::fs::remove_file(&os_ref).map(|_| String::new()),
            FileChange::NewFolder { name } => { let new = format!("{os_ref}/{name}"); std::fs::create_dir(&new).map(|_| new) }
        }.map_err(|e| no(&e.to_string()))
    }
    fn thumbnail(&self, os_ref: String, _mime: String, edge_px: i32) -> Result<Vec<u8>, HostError> { Ok(format!("thumb {edge_px} {}", os_ref.rsplit('/').next().unwrap()).into_bytes()) }
    fn preview(&self, os_ref: String, from_ms: i64, edge_px: i32, max_kbps: i32) -> Result<Vec<u8>, HostError> { Ok(format!("{from_ms} {edge_px} {max_kbps} {os_ref}").into_bytes().repeat(5000)) }
    fn apps(&self) -> Vec<AppInfo> { (0..300).map(|i| AppInfo { package: format!("com.example.app{i}"), label: format!("App {i}"), version: "1.0".into(), bytes: 1000 * i }).collect() }
    fn diagnose(&self) -> Diagnosis { Diagnosis { disk_free: 5 << 30, disk_total: 128 << 30, ram_free: 1 << 30, ram_total: 8 << 30, os: "Android 16".into(), model: "Test".into(), net: "Wi-Fi".into(), uptime_h: 7 } }
    fn change_setting(&self, setting: Setting, value: i32) -> Outcome { self.settings.lock().push((setting, value)); match setting { Setting::Brightness | Setting::Volume => Outcome::Done, _ => Outcome::PanelShown } }
    fn sms_page(&self, before_ms: i64, limit: i32) -> Result<Vec<Sms>, HostError> { Ok((1..=limit as i64).map(|i| Sms { id: 1000 - i, address: "+491701234567".into(), body: format!("message {i}"), at_ms: before_ms - i * 1000, sent: i % 2 == 0 }).collect()) }
    fn sms_send(&self, address: String, body: String, _sim_slot: i32) -> Result<(), HostError> { self.sent_sms.lock().push((address, body)); Ok(()) }
    fn notif_action(&self, key: String, action: i32, reply: String, dismiss: bool) { self.actions.lock().push((key, action, reply, dismiss)); }
}

pub struct TestPhone { pub node: Arc<Node>, pub os: Arc<Os>, pub hw: SigningKey, pub dir: tempfile::TempDir, pub cfg: Config }
impl TestPhone {
    pub fn new(name: &str, relays: &[&str]) -> Self { Self::with(name, relays, |_| {}) }
    pub fn with(name: &str, relays: &[&str], f: impl FnOnce(&mut Config)) -> Self {
        let p = Self::empty(relays, f);
        p.node.create_identity(name.into(), format!("{name}'s phone"), HardwareKey { public_key: p.hw.verifying_key().to_sec1_point(false).as_bytes().to_vec(), alias: "hw".into(), level: "tee".into() }, 0).unwrap();
        p.node.network(Net::Mobile4g, false, None);
        p.node.set_mode(Mode::Open);
        p
    }
    pub fn empty(relays: &[&str], f: impl FnOnce(&mut Config)) -> Self {
        static LOG: std::sync::Once = std::sync::Once::new();
        LOG.call_once(|| if let Ok(l) = std::env::var("LOG") { log::set_logger(&Print).unwrap(); log::set_max_level(l.parse().unwrap()); });
        let dir = tempfile::tempdir().unwrap();
        let hw = SigningKey::from_bytes(&circle_proto::ids::random::<32>().into()).unwrap();
        let mut cfg = Config { dir: dir.path().to_str().unwrap().into(), db_key: vec![7; 32], platform: "android".into(), app_version: "1".into(), os_version: "16".into(), relays: relays.iter().map(|r| r.to_string()).collect(), plain: true, ..Default::default() };
        f(&mut cfg);
        let os = Arc::new(Os::default());
        *os.dir.lock() = cfg.dir.clone();
        let node = Node::open(cfg.clone(), os.clone()).unwrap();
        *os.node.lock() = Arc::downgrade(&node);
        Self { node, os, hw, dir, cfg }
    }
    /// The app is killed and started again.
    pub fn restart(&mut self) {
        let ahead = self.node.clock_ms() - std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap().as_millis() as i64;
        self.node.close();
        self.node = Node::open(self.cfg.clone(), self.os.clone()).unwrap();
        self.node.skip(ahead);
        *self.os.node.lock() = Arc::downgrade(&self.node);
        self.node.network(Net::Mobile4g, false, None);
        self.node.set_mode(Mode::Open);
    }
    pub fn device(&self) -> String { self.node.myself().unwrap().device }
    pub fn user(&self) -> String { self.node.myself().unwrap().user }
    pub fn co_sign(&self, m: &[u8]) -> Vec<u8> { let s: Signature = self.hw.sign(m); s.to_der().as_bytes().to_vec() }
    pub fn circle(&self) -> CircleInfo { self.node.circles().unwrap().into_iter().next().expect("a circle") }
    pub fn people(&self) -> Vec<String> { self.node.circles().unwrap().first().map(|c| c.people.iter().map(|p| p.name.clone()).collect()).unwrap_or_default() }
    pub fn notices(&self) -> Vec<Notice> { self.os.events.lock().iter().filter_map(|e| if let Event::Notify { notice } = e { Some(notice.clone()) } else { None }).collect() }
    pub fn notice(&self, k: NoticeKind) -> Option<Notice> { self.notices().into_iter().rev().find(|n| n.kind == k) }
    pub fn forget_events(&self) { self.os.events.lock().clear(); }
    pub async fn wait_notice(&self, k: NoticeKind) -> Notice { until(&format!("notice {k:?}"), || self.notice(k)).await }
    /// Joins the circle of `other` with a code shown on its screen.
    pub async fn join(&self, other: &TestPhone, own_phone: bool) {
        let c = other.circle();
        let i = other.node.invite(c.id.clone(), true, own_phone, Role::Member).unwrap();
        self.node.join(i.link).unwrap();
        until("joined", || self.node.circles().unwrap().into_iter().find(|k| k.id == c.id && k.ready)).await;
    }
}
/// Time passes for all of them.
pub fn pass(phones: &[&TestPhone], ms: i64) { for p in phones { p.node.skip(ms); } }
/// Metres north and east of a fixed point, as degrees.
pub fn at(north: f64, east: f64) -> (f64, f64) { (52.52 + north / 111_195.0, 13.405 + east / (111_195.0 * 52.52f64.to_radians().cos())) }
impl TestPhone {
    pub fn fix(&self, (lat, lon): (f64, f64), speed: f64) { self.node.fixes(vec![GpsFix { at_ms: self.node.clock_ms(), lat, lon, accuracy_m: 6.0, speed_mps: Some(speed), motion: None, mock: false }]).unwrap(); }
    /// Moves in a straight line, one reading every five seconds, while time passes for everybody.
    pub fn go(&self, all: &[&TestPhone], from: (f64, f64), to: (f64, f64), speed: f64) {
        let d = (from.0 - to.0).hypot(from.1 - to.1);
        let n = (d / speed / 5.0).ceil().max(1.0) as i32;
        for i in 1..=n { pass(all, 5_000); let k = i as f64 / n as f64; self.fix(at(from.0 + k * (to.0 - from.0), from.1 + k * (to.1 - from.1)), speed); }
    }
    /// Stays where it is, with a reading every twenty seconds.
    pub fn rest(&self, all: &[&TestPhone], here: (f64, f64), minutes: i32) { for _ in 0..minutes * 3 { pass(all, 20_000); self.fix(at(here.0, here.1), 0.0); } }
    pub fn healthy(&self, battery: i32) -> HealthReport { HealthReport { battery, charging: false, gps_on: true, location: LocationAccess::Always, precise: true, notifications: true, battery_exempt: true, power_saver: false, monitor_armed: false } }
    /// How this phone sees another one.
    pub fn spot(&self, of: &TestPhone) -> Option<Spot> { let d = of.device(); self.node.map(self.circle().id).unwrap().into_iter().find(|s| s.device == d) }
}
/// A stand-in for the WebRTC library: joins the data channels of two phones in memory, in order.
pub struct Wires { pub cut: Arc<std::sync::atomic::AtomicBool>, pub relayed: Arc<std::sync::atomic::AtomicBool>, pub made: Arc<Mutex<Vec<String>>>, /** a slow line: about 3 MB/s */ pub slow: Arc<std::sync::atomic::AtomicBool> }
pub fn wires(phones: &[&TestPhone]) -> Wires {
    use std::sync::atomic::{AtomicBool, Ordering::Relaxed};
    struct End { offer: (usize, String), answer: Option<(usize, String)>, up: bool }
    let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel::<(usize, String, Rtc)>();
    for (i, p) in phones.iter().enumerate() { let tx = tx.clone(); *p.os.wire.lock() = Some(Arc::new(move |e: &Event| if let Event::Rtc { session, step } = e { let _ = tx.send((i, session.clone(), step.clone())); })); }
    let w = Wires { cut: Arc::new(AtomicBool::new(false)), relayed: Arc::new(AtomicBool::new(false)), made: Arc::default(), slow: Arc::new(AtomicBool::new(false)) };
    let (cut, relayed, made, slow, oss) = (w.cut.clone(), w.relayed.clone(), w.made.clone(), w.slow.clone(), phones.iter().map(|p| p.os.clone()).collect::<Vec<_>>());
    let sdp = || format!("v=0\r\na=fingerprint:sha-256 {}\r\n", circle_proto::ids::random::<32>().iter().map(|b| format!("{b:02X}")).collect::<Vec<_>>().join(":"));
    tokio::spawn(async move {
        let mut ends: HashMap<String, End> = HashMap::new();
        while let Some((who, s, step)) = rx.recv().await {
            let node = |i: usize| oss[i].node.lock().upgrade();
            let Some(n) = node(who) else { continue };
            match step {
                Rtc::Offer { restart, .. } => {
                    let e = ends.entry(s.clone()).or_insert_with(|| End { offer: (who, sdp()), answer: None, up: false });
                    e.up = false;
                    if !restart { made.lock().push(s.clone()); }
                    let _ = n.rtc_candidate(s.clone(), format!("candidate {who}"));                  // some libraries are faster with these
                    let _ = n.rtc_local(s.clone(), e.offer.1.clone());
                }
                Rtc::Answer { sdp: theirs, .. } => {
                    let Some(e) = ends.get_mut(&s) else { continue };
                    assert_eq!(theirs, e.offer.1, "the offer arrived unchanged");
                    let mine = e.answer.get_or_insert_with(|| (who, sdp())).1.clone();
                    let _ = n.rtc_local(s.clone(), mine);
                    let _ = n.rtc_candidate(s.clone(), String::new());
                }
                Rtc::Accept { sdp: theirs } => {
                    let Some(e) = ends.get_mut(&s) else { continue };
                    let (b, want) = e.answer.clone().unwrap();
                    assert_eq!(theirs, want, "the answer arrived unchanged");
                    if cut.load(Relaxed) { continue }
                    e.up = true;
                    for i in [b, e.offer.0] { if let Some(n) = node(i) { let _ = n.rtc_state(s.clone(), RtcState::Connected { relayed: relayed.load(Relaxed) }); } }
                }
                Rtc::Send { channel, data } => {
                    if data.len() > 10_000 && slow.load(Relaxed) { tokio::time::sleep(Duration::from_millis(5)).await; }
                    let Some(e) = ends.get(&s).filter(|e| e.up && !cut.load(Relaxed)) else { continue };
                    let other = if e.offer.0 == who { e.answer.as_ref().unwrap().0 } else { e.offer.0 };
                    if let Some(o) = node(other) { let _ = o.rtc_message(s.clone(), channel, data); }
                    n.rtc_buffered(s.clone(), channel, 0);
                }
                Rtc::Close => if let Some(e) = ends.remove(&s) { for i in [Some(e.offer.0), e.answer.map(|a| a.0)].into_iter().flatten().filter(|i| *i != who) { if let Some(o) = node(i) { let _ = o.rtc_state(s.clone(), RtcState::Closed); } } },
                Rtc::Candidate { .. } => {}
            }
        }
    });
    w
}
impl TestPhone {
    pub fn events<T>(&self, f: impl Fn(&Event) -> Option<T>) -> Vec<T> { self.os.events.lock().iter().filter_map(f).collect() }
    pub async fn wait_event<T>(&self, what: &str, f: impl Fn(&Event) -> Option<T>) -> T { until(what, || self.os.events.lock().iter().rev().find_map(&f)).await }
    /// Gives a standing permission, signed by the hardware key.
    pub fn grant(&self, to: &TestPhone, rights: Vec<Right>) {
        for r in &rights { self.node.set_scope(r.scope.clone(), true).unwrap(); }
        let d = self.node.prepare_grant(vec![to.device()], rights, 90).unwrap();
        self.node.finish_grant(d.id, d.to_sign.iter().map(|m| self.co_sign(m)).collect()).unwrap();
    }
}
/// The phones share a Wi-Fi that their owners trust, and see each other's announcements.
pub async fn same_wifi(phones: &[&TestPhone]) {
    for p in phones { p.os.events.lock().retain(|e| !matches!(e, Event::Advertise { .. })); p.node.network(Net::Wifi, true, None); }
    let mut ads = vec![];
    for p in phones { ads.push(p.wait_event("announcement", |e| if let Event::Advertise { advert: Some(a) } = e { Some(a.clone()) } else { None }).await); }
    for (i, p) in phones.iter().enumerate() { for (j, a) in ads.iter().enumerate() { if i != j { p.node.lan_found(Found { name: a.name.clone(), addresses: vec![format!("127.0.0.1:{}", a.port)], txt: a.txt.clone() }); } } }
}
impl TestPhone {
    /// A file on this phone, with bytes that can be recognised.
    pub fn file(&self, path: &str, bytes: usize, seed: u8) -> String {
        let p = format!("{}/disk/{path}", self.cfg.dir);
        std::fs::create_dir_all(p.rsplit_once('/').unwrap().0).unwrap();
        std::fs::write(&p, content(bytes, seed)).unwrap();
        p
    }
}
pub fn content(bytes: usize, seed: u8) -> Vec<u8> { (0..bytes).map(|i| (i as u32).wrapping_mul(2_654_435_761).rotate_left(seed as u32 % 31).to_le_bytes()[1] ^ seed).collect() }
pub fn right(scope: &str) -> Right { Right { scope: scope.into(), ..Default::default() } }
struct Print;
impl log::Log for Print {
    fn enabled(&self, m: &log::Metadata) -> bool { m.target().starts_with("circle") }
    fn log(&self, r: &log::Record) { if self.enabled(r.metadata()) { eprintln!("{} {}: {}", r.level(), r.target(), r.args()); } }
    fn flush(&self) {}
}

pub async fn until<T>(what: &str, f: impl FnMut() -> Option<T>) -> T { within(what, 15, f).await }
pub async fn within<T>(what: &str, seconds: u64, mut f: impl FnMut() -> Option<T>) -> T {
    let end = Instant::now() + Duration::from_secs(seconds);
    loop {
        if let Some(t) = f() { return t }
        assert!(Instant::now() < end, "waited in vain for: {what}");
        tokio::time::sleep(Duration::from_millis(30)).await;
    }
}
pub fn then(b: bool) -> Option<()> { b.then_some(()) }

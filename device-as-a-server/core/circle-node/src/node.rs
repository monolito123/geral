//! The object the app holds: it opens the store, keeps the clocks, and runs what a committed change asks for.
//!
//! Order of locks: database first, then `follow`, then `mem`. The database is never touched while one of the others
//! is held, and the phone is never called while any is held, because its answer may come from another thread that waits for them.
use crate::{api::*, files::Usage, links::Conn, position::{Follow, Watcher}, recv::Late, rtc::Dial, safety::OwnSos, sessions::Session, support::{Helped, Helping}};
use circle_crypto::nostr::prelude::{EventId, Keys};
use circle_net::{dial::Web, relay::{Incoming, Pool}};
use circle_proto::{token::Claims, Id};
use circle_store::{grants, me, misc, queue, Db, Store, StoreError};
use ed25519_dalek::SigningKey;
use parking_lot::{Mutex, RwLock};
use std::{collections::{BTreeMap, HashMap, HashSet, VecDeque}, future::Future, path::PathBuf, sync::{atomic::{AtomicI64, AtomicU64, Ordering}, Arc, OnceLock, Weak}, time::{Duration, SystemTime, UNIX_EPOCH}};
use tokio::{runtime::{Handle, Runtime}, sync::{mpsc, oneshot, watch, Notify}, time::sleep};

pub(crate) const MINUTE: u64 = 60_000;
pub(crate) const HOUR: u64 = 60 * MINUTE;
pub(crate) const DAY: u64 = 24 * HOUR;

/// This phone's own keys, open while the app runs.
pub(crate) struct Me { pub user: Id, pub device: Id, pub user_pk: [u8; 32], pub sign: SigningKey, pub hw_pk: Vec<u8> }

/// How much the phone stays connected.
#[derive(uniffi::Enum, Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Mode {
    /// Connect only to deliver something. Pushes wake the phone.
    #[default] Asleep,
    /// Stay connected, although nothing is on the screen.
    Service,
    /// The app is visible.
    Open,
}

/// Everything that has to happen later. A timer that is set again moves.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub(crate) enum Timer {
    Pump, Sort, Shred, Daily, Join, Relays, Forget, Advert, Gateway,
    Heartbeat, History, Blind, SharingEnd, Watching, LiveEnd,
    SosCount, SosUpdate, /** nobody has answered */ SosQuiet, Escort(Id),
    /** unused connections */ Idle, /** unanswered */ Offer(Id), Session(Id), Guests, /** open files and previews */ Files, Transfers,
}
impl Timer {
    /// For these the phone must be woken at the exact time.
    fn wakes(&self) -> bool { matches!(self, Self::SosCount | Self::SosUpdate | Self::SosQuiet | Self::Escort(_) | Self::Blind) }
}

/// What the phone knows only while it runs.
#[derive(Default)]
pub(crate) struct Mem {
    pub timers: BTreeMap<Timer, u64>, wake_at: Option<u64>,
    pub mode: Mode, pub net: Net, pub syncing: u32,
    pub boxes: Vec<Keys>, pub slots: HashMap<[u8; 32], (Keys, Id, Id)>, pub slot_seen: HashMap<[u8; 32], [u8; 32]>,
    pub catching: HashSet<String>, pub caught: HashMap<String, u64>, pub late: Vec<Late>, pub waiting: VecDeque<Late>, pub read: Vec<(Keys, EventId)>,
    pub flying: usize, pub pushed: HashSet<Id>,
    pub acks: HashMap<Id, oneshot::Sender<()>>, pub asks: HashMap<Id, (Id, oneshot::Sender<circle_proto::Body>)>, pub asked: HashMap<(Id, &'static str), u64>,
    pub conns: HashMap<Id, Vec<Arc<Conn>>>, pub lan: Option<Arc<circle_net::link::Lan>>, pub near: HashMap<String, (Id, Vec<std::net::SocketAddr>)>, pub dialling: HashSet<std::net::SocketAddr>, pub trusted_net: bool, pub gateway: Option<String>,
    pub parts: HashMap<[u8; 8], BTreeMap<u32, circle_proto::pb::JoinReply>>,
    pub watchers: HashMap<Id, Watcher>, pub watching: HashSet<Id>, pub slot_soon: bool, pub slot_at: HashMap<Id, u64>, pub own_sos: Option<OwnSos>, pub sos_relayed: u64,
    pub rtc: HashMap<Id, Dial>, pub early: HashMap<Id, Vec<String>>, pub turn: Option<(IceServer, u64)>, pub sessions: HashMap<Id, Session>, pub drafts: HashMap<Id, (Vec<Claims>, u64)>, pub monitor_until: u64, pub zone_min: i64,
    pub files: HashMap<String, (Arc<std::fs::File>, u64)>, /** previews waiting to be fetched: for whom, bytes, since when */ pub pieces: HashMap<Id, (Id, Arc<Vec<u8>>, u64)>, pub usage: HashMap<Id, Usage>, pub wanted: HashMap<(Id, Vec<u8>), u64>, pub pulling: HashSet<Id>, pub pulls: u32, pub hashing: bool, pub shown: u64, pub space: Option<(u64, u64)>,
    /** own notifications that were mirrored: the phone's key and when */ pub notes: HashMap<Id, (String, u64)>, pub notes_at: Vec<u64>, pub last_clip: [u8; 32],
    /** a code is shown here */ pub helped: Option<Helped>, /** a code was typed here */ pub helping: Option<Helping>, /** people from outside: what they may ask for, and until when */ pub guests: HashMap<Id, (Vec<String>, u64)>,
}
impl Mem {
    /// Runs something at most once per `every` and phone.
    pub fn once(&mut self, dev: &Id, what: &'static str, every: u64, now: u64) -> bool {
        if self.asked.get(&(*dev, what)).is_some_and(|t| now.saturating_sub(*t) < every) { return false }
        self.asked.insert((*dev, what), now);
        true
    }
}

/// What a transaction wants done once it is safely stored. A failed transaction does nothing.
#[derive(Default)]
pub(crate) struct Fx { pub events: Vec<Event>, pub pump: bool, pub wants: bool, pub after: Vec<Box<dyn FnOnce(&Node) + Send>> }
impl Fx {
    pub fn event(&mut self, e: Event) { self.events.push(e); }
    pub fn changed(&mut self, what: What) { let e = Event::Changed { what }; if !self.events.contains(&e) { self.events.push(e); } }
    pub fn notify(&mut self, notice: Notice) { self.events.push(Event::Notify { notice }); }
    pub fn then(&mut self, f: impl FnOnce(&Node) + Send + 'static) { self.after.push(Box::new(f)); }
    pub fn join(&mut self, o: Fx) {
        for e in o.events { if !matches!(e, Event::Changed { .. }) || !self.events.contains(&e) { self.events.push(e); } }
        (self.pump, self.wants) = (self.pump || o.pump, self.wants || o.wants);
        self.after.extend(o.after);
    }
}

#[derive(uniffi::Object)]
pub struct Node {
    pub(crate) cfg: Config, pub(crate) host: Arc<dyn Host>, pub(crate) store: Store, pub(crate) web: Web, pub(crate) pool: Pool, pub(crate) mem: Mutex<Mem>, /** taken after the database and before `mem` */ pub(crate) follow: Mutex<Follow>,
    me: RwLock<Option<Arc<Me>>>, shift: AtomicI64, numbers: AtomicU64, pump: Arc<Notify>, clock: Arc<Notify>, over: watch::Sender<bool>, rt: Handle, this: Weak<Node>,
}

/// One small runtime for the whole app process.
fn runtime() -> &'static Handle {
    static RT: OnceLock<Runtime> = OnceLock::new();
    RT.get_or_init(|| tokio::runtime::Builder::new_multi_thread().worker_threads(3).enable_all().thread_name("circle").build().expect("threads")).handle()
}

#[uniffi::export]
impl Node {
    /// Opens the store, or makes a new one. Without an identity nothing connects.
    #[uniffi::constructor]
    pub fn open(config: Config, host: Arc<dyn Host>) -> Result<Arc<Self>, Fail> { Self::open_on(config, host, runtime().clone()) }

    pub fn has_identity(&self) -> bool { self.me.read().is_some() }

    /// Ends all connections. The object is useless afterwards.
    pub fn close(&self) {
        self.over.send_replace(true);
        let (lan, conns) = { let mut m = self.mem.lock(); (m.lan.take(), std::mem::take(&mut m.conns)) };
        if let Some(l) = lan { l.stop(); }
        for c in conns.into_values().flatten() { c.close(); }
    }

    /// The app came to the front, went away, or runs as a service.
    pub fn set_mode(&self, mode: Mode) {
        self.mem.lock().mode = mode;
        self.refresh_wants();
        self.refresh_lan();
        if mode == Mode::Open { self.keep_watching(); let _ = self.write(|t, _| Ok(queue::try_all_now(t, self.now())?)); self.kick(); }
    }

    /// An alarm of the operating system went off. Runs whatever is due.
    pub fn wake(&self) { self.clock.notify_one(); self.kick(); }
}

#[uniffi::export(async_runtime = "tokio")]
impl Node {
    /// For background time slots and silent pushes: connect, read everything, deliver everything, disconnect.
    /// True if nothing was left to do.
    pub async fn sync(&self, limit_ms: i64) -> bool {
        self.mem.lock().syncing += 1;
        self.refresh_wants();
        let _ = self.write(|t, _| Ok(queue::try_all_now(t, self.now())?));
        self.kick();
        let end = tokio::time::Instant::now() + Duration::from_millis(limit_ms.clamp(500, 600_000) as u64);
        // Everything has been read when each relay has said so once since the start.
        let relays = self.store.read(circle_store::circle::relays).map_or(0, |r| r.len());
        let mut done = false;
        while !done && tokio::time::Instant::now() < end {
            sleep(Duration::from_millis(100)).await;
            let read = { let m = self.mem.lock(); m.caught.len() >= relays && m.catching.is_empty() && m.late.is_empty() };
            done = read && self.store.read(|c| queue::waiting(c)).unwrap_or(0) == 0;
        }
        self.mem.lock().syncing -= 1;
        self.refresh_wants();
        done
    }
}

impl Node {
    pub fn open_on(mut cfg: Config, host: Arc<dyn Host>, rt: Handle) -> Res<Arc<Self>> {
        let key: [u8; 32] = std::mem::take(&mut cfg.db_key).try_into().map_err(|_| input("database key"))?;
        let dir = PathBuf::from(&cfg.dir);
        std::fs::create_dir_all(&dir).map_err(|e| Fail::Storage { why: e.to_string() })?;
        let store = Store::open(&dir.join("circle.db"), &key, None)?;
        let web = Web::new(cfg.plain);
        let (tx, rx) = mpsc::channel(256);
        let node = Arc::new_cyclic(|this| Self {
            pool: Pool::new(web.clone(), tx), web, cfg, host, store, mem: Mutex::default(), follow: Mutex::default(), me: RwLock::default(), shift: AtomicI64::new(0), numbers: AtomicU64::new(1),
            pump: Arc::default(), clock: Arc::default(), over: watch::channel(false).0, rt, this: this.clone(),
        });
        node.go(Self::run_clock(node.this.clone(), node.clock.clone()));
        node.go(Self::run_pump(node.this.clone(), node.pump.clone()));
        node.go(Self::run_relays(node.this.clone(), rx));
        node.write(|t, _| {
            let now = node.now();
            misc::close_stale_sessions(t, now)?;
            circle_store::circle::remove_guest(t, None)?;
            Ok(())
        })?;
        if node.load_me()? { node.start()?; }
        Ok(node)
    }

    /// Opens this phone's keys. False if it has none yet.
    pub(crate) fn load_me(&self) -> Res<bool> {
        let Some(m) = self.store.read(me::load)? else { return Ok(false) };
        let sk: [u8; 32] = self.host.unwrap(m.sign_sk_box)?.try_into().map_err(|_| input("device key"))?;
        *self.me.write() = Some(Arc::new(Me { user: m.user_id, device: m.device_id, user_pk: m.user_pk, sign: SigningKey::from_bytes(&sk), hw_pk: m.hw_pk }));
        Ok(true)
    }
    /// Picks up where the last run stopped.
    pub(crate) fn start(&self) -> Res<()> {
        self.load_me()?;
        self.load_follow()?;
        self.daily()?;
        self.resume_safety()?;
        self.resume_joins()?;
        self.resume_transfers();
        self.refresh_gateway(false);
        self.refresh_wants();
        self.refresh_lan();
        self.replan();
        self.set_timer(Timer::History, self.now() + MINUTE);
        self.kick();
        Ok(())
    }
    /// Housekeeping: at every start and once a day.
    fn daily(&self) -> Res<()> {
        let now = self.now();
        self.set_timer(Timer::Daily, now + DAY);
        self.write(|t, fx| {
            misc::purge(t, now)?;
            queue::tidy(t, now)?;
            grants::tidy(t, now)?;
            self.renew_keys(t, fx)?;
            self.basic_grants(t, fx)?;
            self.review(t, fx)?;
            self.forget_left_circles(t)
        })
    }

    pub(crate) fn fire(&self, t: Timer) {
        let r = match t.clone() {
            Timer::Pump => { self.kick(); Ok(()) }
            Timer::Sort => { self.flush_late(); Ok(()) }
            Timer::Shred => { self.shred(); Ok(()) }
            Timer::Daily => self.daily(),
            Timer::Join => self.resume_joins(),
            Timer::Relays => { self.refresh_wants(); Ok(()) }
            Timer::Forget => self.write(|t, _| self.forget_left_circles(t)),
            Timer::Advert => { self.advertise(); Ok(()) }
            Timer::Gateway => { self.refresh_gateway(false); Ok(()) }
            Timer::Heartbeat => self.heartbeat(),
            Timer::History => self.write(|t, fx| self.send_history(t, fx)),
            Timer::Blind => self.still_blind(),
            Timer::SharingEnd => self.write(|t, fx| self.sharing_changed(t, fx)),
            Timer::Watching => { self.keep_watching(); Ok(()) }
            Timer::LiveEnd => { self.live_over(); Ok(()) }
            Timer::SosCount => self.open_own_sos(),
            Timer::SosUpdate => self.sos_update(),
            Timer::SosQuiet => self.sos_unanswered(),
            Timer::Escort(k) => self.escort_due(&k),
            Timer::Idle => { self.close_idle(); Ok(()) }
            Timer::Offer(k) => { self.offer_again(&k); Ok(()) }
            Timer::Session(k) => { self.session_timer(&k); Ok(()) }
            Timer::Guests => self.guests_leave(),
            Timer::Files => { self.tidy_files(); Ok(()) }
            Timer::Transfers => { self.resume_transfers(); Ok(()) }
        };
        if let Err(e) = r { log::warn!("{t:?}: {e}"); }
    }

    // -------------------------------------------------------------- small helpers used everywhere
    pub(crate) fn me(&self) -> Res<Arc<Me>> { self.me.read().clone().ok_or(missing("identity")) }
    pub(crate) fn arc(&self) -> Arc<Node> { self.this.upgrade().expect("in use") }
    pub(crate) fn number(&self) -> u64 { self.numbers.fetch_add(1, Ordering::Relaxed) }
    pub(crate) fn real_now() -> u64 { SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_millis() as u64) }
    pub(crate) fn now(&self) -> u64 { Self::real_now().saturating_add_signed(self.shift.load(Ordering::Relaxed)) }
    /// Moves this phone's clock, for tests.
    #[doc(hidden)]
    pub fn skip(&self, ms: i64) { self.shift.fetch_add(ms, Ordering::Relaxed); self.clock.notify_one(); }
    #[doc(hidden)]
    pub fn clock_ms(&self) -> i64 { self.now() as i64 }

    /// Runs in the background until the node is closed.
    pub(crate) fn go(&self, f: impl Future<Output = ()> + Send + 'static) {
        let mut over = self.over.subscribe();
        self.rt.spawn(async move { tokio::select! { _ = over.wait_for(|x| *x) => {}, _ = f => {} } });
    }
    /// Work that may take a while, away from the threads that serve everything else.
    pub(crate) async fn blocking<T: Send + 'static>(&self, f: impl FnOnce(&Node) -> Res<T> + Send + 'static) -> Res<T> {
        let n = self.arc();
        self.rt.spawn_blocking(move || f(&n)).await.map_err(|e| Fail::Storage { why: e.to_string() })?
    }
    pub(crate) fn enter(&self) -> tokio::runtime::EnterGuard<'_> { self.rt.enter() }
    pub(crate) fn kick(&self) { self.pump.notify_one(); }

    pub(crate) fn write<T>(&self, f: impl FnOnce(&Db, &mut Fx) -> Res<T>) -> Res<T> { self.tx(false, f) }
    /// With the ratchet's promise: on the disk before anything leaves the phone.
    pub(crate) fn write_sync<T>(&self, f: impl FnOnce(&Db, &mut Fx) -> Res<T>) -> Res<T> { self.tx(true, f) }
    fn tx<T>(&self, sync: bool, f: impl FnOnce(&Db, &mut Fx) -> Res<T>) -> Res<T> {
        let mut fx = Fx::default();
        let r = self.store.tx(sync, |t| f(t, &mut fx))?;
        self.run(fx);
        Ok(r)
    }
    pub(crate) fn run(&self, fx: Fx) {
        for e in fx.events { self.host.event(e); }
        if fx.wants { self.refresh_wants(); }
        if fx.pump { self.kick(); }
        for f in fx.after { f(self); }
    }

    // -------------------------------------------------------------- timers
    pub(crate) fn set_timer(&self, t: Timer, at: u64) { self.mem.lock().timers.insert(t, at); self.clock.notify_one(); }
    pub(crate) fn sooner(&self, t: Timer, at: u64) { let mut m = self.mem.lock(); let e = m.timers.entry(t).or_insert(at); *e = at.min(*e); drop(m); self.clock.notify_one(); }

    async fn run_clock(this: Weak<Node>, bell: Arc<Notify>) {
        let mut last: Option<(u64, tokio::time::Instant)> = None;
        loop {
            let wait = {
                let Some(n) = this.upgrade() else { return };
                let now = n.now();
                // The clock was set back: everything planned moves with it.
                if let Some((then, at)) = last.replace((now, tokio::time::Instant::now())) {
                    let back = (then + at.elapsed().as_millis() as u64).saturating_sub(now);
                    if back > 5_000 { for t in n.mem.lock().timers.values_mut() { *t = t.saturating_sub(back); } }
                }
                let (due, next, tell) = {
                    let mut m = n.mem.lock();
                    let due: Vec<Timer> = m.timers.iter().filter(|x| *x.1 <= now).map(|x| x.0.clone()).collect();
                    for d in &due { m.timers.remove(d); }
                    let wake = m.timers.iter().filter(|x| x.0.wakes()).map(|x| *x.1).min();
                    let tell = wake != m.wake_at && due.is_empty();
                    if tell { m.wake_at = wake; }
                    (due, m.timers.values().min().copied(), tell.then_some(wake))
                };
                if let Some(w) = tell { n.host.event(Event::WakeAt { at_ms: w.unwrap_or(0) as i64 }); }
                if !due.is_empty() { for d in due { n.fire(d); } continue }
                next.map_or(10 * MINUTE, |t| t.saturating_sub(now).min(10 * MINUTE))
            };
            tokio::select! { _ = sleep(Duration::from_millis(wait)) => {}, _ = bell.notified() => {} }
        }
    }
    async fn run_pump(this: Weak<Node>, bell: Arc<Notify>) {
        loop {
            bell.notified().await;
            let Some(n) = this.upgrade() else { return };
            if let Err(e) = n.pump() { log::warn!("outbox: {e}"); n.set_timer(Timer::Pump, n.now() + 5_000); }
        }
    }
    async fn run_relays(this: Weak<Node>, mut rx: mpsc::Receiver<Incoming>) {
        while let Some(i) = rx.recv().await {
            let Some(n) = this.upgrade() else { return };
            n.on_incoming(i);
        }
    }
}

/// Runs part of a transaction that may fail on its own: what it wrote is undone, the rest stays.
pub(crate) fn part<T>(t: &Db, f: impl FnOnce() -> Res<T>) -> Res<T> {
    let sql = |s: &str| t.execute_batch(s).map_err(|e| Fail::from(StoreError::from(e)));
    sql("SAVEPOINT part")?;
    let r = f();
    sql(if r.is_ok() { "RELEASE part" } else { "ROLLBACK TO part; RELEASE part" })?;
    r
}

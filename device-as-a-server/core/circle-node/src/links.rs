//! Direct links to other phones: over the local network, or through data channels that the app's WebRTC library holds.
use crate::{api::*, node::*, recv::Via};
use circle_crypto::derive;
use circle_net::link::{self, Inbox, Lan, Link, LinkIn};
use circle_proto::{frame::{Bulk, BULK_DATA}, ids, pb, pb::Cipher, Body, Id, Message};
use circle_store::circle;
use parking_lot::Mutex;
use std::{collections::{HashMap, HashSet}, net::SocketAddr, sync::{atomic::{AtomicBool, AtomicU64, Ordering}, Arc}, time::{Duration, Instant}};
use tokio::{sync::{oneshot, Notify}, time::{sleep, timeout}};

pub(crate) const SERVICE: &str = "_circle1._udp";
/// Channel numbers agreed in advance (`negotiated`), so nothing has to be announced.
pub(crate) mod ch { pub const CTL: i32 = 0; pub const INPUT: i32 = 2; pub const POINTER: i32 = 4; pub const LIVE: i32 = 6; pub const ANNOT: i32 = 8; pub const MSG: i32 = 10; pub const FS: i32 = 12; pub const BLK: [i32; 4] = [14, 16, 18, 20]; }
const FULL: usize = 1 << 20;
const ROOM: usize = 256 << 10;

/// Data channels of one WebRTC connection. The library lives in the app; bytes go through the host.
pub(crate) struct Channels { pub session: Id, host: Arc<dyn Host>, open: AtomicBool, /** interrupted for the moment */ paused: AtomicBool, waiting: Mutex<HashMap<i32, usize>>, room: Notify, asks: Mutex<HashMap<u32, Piece>> }
struct Piece { buf: Vec<u8>, got: usize, whole: Option<usize>, done: oneshot::Sender<Option<Vec<u8>>> }

impl Channels {
    pub fn new(session: Id, host: Arc<dyn Host>) -> Self { Self { session, host, open: AtomicBool::new(true), paused: AtomicBool::new(false), waiting: Mutex::default(), room: Notify::new(), asks: Mutex::default() } }
    /// Waits while the library still holds a megabyte of this channel.
    async fn send(&self, channel: i32, data: Vec<u8>) -> Res<()> {
        let mut paused = false;
        loop {
            if !self.open.load(Ordering::Relaxed) { return Err(Fail::Offline) }
            let ready = self.room.notified();
            if !self.paused.load(Ordering::Relaxed) { let mut w = self.waiting.lock(); let n = w.entry(channel).or_default(); if *n < if paused { ROOM } else { FULL } { *n += data.len(); break } }
            paused = true;
            let _ = timeout(Duration::from_secs(1), ready).await;
        }
        self.host.event(Event::Rtc { session: hex(&self.session), step: Rtc::Send { channel, data } });
        Ok(())
    }
    pub fn pause(&self, on: bool) { self.paused.store(on, Ordering::Relaxed); if !on { self.waiting.lock().clear(); self.room.notify_waiters(); } }
    /// The library says how much it still holds.
    pub fn buffered(&self, channel: i32, bytes: usize) { self.waiting.lock().insert(channel, bytes); if bytes <= ROOM { self.room.notify_waiters(); } }
    /// One piece of a block that this phone asked for.
    pub fn piece(&self, data: &[u8]) {
        let Some(b) = Bulk::decode(data) else { return };
        let mut asks = self.asks.lock();
        let Some(p) = asks.get_mut(&b.tag) else { return };
        let (at, end) = (b.offset as usize, b.offset as usize + b.data.len());
        if !b.ok || end > p.buf.len() { if let Some(p) = asks.remove(&b.tag) { let _ = p.done.send(None); } return }
        p.buf[at..end].copy_from_slice(b.data);
        p.got += b.data.len();
        if b.last { p.whole = Some(end); }
        if p.whole == Some(p.got) { let mut p = asks.remove(&b.tag).unwrap(); p.buf.truncate(p.got); let _ = p.done.send(Some(p.buf)); }
    }
    /// Answers a block request in pieces, spread over four channels.
    pub async fn give(&self, tag: u32, index: u32, data: Option<Vec<u8>>) -> Res<()> {
        let Some(d) = data else { return self.send(ch::BLK[0], Bulk { tag, index, offset: 0, last: true, ok: false, data: &[] }.encode()).await };
        let n = d.len().div_ceil(BULK_DATA).max(1);
        for i in 0..n {
            let at = i * BULK_DATA;
            self.send(ch::BLK[i % 4], Bulk { tag, index, offset: at as u32, last: i + 1 == n, ok: true, data: &d[at..d.len().min(at + BULK_DATA)] }.encode()).await?;
        }
        Ok(())
    }
}
pub(crate) fn tag_of(msg_id: &[u8]) -> u32 { circle_proto::frame::bulk_tag(msg_id) }

enum Wire { Lan(Arc<Link>), Rtc(Arc<Channels>) }
pub(crate) struct Conn { pub peer: Id, pub binding: [u8; 32], wire: Wire, me: Id, used: AtomicU64, number: u64 }

fn millis() -> u64 { static T: std::sync::OnceLock<Instant> = std::sync::OnceLock::new(); T.get_or_init(Instant::now).elapsed().as_millis() as u64 }

impl Conn {
    pub fn lan(me: Id, peer: Id, l: Arc<Link>, number: u64) -> Self { Self { peer, binding: l.binding, wire: Wire::Lan(l), me, used: AtomicU64::new(millis()), number } }
    pub fn rtc(me: Id, peer: Id, binding: [u8; 32], c: Arc<Channels>, number: u64) -> Self { Self { peer, binding, wire: Wire::Rtc(c), me, used: AtomicU64::new(millis()), number } }
    pub fn route(&self) -> &'static str { match self.wire { Wire::Lan(_) => "lan", Wire::Rtc(_) => "p2p" } }
    pub fn channels(&self) -> Option<&Arc<Channels>> { match &self.wire { Wire::Rtc(c) => Some(c), _ => None } }
    /// Usable right now.
    pub fn is_open(&self) -> bool { match &self.wire { Wire::Lan(l) => l.is_open(), Wire::Rtc(c) => c.open.load(Ordering::Relaxed) && !c.paused.load(Ordering::Relaxed) } }
    /// Closed for good.
    pub fn is_over(&self) -> bool { match &self.wire { Wire::Lan(l) => !l.is_open(), Wire::Rtc(c) => !c.open.load(Ordering::Relaxed) } }
    pub fn close(&self) { match &self.wire { Wire::Lan(l) => l.close(), Wire::Rtc(c) => { c.open.store(false, Ordering::Relaxed); c.room.notify_waiters(); c.asks.lock().clear(); } } }
    pub fn idle_ms(&self) -> u64 { millis().saturating_sub(self.used.load(Ordering::Relaxed)) }
    pub fn touch(&self) { self.used.store(millis(), Ordering::Relaxed); }

    pub async fn send(&self, f: &pb::Frame, kind: u32) -> Res<()> {
        self.touch();
        match &self.wire {
            Wire::Lan(l) => l.send(f).await.map_err(|_| Fail::Offline),
            Wire::Rtc(c) => c.send(match kind { 40..=45 | 82 => ch::CTL, 50..=59 => ch::FS, 20 => ch::LIVE, 80 => ch::INPUT, 81 => ch::ANNOT, _ => ch::MSG }, f.encode_to_vec()).await,
        }
    }
    /// Without the ratchet: the link itself is encrypted and both ends have proven their keys.
    pub async fn envelope(&self, env: &pb::Envelope) -> Res<()> { self.send(&self.plain(env), env.body.as_ref().map_or(0, circle_proto::kind)).await }
    fn plain(&self, env: &pb::Envelope) -> pb::Frame { pb::Frame { version: circle_proto::VERSION, from_dev: self.me.to_vec(), endpoint: 0, session: vec![], cipher: Cipher::Direct as i32, ct: env.encode_to_vec() } }
    /// Finger movements may get lost; the next one follows at once.
    pub async fn pointer(&self, env: &pb::Envelope) -> Res<()> {
        let f = self.plain(env).encode_to_vec();
        match &self.wire { Wire::Lan(l) => l.datagram(&f).await.map_err(|_| Fail::Offline), Wire::Rtc(c) => c.send(ch::POINTER, f).await }
    }
    pub async fn block(&self, r: pb::BlockRequest, now: u64) -> Res<Vec<u8>> {
        self.touch();
        match &self.wire {
            Wire::Lan(l) => timeout(Duration::from_secs(60), l.block(&r)).await.map_err(|_| Fail::Timeout)?.map_err(|e| match e { circle_net::NetError::Refused(why) => Fail::Refused { why }, _ => Fail::Offline }),
            Wire::Rtc(c) => {
                let len = r.length as usize;
                let env = pb::Envelope::new(None, now, 60, Body::BlockRequest(r));
                let (tag, (done, wait)) = (tag_of(&env.msg_id), oneshot::channel());
                c.asks.lock().insert(tag, Piece { buf: vec![0; len.min(16 << 20)], got: 0, whole: None, done });
                let r = match self.envelope(&env).await { Ok(()) => timeout(Duration::from_secs(120), wait).await.map_err(|_| Fail::Timeout), Err(e) => Err(e) };
                c.asks.lock().remove(&tag);
                r?.map_err(|_| Fail::Offline)?.ok_or(Fail::Refused { why: "block".into() })
            }
        }
    }
}

/// What the phone's service discovery found.
#[derive(uniffi::Record, Clone, Debug)]
pub struct Found { pub name: String, /** `192.168.1.20:47321` */ pub addresses: Vec<String>, pub txt: HashMap<String, Vec<u8>> }

#[uniffi::export]
impl Node {
    /// The network changed. `trusted`: the owner allows the app to announce itself in this Wi-Fi or hotspot.
    /// `gateway`: address of the router or of the phone that runs the hotspot, if known.
    pub fn network(&self, net: Net, trusted: bool, gateway: Option<String>) {
        let changed = { let mut m = self.mem.lock(); let c = m.net != net || m.trusted_net != trusted || m.gateway != gateway; (m.net, m.trusted_net, m.gateway) = (net, trusted, gateway); if c { m.near.clear(); m.dialling.clear(); } c };
        if !changed { return }
        self.stop_lan();
        { let _g = self.enter(); self.pool.nudge(); }
        self.refresh_wants();
        self.refresh_lan();
        if net != Net::Offline { let _ = self.write(|t, _| Ok(circle_store::queue::try_all_now(t, self.now())?)); self.kick(); }
    }
    /// Discovery saw a service of this app. Only phones of the own circles can be recognised.
    pub fn lan_found(&self, found: Found) {
        let (Some(salt), Some(tags)) = (found.txt.get("s"), found.txt.get("t")) else { return };
        let dev = self.store.read(|c| {
            let now = self.now();
            for k in circle::circles(c)? { for s in circle::recent_secrets(c, &k.id, now)? {
                let key = derive::EpochKeys::new(&s, &k.id).lan();
                for p in circle::peers_of_circle(c, &k.id)? { let tag = derive::tag(&key, salt, &p.device_id); if tags.chunks(8).any(|t| t == tag) { return Ok(Some(p.device_id)) } }
            } }
            Ok(None)
        }).ok().flatten();
        let Some(dev) = dev else { return };
        let addrs: Vec<SocketAddr> = found.addresses.iter().filter_map(|a| a.parse().ok()).filter(|a: &SocketAddr| link::is_local(a.ip())).collect();
        self.mem.lock().near.insert(found.name, (dev, addrs));
        self.met_at_place(&dev);
        self.met(&dev);
    }
    pub fn lan_lost(&self, name: String) { self.mem.lock().near.remove(&name); }
}

impl Node {
    pub(crate) fn conn(&self, peer: &Id) -> Option<Arc<Conn>> {
        let m = self.mem.lock();
        let v = m.conns.get(peer)?;
        v.iter().filter(|c| c.is_open()).min_by_key(|c| (c.route() != "lan", c.number)).cloned()
    }
    /// A phone of the circle is in the same network. One side dials, so there is one link and not two.
    fn met(&self, dev: &Id) {
        let Ok(me) = self.me() else { return };
        let open = self.mem.lock().mode != Mode::Asleep;
        if me.device < *dev && open || self.store.read(|c| circle_store::queue::waiting_for(c, dev)).unwrap_or(0) > 0 { let (n, d) = (self.arc(), *dev); self.go(async move { n.link_to(&d).await; }); }
    }
    /// An open link in the local network, made now if the phone is known to be near.
    pub(crate) async fn link_to(&self, dev: &Id) -> Option<Arc<Conn>> {
        let (key, known) = self.store.read(|c| Ok((circle::peer(c, dev)?.map(|p| p.sign_pk), circle::endpoints(c, dev, "lan", 0, self.now())?))).ok()?;
        let key = key?;
        let known: Vec<SocketAddr> = known.iter().filter_map(|a| std::str::from_utf8(a).ok()?.parse().ok()).collect();
        let mut tried: HashSet<SocketAddr> = HashSet::new();
        // Discovery may find a better address while an old one is still being tried.
        for _ in 0..80 {
            if let Some(c) = self.conn(dev) && c.route() == "lan" { return Some(c) }
            let (lan, any, addrs) = {
                let mut m = self.mem.lock();
                let mut a: Vec<SocketAddr> = m.near.values().filter(|n| n.0 == *dev).flat_map(|n| n.1.iter().copied()).chain(known.iter().copied()).collect();
                if let Some(g) = &m.gateway && let Ok(ip) = g.parse() { a.push(SocketAddr::new(ip, PORT)); }
                a.retain(|x| !tried.contains(x));
                let any = !a.is_empty();
                a.retain(|x| m.dialling.insert(*x));                                    // nobody else is trying these
                (m.lan.clone()?, any, a)
            };
            if !any { return None }
            if addrs.is_empty() { sleep(Duration::from_millis(100)).await; continue }
            let r = lan.dial(&addrs, &key).await;
            { let mut m = self.mem.lock(); for a in &addrs { m.dialling.remove(a); } }
            match r { Ok((l, inbox)) => return self.linked(Arc::new(l), inbox), Err(e) => log::debug!("no link in this network: {e}") }
            tried.extend(addrs);
        }
        None
    }
    /// A finished handshake. The key decides who it is.
    fn linked(&self, l: Arc<Link>, inbox: Inbox) -> Option<Arc<Conn>> {
        let peer = self.store.read(|c| Ok(match circle::peer_by_key(c, &l.peer_pk)? { Some(p) if !circle::is_blocked(c, &p.user_id)? => Some(p.device_id), _ => None })).ok()??;
        let c = Arc::new(Conn::lan(self.me().ok()?.device, peer, l, self.number()));
        self.add_conn(&c);
        let (n, k) = (self.arc(), c.clone());
        self.go(async move { n.read_link(&k, inbox).await; n.drop_conn(&k); });
        Some(c)
    }
    pub(crate) fn add_conn(&self, c: &Arc<Conn>) {
        { let mut m = self.mem.lock(); let v = m.conns.entry(c.peer).or_default(); v.retain(|x| !x.is_over() && x.number != c.number); v.push(c.clone()); }
        let _ = self.write(|t, fx| { circle::seen(t, &c.peer, self.now())?; circle_store::queue::try_now(t, &c.peer, self.now())?; fx.pump = true; fx.changed(What::People); Ok(()) });
        self.pull_if_any(&c.peer);
        self.conn_up(c);
    }
    pub(crate) fn drop_conn(&self, c: &Arc<Conn>) {
        c.close();
        if let Some(v) = self.mem.lock().conns.get_mut(&c.peer) { v.retain(|x| x.number != c.number); }
        self.conn_down(c);
        self.host.event(Event::Changed { what: What::People });
    }
    async fn read_link(&self, c: &Arc<Conn>, mut inbox: Inbox) {
        while let Some(i) = inbox.recv().await {
            c.touch();
            match i {
                LinkIn::Frame(f) => self.take_from_link(&f, c),
                LinkIn::Datagram(d) => if let Ok(f) = pb::Frame::decode(d.as_slice()) { self.take_from_link(&f, c) },
                LinkIn::Block(r, answer) => { let (n, c) = (self.arc(), c.clone()); self.go(async move { if let Some(d) = n.serve_block(&c, r).await { answer.send(d); } }); }
            }
        }
    }
    /// Someone whose key no circle knows: only a person with an invitation may stay, for a minute.
    fn stranger(&self, l: Arc<Link>, mut inbox: Inbox) {
        let expected = self.store.read(|c| circle::open_invites(c, self.now())).is_ok_and(|i| !i.is_empty()) || self.expects_stranger();
        if !expected { return l.close() }
        let n = self.arc();
        self.go(async move {
            let _ = timeout(Duration::from_secs(60), async { while let Some(i) = inbox.recv().await { if let LinkIn::Frame(f) = i { n.take_from_stranger(&f, &l); } } }).await;
            l.close();
        });
    }
    /// A direct link to someone who is not in a circle yet, for joining in person.
    pub(crate) async fn dial_stranger(&self, addrs: &[SocketAddr], key: &[u8; 32]) -> Option<Arc<Link>> {
        let lan = self.mem.lock().lan.clone()?;
        let (l, mut inbox) = lan.dial(addrs, key).await.ok()?;
        let l = Arc::new(l);
        let (n, k) = (self.arc(), l.clone());
        self.go(async move { while let Some(i) = inbox.recv().await { if let LinkIn::Frame(f) = i { n.take_from_stranger(&f, &k); } } });
        Some(l)
    }

    // -------------------------------------------------------------- presence in the local network
    /// Listens while the app is open or runs as a service; announces itself only in networks the owner trusts.
    pub(crate) fn refresh_lan(&self) {
        let (want, have) = { let m = self.mem.lock(); (matches!(m.net, Net::Wifi | Net::Wired) && (m.mode != Mode::Asleep || m.syncing > 0) && self.has_identity(), m.lan.is_some()) };
        if !want { return self.stop_lan() }
        if have { return self.advertise() }
        let n = self.arc();
        self.go(async move {
            let Ok(me) = n.me() else { return };
            let started = match Lan::start(&me.sign, PORT).await { Ok(l) => Ok(l), Err(_) => Lan::start(&me.sign, 0).await };
            let (lan, mut calls) = match started { Ok(l) => l, Err(e) => return log::warn!("no local network: {e}") };
            { let mut m = n.mem.lock(); if m.lan.is_some() { return } m.lan = Some(Arc::new(lan)); }
            n.advertise();
            n.dial_known();
            while let Some((l, inbox)) = calls.recv().await {
                let l = Arc::new(l);
                let known = n.store.read(|c| Ok(circle::peer_by_key(c, &l.peer_pk)?.is_some())).unwrap_or(false);
                if known { n.linked(l, inbox); } else { n.stranger(l, inbox); }
            }
        });
    }
    fn stop_lan(&self) {
        let (lan, gone) = {
            let mut m = self.mem.lock();
            let gone: Vec<Arc<Conn>> = m.conns.values().flatten().filter(|c| c.route() == "lan").cloned().collect();
            (m.lan.take(), gone)
        };
        for c in gone { self.drop_conn(&c); }
        if let Some(l) = lan { l.stop(); self.host.event(Event::Advertise { advert: None }); }
    }
    pub(crate) fn lan_addr(&self) -> Option<String> { let port = self.mem.lock().lan.as_ref()?.port; Some(format!("{}:{port}", self.local_ip()?)) }
    fn local_ip(&self) -> Option<std::net::IpAddr> { if self.cfg.plain { Some([127, 0, 0, 1].into()) } else { link::local_ip() } }
    /// The name and salt change every hour and with every network, so strangers cannot follow the phone.
    pub(crate) fn advertise(&self) {
        let Ok(me) = self.me() else { return };
        let port = { let m = self.mem.lock(); match (&m.lan, m.trusted_net) { (Some(l), true) => l.port, _ => { drop(m); self.host.event(Event::Advertise { advert: None }); return } } };
        let salt: [u8; 8] = ids::random();
        let tags = self.store.read(|c| {
            let mut v = vec![];
            for k in circle::circles(c)?.iter().filter(|k| k.has_secret()).take(30) { v.extend(derive::tag(&derive::EpochKeys::new(&k.secret, &k.id).lan(), &salt, &me.device)); }
            Ok(v)
        }).unwrap_or_default();
        let txt = HashMap::from([("v".into(), b"1".to_vec()), ("s".into(), salt.to_vec()), ("t".into(), tags)]);
        self.set_timer(Timer::Advert, self.now() + HOUR);
        self.host.event(Event::Advertise { advert: Some(LanAdvert { service: SERVICE.into(), name: hex(&ids::random::<6>()), port: port as i32, txt }) });
    }
    /// Phones whose last address is known may be here too, even where the router filters discovery.
    fn dial_known(&self) {
        let peers: HashSet<Id> = self.store.read(|c| Ok(circle::peers(c)?.into_iter().filter(|p| circle::endpoints(c, &p.device_id, "lan", 0, self.now()).is_ok_and(|a| !a.is_empty())).map(|p| p.device_id).collect())).unwrap_or_default();
        for d in peers { let n = self.arc(); self.go(async move { n.link_to(&d).await; }); }
    }
    pub(crate) fn via_stranger(via: &Via) -> Option<Arc<Link>> { match via { Via::Stranger(l) => Some(l.clone()), _ => None } }
}
/// Fixed, so a phone that hosts the hotspot can be found at its gateway address.
const PORT: u16 = 47_321;

//! WebRTC connections. The library lives in the app. This file decides when a connection is made, carries offers,
//! answers and candidates to the other phone, and turns the data channels into an ordinary link.
use crate::{api::*, links::{ch, tag_of, Channels, Conn}, node::*, recv::Msg};
use circle_crypto::handle::Class;
use circle_net::gateway;
use circle_proto::{frame, ids, pb, pb::signal::Kind, token, Body, Id, Message};
use circle_store::circle;
use std::{sync::Arc, time::Duration};
use tokio::{sync::oneshot, time::{sleep, timeout}};

#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq)]
pub enum RtcState { /** `relayed`: through a TURN server */ Connected { relayed: bool }, /** no packets for a while */ Interrupted, Closed }

/// One connection, from the first thought of it to its end.
pub(crate) struct Dial {
    pub peer: Id, /** This phone made the offer. */ pub first: bool, /** It belongs to a session. */ pub session: bool, relay_only: bool, send: Vec<Media>, receive: Vec<Media>,
    generation: u32, offer: Option<String>, answer: Option<String>, /** candidates that came before the library could take them */ early: Vec<String>, ready: bool, /** candidates of this phone, and how often the offer has gone out */ mine: Vec<String>, sent: u32,
    channels: Arc<Channels>, pub conn: Option<Arc<Conn>>, pub relayed: bool, since: u64,
}
const DIAL_MS: u64 = 20_000;
const IDLE_MS: u64 = 60_000;
/// So long without an answer means that the other phone did not hear the offer.
const MUTE_MS: u64 = 3_000;

#[uniffi::export]
impl Node {
    /// The library has made its offer or answer.
    pub fn rtc_local(&self, session: String, sdp: String) -> Res<()> {
        let k = id(&session)?;
        token::fingerprint(&sdp).ok_or(input("description without a fingerprint"))?;
        let (peer, first, generation, early) = {
            let mut m = self.mem.lock();
            let d = m.rtc.get_mut(&k).ok_or(missing("connection"))?;
            d.mine.clear();
            d.sent = 1;
            let early = if d.first { d.offer = Some(sdp.clone()); vec![] } else { (d.answer, d.ready) = (Some(sdp.clone()), true); std::mem::take(&mut d.early) };
            (d.peer, d.first, d.generation, early)
        };
        for candidate in early { self.rtc(&k, Rtc::Candidate { candidate }); }
        let z = frame::deflate(&sdp);
        self.signal(peer, &k, generation, if first { Kind::Offer(z) } else { Kind::Answer(z) }, None);
        if first { self.set_timer(Timer::Offer(k), self.now() + MUTE_MS); }
        Ok(())
    }
    /// A way to reach this phone. Empty: there are no more.
    pub fn rtc_candidate(&self, session: String, candidate: String) -> Res<()> {
        let k = id(&session)?;
        let (peer, generation) = { let mut m = self.mem.lock(); let d = m.rtc.get_mut(&k).ok_or(missing("connection"))?; if d.mine.len() < 40 && !candidate.is_empty() { d.mine.push(candidate.clone()); } (d.peer, d.generation) };
        self.signal(peer, &k, generation, if candidate.is_empty() { Kind::NoMoreCandidates(true) } else { Kind::Candidate(candidate) }, None);
        Ok(())
    }
    pub fn rtc_state(&self, session: String, state: RtcState) -> Res<()> {
        let k = id(&session)?;
        match state {
            RtcState::Connected { relayed } => {
                let again = self.mem.lock().rtc.get_mut(&k).and_then(|d| { d.relayed = relayed; d.channels.pause(false); d.conn.clone() });
                if let Some(c) = again { self.add_conn(&c); }
                let c = self.rtc_conn(&k).ok_or(missing("connection"))?;
                self.session_linked(&k, &c);
            }
            RtcState::Interrupted => {
                // Messages take another way until it is back.
                if let Some(d) = self.mem.lock().rtc.get(&k) { d.channels.pause(true); }
                self.session_lost(&k);
                // The side that made the first offer makes the next one, so both do not try at once.
                let again = { let mut m = self.mem.lock(); m.rtc.get_mut(&k).filter(|d| d.first).map(|d| { d.generation += 1; d.ready = false; (d.relay_only, d.send.clone(), d.receive.clone()) }) };
                if let Some((relay_only, send, receive)) = again { let n = self.arc(); self.go(async move { let servers = n.servers().await; n.rtc(&k, Rtc::Offer { servers, relay_only, send, receive, restart: true }); }); }
            }
            RtcState::Closed => self.rtc_close(&k),
        }
        Ok(())
    }
    /// Something came through a data channel.
    pub fn rtc_message(&self, session: String, channel: i32, data: Vec<u8>) -> Res<()> {
        let c = self.rtc_conn(&id(&session)?).ok_or(missing("connection"))?;
        c.touch();
        if ch::BLK.contains(&channel) { if let Some(x) = c.channels() { x.piece(&data); } return Ok(()) }
        let f = pb::Frame::decode(data.as_slice()).map_err(|_| input("frame"))?;
        self.take_from_link(&f, &c);
        Ok(())
    }
    /// How many bytes the library still holds for a channel. Report it whenever it falls below 256 KB.
    pub fn rtc_buffered(&self, session: String, channel: i32, bytes: i64) {
        let Ok(k) = id(&session) else { return };
        let c = self.mem.lock().rtc.get(&k).map(|d| d.channels.clone());
        if let Some(c) = c { c.buffered(channel, bytes.max(0) as usize); }
    }
}

impl Node {
    fn rtc(&self, k: &Id, step: Rtc) { self.host.event(Event::Rtc { session: hex(k), step }); }
    fn signal(&self, peer: Id, k: &Id, generation: u32, kind: Kind, wake: Option<Class>) {
        let circle = self.store.read(|c| Ok(circle::shared_circles(c, &peer)?.first().copied())).ok().flatten();
        self.live_soon(peer, circle, Body::Signal(pb::Signal { session_id: k.to_vec(), generation, kind: Some(kind) }), wake);
    }
    /// No answer yet. The other phone may be asleep, or its answer was lost: a push, and everything once more.
    pub(crate) fn offer_again(&self, k: &Id) {
        let now = self.now();
        let again = { let mut m = self.mem.lock(); m.rtc.get_mut(k).filter(|d| d.first && !d.ready && d.sent < 6).and_then(|d| { d.sent += 1; Some((d.peer, d.generation, d.offer.clone()?, d.mine.clone(), d.sent)) }) };
        let Some((peer, generation, offer, mine, sent)) = again else { return };
        let class = self.urgent_class(&peer);
        self.signal(peer, k, generation, Kind::Offer(frame::deflate(&offer)), (sent == 2).then_some(class));
        for c in mine { self.signal(peer, k, generation, Kind::Candidate(c), None); }
        self.set_timer(Timer::Offer(*k), now + MUTE_MS + 1_000 * sent as u64);
    }
    fn new_dial(&self, peer: Id, first: bool, session: bool, k: &Id, relay_only: bool, send: Vec<Media>, receive: Vec<Media>) -> Dial {
        Dial { peer, first, session, relay_only, send, receive, generation: 0, offer: None, answer: None, early: vec![], ready: false, mine: vec![], sent: 0, channels: Arc::new(Channels::new(*k, self.host.clone())), conn: None, relayed: false, since: self.now() }
    }
    /// Starts a connection from this side.
    pub(crate) fn rtc_open(&self, k: Id, peer: Id, session: bool, relay_only: bool, send: Vec<Media>, receive: Vec<Media>) {
        let d = self.new_dial(peer, true, session, &k, relay_only, send.clone(), receive.clone());
        self.mem.lock().rtc.insert(k, d);
        self.sooner(Timer::Idle, self.now() + DIAL_MS);
        let n = self.arc();
        self.go(async move { let servers = n.servers().await; n.rtc(&k, Rtc::Offer { servers, relay_only, send, receive, restart: false }); });
    }
    pub(crate) fn rtc_close(&self, k: &Id) {
        let Some(d) = self.mem.lock().rtc.remove(k) else { return };
        self.rtc(k, Rtc::Close);
        if let Some(c) = d.conn { self.drop_conn(&c); }
    }
    /// The link inside a connection. It exists as soon as both descriptions are known.
    fn rtc_conn(&self, k: &Id) -> Option<Arc<Conn>> {
        let me = self.me().ok()?.device;
        let c = {
            let mut m = self.mem.lock();
            let d = m.rtc.get_mut(k)?;
            if let Some(c) = &d.conn { return Some(c.clone()) }
            let binding = token::dtls_binding(&token::fingerprint(d.offer.as_deref()?)?, &token::fingerprint(d.answer.as_deref()?)?);
            let c = Arc::new(Conn::rtc(me, d.peer, binding, d.channels.clone(), self.number()));
            d.conn = Some(c.clone());
            c
        };
        self.add_conn(&c);
        Some(c)
    }

    /// Offers, answers and candidates from the other phone. They arrive sealed, so no relay can change a fingerprint.
    pub(crate) fn on_signal(&self, fx: &mut Fx, m: &Msg, s: &pb::Signal, family: bool) -> Res<()> {
        let (k, peer, generation) = (ids::id(&s.session_id).ok_or(input("session"))?, *m.dev(), s.generation);
        let sdp = |z: &[u8]| frame::inflate(z).filter(|t| token::fingerprint(t).is_some()).ok_or(input("description"));
        match s.kind.as_ref().ok_or(input("signal"))? {
            Kind::Offer(z) => {
                let sdp = sdp(z)?;
                // A session's offer is welcome only where this phone asked for that session. A plain data link may come from any phone of the circle.
                let what = match self.mem.lock().sessions.get(&k) {
                    Some(s) if s.peer == peer && !s.viewed => (true, s.guest, s.media_back(), s.media.clone()),
                    None if family => (false, false, vec![], vec![]),
                    _ => return Err(denied("a connection nobody asked for")),
                };
                fx.then(move |n| n.rtc_answer(k, peer, generation, sdp, what));
            }
            Kind::Answer(z) => {
                let sdp = sdp(z)?;
                fx.then(move |n| {
                    let ok = { let mut m = n.mem.lock(); match m.rtc.get_mut(&k) { Some(d) if d.first && d.peer == peer && d.generation == generation => { (d.answer, d.ready) = (Some(sdp.clone()), true); Some(std::mem::take(&mut d.early)) } _ => None } };
                    let Some(early) = ok else { return };
                    n.rtc(&k, Rtc::Accept { sdp });
                    for candidate in early { n.rtc(&k, Rtc::Candidate { candidate }); }
                });
            }
            Kind::Candidate(c) => {
                if c.len() > 500 { return Err(input("candidate")) }
                let c = c.clone();
                fx.then(move |n| {
                    let now = { let mut m = n.mem.lock(); match m.rtc.get_mut(&k) {
                        Some(d) if d.peer == peer && d.ready => true,
                        Some(d) if d.peer == peer => { if d.early.len() < 64 { d.early.push(c.clone()); } false }
                        // It overtook the offer.
                        None => { let v = m.early.entry(k).or_default(); if v.len() < 64 { v.push(c.clone()); } if m.early.len() > 20 { m.early.clear(); } false }
                        _ => false,
                    } };
                    if now { n.rtc(&k, Rtc::Candidate { candidate: c }); }
                });
            }
            Kind::NoMoreCandidates(_) => {}
        }
        Ok(())
    }
    fn rtc_answer(&self, k: Id, peer: Id, generation: u32, sdp: String, (session, relay_only, send, receive): (bool, bool, Vec<Media>, Vec<Media>)) {
        // The same offer again: the answer got lost on its way.
        let lost = self.mem.lock().rtc.get(&k).filter(|d| d.peer == peer && !d.first && d.generation == generation && d.offer.as_ref() == Some(&sdp)).map(|d| (d.answer.clone().filter(|_| d.ready), d.mine.clone()));
        if let Some((answer, mine)) = lost {
            if let Some(a) = answer { self.signal(peer, &k, generation, Kind::Answer(frame::deflate(&a)), None); for c in mine { self.signal(peer, &k, generation, Kind::Candidate(c), None); } }
            return
        }
        {
            let mut m = self.mem.lock();
            match m.rtc.get_mut(&k) {
                Some(d) if d.peer != peer || d.first || d.generation >= generation => return,
                Some(d) => { (d.offer, d.generation, d.ready) = (Some(sdp.clone()), generation, false); }
                None => {
                    if m.rtc.values().filter(|d| d.peer == peer && !d.session).count() >= 3 { return }
                    let mut d = self.new_dial(peer, false, session, &k, relay_only, send.clone(), receive.clone());
                    (d.offer, d.generation, d.early) = (Some(sdp.clone()), generation, m.early.remove(&k).unwrap_or_default());
                    m.rtc.insert(k, d);
                }
            }
        }
        self.sooner(Timer::Idle, self.now() + DIAL_MS);
        let n = self.arc();
        self.go(async move { let servers = n.servers().await; n.rtc(&k, Rtc::Answer { sdp, servers, relay_only, send, receive }); });
    }

    /// STUN shows a phone its own address; TURN carries what gets through no other way. Neither can read anything.
    pub(crate) async fn servers(&self) -> Vec<IceServer> {
        let mut v = vec![];
        if !self.cfg.stun.is_empty() { v.push(IceServer { urls: self.cfg.stun.clone(), username: String::new(), credential: String::new() }); }
        if self.cfg.gateway.is_empty() || self.mem.lock().net == Net::Offline { return v }
        let now = self.now();
        let known = self.mem.lock().turn.clone().filter(|t| t.1 > now + 10 * MINUTE);
        let turn = match known {
            Some(t) => Some(t.0),
            // Any handle of the family shows the gateway that a phone with this app is asking.
            None => match self.store.read(|c| {
                let own = self.handles(c).unwrap_or_default().into_iter().next();
                Ok(match own { None => circle::peers(c)?.iter().find_map(|p| [Class::Alert, Class::Silent].iter().find_map(|k| circle::push_handle(c, &p.device_id, *k as i32, now).ok().flatten())).map(|h| h.0).filter(|h| h.gateway == self.cfg.gateway), h => h })
            }).ok().flatten() {
                Some(h) => match timeout(Duration::from_secs(3), gateway::turn(&self.web, &self.cfg.gateway, &h.sealed)).await {
                    Ok(Ok(t)) if !t.urls.is_empty() => { let s = IceServer { urls: t.urls, username: t.username, credential: t.credential }; self.mem.lock().turn = Some((s.clone(), now + t.ttl_s as u64 * 1000)); Some(s) }
                    r => { log::debug!("no TURN: {r:?}"); None }
                },
                None => None,
            },
        };
        v.extend(turn);
        v
    }

    /// A direct link for anything too large or too lively for relays. Made now if there is none.
    pub(crate) async fn data_link(&self, dev: &Id) -> Option<Arc<Conn>> {
        if let Some(c) = self.conn(dev) { return Some(c) }
        let (tx, rx) = oneshot::channel();
        let (n, d) = (self.arc(), *dev);
        self.go(async move { let _ = tx.send(n.link_to(&d).await); });
        if let Ok(Ok(Some(c))) = timeout(Duration::from_millis(1_500), rx).await { return Some(c) }
        let now = self.now();
        let (online, running) = { let m = self.mem.lock(); (m.net != Net::Offline, m.rtc.values().any(|d| d.peer == *dev && d.conn.is_none() && now.saturating_sub(d.since) < DIAL_MS)) };
        if !online { return None }
        if !running { self.rtc_open(ids::random(), *dev, false, false, vec![], vec![]); }
        for _ in 0..DIAL_MS / 100 { sleep(Duration::from_millis(100)).await; if let Some(c) = self.conn(dev) { return Some(c) } }
        None
    }
    /// Closes connections that nobody uses, and those that never came about.
    pub(crate) fn close_idle(&self) {
        let now = self.now();
        let (gone, any) = {
            let m = self.mem.lock();
            let gone: Vec<Id> = m.rtc.iter().filter(|(k, d)| if d.session { !m.sessions.contains_key(*k) } else { match &d.conn { Some(c) => c.is_over() || c.idle_ms() > IDLE_MS, None => now.saturating_sub(d.since) > DIAL_MS } }).map(|x| *x.0).collect();
            (gone, !m.rtc.is_empty())
        };
        for k in gone { self.rtc_close(&k); }
        if any { self.set_timer(Timer::Idle, now + 15_000); }
    }
    /// Answers a request for a piece of a file on the channels made for it.
    pub(crate) fn answer_block(&self, c: &Arc<Conn>, msg_id: &[u8], r: pb::BlockRequest) {
        let (n, c, tag, index) = (self.arc(), c.clone(), tag_of(msg_id), r.index);
        self.go(async move { let d = n.serve_block(&c, r).await; if let Some(x) = c.channels() { let _ = x.give(tag, index, d).await; } });
    }
}

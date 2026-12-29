//! Getting messages out: the outbox for everything that must arrive, and a direct way for what only counts now.
use crate::{api::*, links::Conn, node::*, recv::Msg};
use circle_crypto::{handle::Class, nostr::prelude::PublicKey, relaybox};
use circle_net::{gateway::{self, Woken}, relay::Sent};
use circle_proto::{frame, pb, Body, Id, Message};
use circle_store::{circle, me, queue, queue::{Out, To}, ratchets, Db};
use std::{sync::Arc, time::Duration};
use tokio::{sync::oneshot, time::{sleep, timeout}};

/// How a message travels. `wake`: also send a push of this class, because the other phone may sleep.
#[derive(Clone)]
pub(crate) struct Post { pub prio: i64, pub merge: Option<String>, pub wake: Option<Class>, pub ttl_s: u32 }
impl Post {
    pub fn new(prio: i64) -> Self { Self { prio, merge: None, wake: None, ttl_s: 0 } }
    /// Keys, permissions, membership: early, and without a sound.
    pub fn control() -> Self { Self::new(queue::CONTROL).wake(Class::Silent) }
    pub fn normal() -> Self { Self::new(queue::NORMAL) }
    /// Worth a notification.
    pub fn alert() -> Self { Self::normal().wake(Class::Alert) }
    pub fn bulk() -> Self { Self::new(queue::BULK) }
    pub fn wake(mut self, c: Class) -> Self { self.wake = Some(c); self }
    /// A newer message with this key replaces one that has not left yet.
    pub fn merge(mut self, k: impl Into<String>) -> Self { self.merge = Some(k.into()); self }
    pub fn ttl(mut self, s: u32) -> Self { self.ttl_s = s; self }
}

/// Where an answer goes when the work goes on after the message has been handled.
#[derive(Clone)]
pub(crate) struct Back { pub to: Id, circle: Option<Id>, question: Vec<u8>, conn: Option<Arc<Conn>> }
impl Msg<'_> { pub fn back(&self) -> Back { Back { to: *self.dev(), circle: self.circle, question: self.env.msg_id.clone(), conn: self.conn.clone() } } }

/// A message on its way, with the copy for the process that a push wakes.
struct Parcel { out: Out, frame: pb::Frame, push: Option<(pb::PushHandle, Class, Vec<u8>)> }

const FLYING: usize = 32;
/// Nobody else picks up a message during this time.
const LEASE_MS: u64 = 45_000;
const RECEIPT: Duration = Duration::from_secs(5);

pub(crate) fn class(n: u8) -> Option<Class> { [Class::Location, Class::Silent, Class::Alert, Class::Critical, Class::Call].get(n.checked_sub(1)? as usize).copied() }

impl Node {
    // -------------------------------------------------------------- into the outbox
    pub(crate) fn post(&self, t: &Db, fx: &mut Fx, to: &Id, circle: Option<Id>, body: Body, p: Post) -> Res<Id> {
        let now = self.now();
        let env = pb::Envelope::new(circle, now, p.ttl_s, body);
        if env.encoded_len() > frame::MAX_RELAY_BODY { return Err(input("message too long")) }
        fx.pump = true;
        Ok(queue::push(t, &To::Device(*to), &env, p.prio, p.merge.as_deref(), p.wake.map_or(0, |c| c as u8), now)?)
    }
    /// One sealed copy for each phone of the circle, except those of people the owner blocked.
    pub(crate) fn post_circle(&self, t: &Db, fx: &mut Fx, circle: &Id, body: Body, p: Post) -> Res<()> {
        for d in circle::peers_of_circle(t, circle)? { if !circle::is_blocked(t, &d.user_id)? { self.post(t, fx, &d.device_id, Some(*circle), body.clone(), p.clone())?; } }
        Ok(())
    }
    /// The circle under which a message to this phone travels.
    pub(crate) fn shared(&self, t: &Db, to: &Id) -> Res<Option<Id>> { Ok(circle::shared_circles(t, to)?.first().copied()) }

    // -------------------------------------------------------------- out of the outbox
    pub(crate) fn pump(&self) -> Res<()> {
        let Ok(me) = self.me() else { return Ok(()) };
        loop {
            let now = self.now();
            match self.store.read(queue::next_due)? { None => return Ok(()), Some(t) if t > now => { self.set_timer(Timer::Pump, t); return Ok(()) } _ => {} }
            let room = FLYING.saturating_sub(self.mem.lock().flying);
            if room == 0 { return Ok(()) }                                             // the next one to land rings again
            let parcels = self.write_sync(|t, _| {
                let mut v = vec![];
                for o in queue::due(t, now, room as u32)? {
                    if o.expires_at <= now { queue::give_up(t, &o.msg_id)?; continue }
                    match part(t, || self.pack(t, &me.device, &o, now)) {
                        Ok(p) => { queue::lease(t, &o.msg_id, now + LEASE_MS)?; v.push(p); }
                        Err(e) => { log::debug!("not yet: kind {} {e}", o.kind); queue::retry(t, &o.msg_id, now)?; }
                    }
                }
                Ok(v)
            })?;
            self.mem.lock().flying += parcels.len();
            for p in parcels { let n = self.arc(); self.go(async move { n.deliver(p).await }); }
        }
    }
    fn pack(&self, t: &Db, me: &Id, o: &Out, now: u64) -> Res<Parcel> {
        let To::Device(to) = &o.to else { return Err(input("receiver")) };
        let handle = match class(o.wake) {
            Some(c) => circle::push_handle(t, to, c as i32, now)?.or(if c == Class::Critical { circle::push_handle(t, to, Class::Alert as i32, now)? } else { None }).map(|h| (h, c)),
            None => None,
        };
        // An extension has its own keys, so its copy is sealed for it alone, and only while the plain message is still there.
        let copy = match &handle { Some(((_, ep), _)) if *ep > 0 => queue::body(t, &o.msg_id)?.and_then(|e| ratchets::seal(t, 0, me, to, *ep, &e, now).ok()).map(|f| f.encode_to_vec()), _ => None };
        let frame = queue::seal(t, me, o, now)?;
        let push = handle.map(|((h, ep), c)| { let f = if ep == 0 { frame.encode_to_vec() } else { copy.unwrap_or_default() }; (h, c, if f.len() <= frame::MAX_PUSH { f } else { vec![] }) });
        Ok(Parcel { out: o.clone(), frame, push })
    }

    async fn deliver(self: Arc<Self>, p: Parcel) {
        let To::Device(to) = p.out.to.clone() else { return };
        let link = async { match self.conn(&to) { Some(c) => self.by_link(&c, &p).await, None => false } };
        let rest = async { tokio::join!(self.by_relay(&to, &p), self.by_push(&to, &p)).0 };
        // An emergency takes every route at once; anything else the cheapest that works.
        let done = if p.out.prio == queue::SOS { let (a, b) = tokio::join!(link, rest); a || b } else { link.await || rest.await };
        if !done { let _ = self.write(|t, _| Ok(queue::retry(t, &p.out.msg_id, self.now())?)); }
        self.mem.lock().flying -= 1;
        self.kick();
    }
    /// Counts only with a receipt, because a link may be dead without anyone knowing.
    async fn by_link(&self, c: &Conn, p: &Parcel) -> bool {
        let (tx, rx) = oneshot::channel();
        let mark = frame::mark(&p.frame);
        self.mem.lock().acks.insert(mark, tx);
        let ok = c.send(&p.frame, p.out.kind).await.is_ok() && matches!(timeout(RECEIPT, rx).await, Ok(Ok(())));
        self.mem.lock().acks.remove(&mark);
        if ok { let _ = self.write(|t, _| { queue::delivered(t, &p.out.msg_id, c.route(), 1, self.now())?; Ok(queue::acked(t, &[p.out.msg_id])?) }); self.landed(p, &c.peer, if c.route() == "lan" { "lan" } else { "webrtc" }); }
        ok
    }
    async fn by_relay(&self, to: &Id, p: &Parcel) -> bool {
        let go = || -> Res<_> {
            let now = self.now();
            let a = self.store.read(|c| {
                let had = queue::routes(c, &p.out.msg_id)?;
                Ok(address(c, to, now)?.map(|(pk, urls)| (pk, urls.len(), urls.into_iter().filter(|u| !had.contains(u)).collect::<Vec<_>>())).zip(me::relay_key(c, me::Use::Seal, now).ok()))
            })?;
            let ((pk, all, urls), seal) = a.ok_or(missing("address of that phone"))?;
            Ok((relaybox::mail(&seal, &pk, &p.frame, now / 1000).ok_or(input("frame"))?, all, urls))
        };
        if self.mem.lock().net == Net::Offline { return false }
        let (event, all, urls) = match go() { Ok(x) => x, Err(e) => { log::debug!("no relay route: {e}"); return false } };
        let need = all.min(2) as u32;
        let (mut done, mut some) = (false, false);
        for (url, r) in self.pool.publish(&urls, &event).await {
            match r { Sent::Ok => { some = true; done |= self.write(|t, _| Ok(queue::delivered(t, &p.out.msg_id, &url, need, self.now())?)).unwrap_or(false); } r => log::debug!("{url}: {r:?}") }
        }
        if some { self.landed(p, to, "nostr"); }
        done
    }
    async fn by_push(&self, to: &Id, p: &Parcel) -> bool {
        let Some((h, class, frame)) = &p.push else { return false };
        if self.mem.lock().pushed.contains(&p.out.msg_id) { return true }
        let ttl = ((p.out.expires_at.saturating_sub(self.now())) / 1000).min(86_400) as u32;
        let ok = self.push(to, h, *class, frame, None, ttl).await;
        if ok { let mut m = self.mem.lock(); if m.pushed.len() > 1000 { m.pushed.clear(); } m.pushed.insert(p.out.msg_id); drop(m); self.landed(p, to, "push"); }
        ok
    }
    pub(crate) async fn push(&self, to: &Id, h: &pb::PushHandle, class: Class, frame: &[u8], collapse: Option<&str>, ttl_s: u32) -> bool {
        match gateway::wake(&self.web, &h.gateway, &h.sealed, class, frame, collapse, ttl_s).await {
            Ok(Woken::Sent) => true,
            Ok(Woken::HandleDead) => {
                let _ = self.write(|t, fx| { circle::drop_endpoint(t, to, "push_handle", &h.encode_to_vec())?; self.ask_addresses(t, fx, to) });
                false
            }
            r => { log::debug!("push: {r:?}"); false }
        }
    }
    /// Notes for an open SOS which phone was reached how.
    fn landed(&self, p: &Parcel, to: &Id, channel: &str) {
        if p.out.prio != queue::SOS { return }
        let Some(k) = self.mem.lock().own_sos.as_ref().map(|s| s.id) else { return };
        let _ = self.write(|t, fx| { fx.changed(What::Safety); Ok(circle_store::safety::delivery(t, &k, channel, to, "sent", self.now(), None, None)?) });
    }

    // -------------------------------------------------------------- only worth something now
    pub(crate) async fn live(&self, to: &Id, circle: Option<Id>, body: Body, wake: Option<Class>) -> bool { self.live_env(to, pb::Envelope::new(circle, self.now(), 90, body), wake).await }
    /// Asks another phone something and waits for the answer.
    pub(crate) async fn ask(&self, to: &Id, body: Body, wake: Option<Class>, wait: Duration) -> Res<Body> {
        let circle = self.store.read(|c| Ok(circle::shared_circles(c, to)?.first().copied()))?;
        let env = pb::Envelope::new(circle, self.now(), (wait.as_secs() as u32).max(30), body);
        let (id, (tx, rx)) = (env.id().unwrap_or_default(), oneshot::channel());
        self.mem.lock().asks.insert(id, (*to, tx));
        let r = if self.live_env(to, env, wake).await { timeout(wait, rx).await.map_err(|_| Fail::Timeout).and_then(|r| r.map_err(|_| Fail::Offline)) } else { Err(Fail::Offline) };
        self.mem.lock().asks.remove(&id);
        r
    }
    /// Answers a question on the way it came, or through the relays.
    pub(crate) fn answer(&self, m: &Msg, body: Body) { self.reply(&m.back(), body); }
    pub(crate) fn reply(&self, b: &Back, body: Body) {
        let env = pb::Envelope { reply_to: b.question.clone(), ..pb::Envelope::new(b.circle, self.now(), 90, body) };
        let (n, to, conn) = (self.arc(), b.to, b.conn.clone());
        self.go(async move { if let Some(c) = conn && c.envelope(&env).await.is_ok() { return } n.live_env(&to, env, None).await; });
    }
    /// Passed on at once or not at all. With `wake`, a sleeping phone is woken and the message repeated.
    pub(crate) async fn live_env(&self, to: &Id, env: pb::Envelope, wake: Option<Class>) -> bool {
        if let Some(c) = self.conn(to) && c.envelope(&env).await.is_ok() { return true }
        if self.mem.lock().net == Net::Offline { return false }
        let now = self.now();
        let ready = self.write_sync(|t, _| {
            let me = self.me()?;
            let (pk, urls) = address(t, to, now)?.ok_or(missing("address of that phone"))?;
            let frame = ratchets::seal(t, 0, &me.device, to, 0, &env, now)?;
            let handle = match wake { Some(c) => circle::push_handle(t, to, c as i32, now)?.map(|(h, ep)| (h, ep, c)), None => None };
            let copy = match &handle { Some((_, ep, _)) if *ep > 0 => ratchets::seal(t, 0, &me.device, to, *ep, &env, now).ok(), _ => None };
            Ok((relaybox::live(&me::relay_key(t, me::Use::Seal, now)?, &pk, &frame, now / 1000).ok_or(input("frame"))?, urls, handle.map(|(h, _, c)| (h, c, copy.unwrap_or(frame).encode_to_vec()))))
        });
        let (event, urls, handle) = match ready { Ok(r) => r, Err(e) => { log::debug!("live: {e}"); return false } };
        let heard = |r: Vec<(String, Sent)>| r.iter().any(|x| x.1 == Sent::Ok);
        if heard(self.pool.publish(&urls, &event).await) { return true }
        let Some((h, class, frame)) = handle else { return false };
        // Nobody is listening: the push carries the message itself if it fits, and the relays are tried again meanwhile.
        let small = frame.len() <= frame::MAX_PUSH;
        if self.push(to, &h, class, if small { &frame } else { &[] }, None, 60).await && small { return true }
        for wait in [1_000, 2_000, 4_000, 8_000] { sleep(Duration::from_millis(wait)).await; if heard(self.pool.publish(&urls, &event).await) { return true } }
        false
    }
    pub(crate) fn live_soon(&self, to: Id, circle: Option<Id>, body: Body, wake: Option<Class>) { let n = self.arc(); self.go(async move { n.live(&to, circle, body, wake).await; }); }
}

/// Inbox key and relays of another phone.
pub(crate) fn address(c: &Db, to: &Id, now: u64) -> Result<Option<(PublicKey, Vec<String>)>, circle_store::StoreError> {
    let Some(pk) = circle::endpoints(c, to, "inbox_pk", 0, now)?.pop().and_then(|k| PublicKey::from_slice(&k).ok()) else { return Ok(None) };
    let mut urls: Vec<String> = circle::endpoints(c, to, "relay", 0, now)?.into_iter().filter_map(|u| String::from_utf8(u).ok()).collect();
    if urls.is_empty() { for k in circle::shared_circles(c, to)? { urls.extend(circle::circle_relays(c, &k)?); } urls.sort(); urls.dedup(); }
    if urls.is_empty() { urls = circle::relays(c)?.into_iter().map(|r| r.0).collect(); }
    Ok(Some((pk, urls)))
}

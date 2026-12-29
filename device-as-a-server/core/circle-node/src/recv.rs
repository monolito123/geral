//! What arrives, from any route: opened once, applied once, and stored together with the key it used.
use crate::{api::*, links::Conn, node::*};
use circle_crypto::{nostr::prelude::{Event as Mail, EventId, Keys}, relaybox};
use circle_net::{link::Link, relay::Incoming};
use circle_proto::{frame, ids, pb, pb::Cipher, Body, Id, Message};
use circle_store::{circle, circle::Peer, queue, ratchets, track, Db};
use std::sync::Arc;

#[derive(Clone)]
pub(crate) enum Via { Link(Arc<Conn>), /** A phone that is not in any circle yet. */ Stranger(Arc<Link>), Relay, Push, Ble }

/// A message with its sender, inside the transaction that opened it.
pub(crate) struct Msg<'a> { pub from: &'a Peer, pub env: &'a pb::Envelope, pub circle: Option<Id>, pub conn: Option<Arc<Conn>>, pub now: u64 }
impl Msg<'_> {
    /// The circle this message is about, if the sender belongs to it.
    pub fn circle(&self) -> Res<Id> { self.circle.ok_or(denied("circle")) }
    pub fn id(&self) -> Id { self.env.id().unwrap_or_default() }
    pub fn dev(&self) -> &Id { &self.from.device_id }
    pub fn user(&self) -> &Id { &self.from.user_id }
}

/// Mail that arrived while a relay was still catching up. Relays return it in random order.
#[derive(Clone)]
pub(crate) struct Late { at: u64, frame: pb::Frame, mail: Option<(Keys, EventId)> }

#[derive(PartialEq, Debug)]
enum Taken { Done, /** The key or the sender is not known yet. */ Wait, Bad }

#[uniffi::export]
impl Node {
    /// The sealed message inside a push, as it came (base64). Notices follow as events. Call `sync` afterwards if there is time.
    pub fn on_push(&self, message: String) {
        use base64::Engine;
        let Some(f) = base64::engine::general_purpose::STANDARD.decode(message).ok().and_then(|b| pb::Frame::decode(b.as_slice()).ok()) else { return };
        self.take(&f, &Via::Push);
    }
}

const SORT_MS: u64 = 3_000;
const WAITING: usize = 200;

impl Node {
    pub(crate) fn on_incoming(&self, i: Incoming) {
        match i {
            Incoming::Up { relay } => { self.mem.lock().catching.insert(relay); self.sooner(Timer::Sort, self.now() + SORT_MS); }
            Incoming::Event { event, .. } if event.kind.as_u16() == relaybox::SLOT => self.on_slot(&event),
            Incoming::Event { event, .. } => {
                let boxes = self.mem.lock().boxes.clone();
                let Some((key, (frame, at))) = boxes.into_iter().find_map(|k| relaybox::open(&k, &event).map(|f| (k, f))) else { return };
                let stored = event.kind.as_u16() == relaybox::MAILBOX;
                let l = Late { at, frame, mail: stored.then_some((key, event.id)) };
                let wait = { let mut m = self.mem.lock(); let w = stored && !m.catching.is_empty(); if w { m.late.push(l.clone()); } w };
                if !wait { self.take_late(l); }
            }
            Incoming::CaughtUp { relay, since_s } => self.relay_done(relay, since_s),
            Incoming::Down { relay, why } => { log::debug!("{relay} down: {why}"); self.relay_done(relay, 0); }
        }
    }
    fn relay_done(&self, relay: String, since_s: u64) {
        let all = { let mut m = self.mem.lock(); m.catching.remove(&relay); m.caught.insert(relay, since_s); m.catching.is_empty() };
        if all { self.flush_late(); }
    }
    /// Opens what was collected, oldest first, because a session keeps only forty skipped keys.
    pub(crate) fn flush_late(&self) {
        let (mut late, caught) = { let mut m = self.mem.lock(); m.catching.clear(); (std::mem::take(&mut m.late), m.caught.clone()) };
        late.sort_by_key(|l| l.at);
        for l in late { self.take_late(l); }
        let _ = self.write(|t, _| { for (url, s) in caught.iter().filter(|c| *c.1 > 0) { circle::relay_read(t, url, *s)?; } Ok(()) });
    }
    fn take_late(&self, l: Late) {
        match self.take(&l.frame, &Via::Relay) {
            Taken::Wait => { let mut m = self.mem.lock(); if m.waiting.len() >= WAITING { m.waiting.pop_front(); } m.waiting.push_back(l); }
            _ => if let Some(x) = l.mail { self.mem.lock().read.push(x); self.sooner(Timer::Shred, self.now() + 20_000); },
        }
    }
    /// New phones or keys became known: what waited for them may be readable now.
    pub(crate) fn retry_waiting(&self) { let w = std::mem::take(&mut self.mem.lock().waiting); for l in w { self.take_late(l); } }

    /// Asks the relays to forget what has been read.
    pub(crate) fn shred(&self) {
        let read = std::mem::take(&mut self.mem.lock().read);
        let Ok(relays) = self.store.read(circle::relays) else { return };
        let urls: Vec<String> = relays.into_iter().map(|r| r.0).collect();
        let mut keys: Vec<Keys> = vec![];
        for (k, _) in &read { if !keys.iter().any(|x| x.public_key() == k.public_key()) { keys.push(k.clone()); } }
        for k in keys {
            let ids: Vec<EventId> = read.iter().filter(|r| r.0.public_key() == k.public_key()).map(|r| r.1).collect();
            for some in ids.chunks(100) { if let Some(e) = relaybox::delete(&k, some, Self::real_now() / 1000) { let (n, urls) = (self.arc(), urls.clone()); self.go(async move { n.pool.publish(&urls, &e).await; }); } }
        }
    }

    /// The last known position of a phone.
    fn on_slot(&self, e: &Mail) {
        let pk = e.pubkey.to_bytes();
        let Some((key, _, dev)) = self.mem.lock().slots.get(&pk).cloned() else { return };
        if self.mem.lock().slot_seen.get(&pk) == Some(&e.id.to_bytes()) { return }
        let Some(frame) = relaybox::open_slot(&key, e) else { return };
        if frame.from_dev != dev || frame.cipher != Cipher::Megolm as i32 { return }
        if self.take(&frame, &Via::Relay) == Taken::Wait { let mut m = self.mem.lock(); m.waiting.retain(|w| w.mail.is_some() || w.frame.from_dev != dev); m.waiting.push_back(Late { at: e.created_at.as_secs(), frame, mail: None }); }
        self.mem.lock().slot_seen.insert(pk, e.id.to_bytes());
    }

    // -------------------------------------------------------------- one frame
    fn take(&self, f: &pb::Frame, via: &Via) -> Taken {
        let from = ids::id(&f.from_dev);
        let r = match Cipher::try_from(f.cipher) {
            Ok(Cipher::Invite) => self.take_invite(f, via),
            _ if matches!(via, Via::Stranger(_)) => return Taken::Bad,
            Ok(Cipher::Direct) => self.take_plain(f, via),
            _ => self.take_sealed(f, via),
        };
        let Err(e) = r else { return Taken::Done };
        log::debug!("frame from {} by cipher {}: {e}", from.map(|d| hex(&d[..3])).unwrap_or_default(), f.cipher);
        match (&e, from) {
            (Fail::NotFound { what }, Some(_)) if what == "phone" || what == "broadcast key" => Taken::Wait,
            (Fail::NotFound { .. } | Fail::Storage { .. }, Some(d)) if matches!(Cipher::try_from(f.cipher), Ok(Cipher::Olm | Cipher::OlmPrekey)) => { self.heal(&d); Taken::Bad }
            _ => Taken::Bad,
        }
    }
    /// A frame from a direct link. The other side repeats it elsewhere unless it gets a receipt.
    pub(crate) fn take_from_link(&self, f: &pb::Frame, c: &Arc<Conn>) {
        let done = self.take(f, &Via::Link(c.clone())) == Taken::Done;
        if done && !matches!(Cipher::try_from(f.cipher), Ok(Cipher::Direct | Cipher::Invite)) {
            let (n, c, body) = (self.arc(), c.clone(), Body::Receipt(pb::Receipt { frames: vec![frame::mark(f).to_vec()] }));
            self.go(async move { let _ = c.envelope(&pb::Envelope::new(None, n.now(), 0, body)).await; });
        }
    }
    pub(crate) fn take_from_stranger(&self, f: &pb::Frame, l: &Arc<Link>) { self.take(f, &Via::Stranger(l.clone())); }

    /// Plain messages exist only inside a link whose peer has proven its key.
    fn take_plain(&self, f: &pb::Frame, via: &Via) -> Res<()> {
        let Via::Link(c) = via else { return Err(denied("plain message outside a link")) };
        let env = pb::Envelope::decode(f.ct.as_slice()).map_err(|_| input("message"))?;
        if let Some(Body::Receipt(r)) = &env.body {
            let mut m = self.mem.lock();
            for x in r.frames.iter().filter_map(|x| ids::id(x)) { if let Some(tx) = m.acks.remove(&x) { let _ = tx.send(()); } }
            return Ok(())
        }
        self.write(|t, fx| { let p = circle::peer(t, &c.peer)?.ok_or(missing("phone"))?; self.apply(t, fx, &p, &env, via) })
    }
    fn take_sealed(&self, f: &pb::Frame, via: &Via) -> Res<()> {
        let from = ids::id(&f.from_dev).ok_or(input("sender"))?;
        if let Via::Link(c) = via && c.peer != from { return Err(denied("sender")) }
        let now = self.now();
        self.write_sync(|t, fx| {
            // A push may overtake older mail. It is read without moving the ratchet, and the mail does it later.
            let (from, env) = if matches!(via, Via::Push) { ratchets::peek(t, 0, f, now)? } else {
                if !queue::first_time(t, &frame::mark(f), &from, now)? { return Ok(()) }
                ratchets::open(t, 0, f, now)?
            };
            let p = circle::peer(t, &from)?.ok_or(missing("phone"))?;
            // The key step stays even if the message makes no sense, or the same bytes would fail again for ever.
            let mut own = Fx::default();
            match part(t, || self.apply(t, &mut own, &p, &env, via)) { Ok(()) => fx.join(own), Err(e) => log::info!("message {} from {}: {e}", env.body.as_ref().map_or(0, circle_proto::kind), p.label) }
            Ok(())
        })
    }
    /// The session with a phone is broken: start a new one and ask it to do the same.
    fn heal(&self, dev: &Id) {
        let now = self.now();
        if !self.mem.lock().once(dev, "heal", HOUR, now) { return }
        let _ = self.write_sync(|t, fx| { ratchets::renew(t, dev, 0, now)?; self.ask_addresses(t, fx, dev) });
    }

    fn apply(&self, t: &Db, fx: &mut Fx, p: &Peer, env: &pb::Envelope, via: &Via) -> Res<()> {
        let now = self.now();
        let id = env.id().ok_or(input("message id"))?;
        if env.expired(now) || !queue::first_time(t, &id, &p.device_id, now)? { return Ok(()) }
        circle::seen(t, &p.device_id, now)?;
        let Some(body) = &env.body else { return Ok(()) };                              // from a newer version
        let shared = circle::shared_circles(t, &p.device_id)?;
        let conn = match via { Via::Link(c) => Some(c.clone()), _ => None };
        let m = Msg { from: p, env, circle: ids::id(&env.circle_id).filter(|c| shared.contains(c)), conn, now };
        if let Some(q) = ids::id(&env.reply_to) {
            let waiting = { let mut mem = self.mem.lock(); if mem.asks.get(&q).is_some_and(|a| a.0 == p.device_id) { mem.asks.remove(&q) } else { None } };
            if let Some((_, tx)) = waiting { let _ = tx.send(body.clone()); return Ok(()) }
        }
        // The log and keys come first: they decide who the sender is.
        match body {
            Body::CircleEntry(e) => return self.on_entry(t, fx, &m, e),
            Body::Endpoints(e) => return self.on_addresses(t, fx, &m, e),
            _ => {}
        }
        if circle::is_blocked(t, &p.user_id)? { return Ok(()) }
        let family = !shared.is_empty();
        match body {
            // These may also come from a guest in a support session.
            Body::SessionRequest(r) => self.on_session_request(t, fx, &m, r, family),
            Body::SessionGrant(g) => self.on_grant(t, fx, &m, g),
            Body::SessionOpen(o) => self.on_session_open(t, fx, &m, o),
            Body::SessionReady(r) => self.on_session_ready(t, fx, &m, r),
            Body::SessionEnd(e) => self.on_session_end(t, fx, &m, e),
            Body::Signal(s) => self.on_signal(fx, &m, s, family),
            Body::Input(e) => self.on_input(fx, &m, e),
            Body::Stroke(s) => self.on_stroke(fx, &m, s),
            Body::MediaControl(c) => self.on_media_control(fx, &m, c),
            _ if !family => Err(denied("not in a circle")),
            Body::GroupKey(k) => { ratchets::add_group_key(t, &m.circle()?, m.dev(), k, now)?; fx.then(|n| n.retry_waiting()); Ok(()) }
            // Everything below is about the sender itself, or a place of the circle.
            Body::Location(b) => self.on_location(t, fx, &m, b),
            Body::Live(l) => self.on_live(t, fx, &m, l),
            Body::HistoryWant(w) => self.on_history_want(t, fx, &m, w),
            Body::HistoryPurge(p) => { track::purge_author(t, m.dev(), p.up_to_seq)?; fx.changed(What::Trips); Ok(()) }
            Body::Trip(x) => self.on_trip(t, fx, &m, x),
            Body::Sharing(s) => self.on_sharing(t, fx, &m, s),
            Body::Health(h) => self.on_health(t, fx, &m, h),
            Body::Place(d) => self.on_place(t, fx, &m, d),
            Body::PlaceWatch(w) => self.on_place_watch(t, fx, &m, w),
            Body::PlaceEvent(e) => self.on_place_event(t, fx, &m, e),
            Body::Sos(s) => self.on_sos(t, fx, &m, s),
            Body::SosReply(r) => self.on_sos_reply(t, fx, &m, r),
            Body::SosClip(c) => self.on_sos_clip(t, fx, &m, c),
            Body::CheckIn(c) => self.on_check_in(t, fx, &m, c),
            Body::Escort(e) => self.on_escort(t, fx, &m, e),
            Body::IceCard(c) => self.on_ice(t, fx, &m, c),
            Body::AuditHead(h) => self.on_audit_head(t, fx, &m, h),
            Body::Clip(c) => self.on_clip(t, fx, &m, c),
            Body::Url(u) => self.on_url(t, fx, &m, u),
            Body::Notif(n) => self.on_notif(t, fx, &m, n),
            Body::NotifAction(a) => self.on_notif_action(t, fx, &m, a),
            Body::SmsPage(q) => self.on_sms_page(t, fx, &m, q),
            Body::SmsSend(s) => self.on_sms_send(t, fx, &m, s),
            Body::Ring(r) => self.on_ring(t, fx, &m, r),
            Body::Lock(l) => self.on_lock(t, fx, &m, l),
            Body::VaultWipe(w) => self.on_wipe(t, fx, &m, w),
            Body::Setting(s) => self.on_setting(t, fx, &m, s),
            Body::Diag(_) => self.on_diag(t, fx, &m),
            Body::AppList(_) => self.on_app_list(t, fx, &m),
            Body::CatalogQuery(q) => self.on_catalog(t, fx, &m, q),
            Body::FileOp(o) => self.on_file_op(t, fx, &m, o),
            Body::PreviewRequest(r) => self.on_preview(t, fx, &m, r),
            Body::TransferOffer(o) => self.on_offer(t, fx, &m, o),
            Body::TransferReply(r) => self.on_transfer_reply(t, fx, &m, r),
            Body::BlockRequest(r) => { let (c, id, r) = (m.conn.clone().ok_or(denied("outside a link"))?, m.env.msg_id.clone(), r.clone()); fx.then(move |n| n.answer_block(&c, &id, r)); Ok(()) }
            b => { log::debug!("nothing to do for message {}", circle_proto::kind(b)); Ok(()) }
        }
    }
}

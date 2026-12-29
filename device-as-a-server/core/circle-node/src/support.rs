//! Helping someone outside the circle, once. Twelve digits read aloud, or a QR code, become a key that both phones
//! share. Under it they swap certificates; from there on it is a session like any other, with fewer rights.
use crate::{api::*, node::*, people::mailbox_keys, recv::Via};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD as B64, Engine};
use circle_crypto::{nostr::prelude::{Keys, PublicKey}, relaybox, support::{Code, Run, MAX_RUNS, WINDOW_MS}};
use circle_proto::{frame, ids, invite::Shared, pb, sign, Body, Id, Message};
use circle_store::{audit, circle, me, misc, Db};
use serde_json::json;
use std::time::Duration;
use tokio::{sync::mpsc, time::timeout};

/// Shown on the phone that needs help. Works once, for ten minutes.
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct SupportCode { /** three groups of four digits to read aloud */ pub digits: String, /** for a QR code */ pub link: String, pub control: bool, pub until_ms: i64 }

const LINK: &str = "circle1://help#";
const QR: &[u8] = b"circle/1 support qr";
/// Marks the messages that are sent before there is a key.
const OPEN: [u8; 8] = *b"circle/h";
const MAX_STARTS: u32 = 12;
/// How long a guest stays known after the last session, so that the goodbye arrives.
const LINGER_MS: u64 = 2 * MINUTE;

pub(crate) struct Helped { digits: Code, link: String, qr: Shared, pub boxes: Vec<Keys>, until: u64, scopes: Vec<String>, runs: Vec<Exchange>, starts: u32, wrong: u32, /** the code is used up: who came, and the answer in case it got lost */ done: Option<(Id, pb::Frame, PublicKey)> }
struct Exchange { reply: [u8; 32], start: Vec<u8>, answer: Vec<u8>, key: Shared }
pub(crate) struct Helping { pub keys: Keys, steps: mpsc::UnboundedSender<Step>, key: Option<Shared> }
enum Step { Answer(Vec<u8>), Wrong, Hello(Id, pb::SupportHello) }

fn open_frame(step: u8, parts: &[&[u8]]) -> pb::Frame { pb::Frame { version: circle_proto::VERSION, from_dev: ids::random::<16>().to_vec(), session: OPEN.to_vec(), cipher: pb::Cipher::Invite as i32, ct: [&[step][..], &parts.concat()].concat(), ..Default::default() } }
fn to(pk: &[u8]) -> Res<PublicKey> { PublicKey::from_slice(pk).map_err(|_| input("address")) }

#[uniffi::export]
impl Node {
    /// Shows a code for one helper from outside the circle. That person may then ask to see the screen, draw on it and
    /// talk; with `control` also to touch it. Every request still needs a tap here.
    pub fn open_support(&self, control: bool) -> Res<SupportCode> {
        self.me()?;
        let (now, digits, secret) = (self.now(), Code::random(), ids::random::<32>());
        let until = now + WINDOW_MS;
        let qr = Shared::new(&secret, QR);
        let link = format!("{LINK}{}", B64.encode(pb::Invite { secret: secret.to_vec(), relays: self.support_relays(), until_ms: until, ..Default::default() }.encode_to_vec()));
        // Clocks differ a little, and the window may turn while the digits are read out.
        let boxes = [now - WINDOW_MS, now, now + WINDOW_MS].iter().map(|t| digits.mailbox(*t)).chain([mailbox_keys(&qr)?]).collect();
        let scopes = ["annotate", "screen.control", "screen.view", "voice.call"].iter().filter(|s| control || **s != "screen.control").map(|s| s.to_string()).collect();
        self.mem.lock().helped = Some(Helped { digits, link, qr, boxes, until, scopes, runs: vec![], starts: 0, wrong: 0, done: None });
        self.write(|t, fx| { audit::append(t, now, None, None, "support_open", json!({ "control": control }))?; fx.wants = true; fx.changed(What::Sessions); Ok(()) })?;
        self.sooner(Timer::Guests, until);
        self.support_code().ok_or(missing("code"))
    }
    /// The code, as long as it can still be used.
    pub fn support_code(&self) -> Option<SupportCode> {
        let now = self.now();
        self.mem.lock().helped.as_ref().filter(|h| h.until > now && h.done.is_none()).map(|h| SupportCode { digits: h.digits.show(), link: h.link.clone(), control: h.scopes.iter().any(|s| s == "screen.control"), until_ms: h.until as i64 })
    }
    pub fn close_support(&self) {
        if self.mem.lock().helped.take().is_none() { return }
        self.refresh_wants();
        self.host.event(Event::Changed { what: What::Sessions });
    }
}

#[uniffi::export(async_runtime = "tokio")]
impl Node {
    /// Twelve digits, or the text of a scanned code. Returns the session once the request is on its way; what follows
    /// arrives as events, as after `request_session`. Refused with "code" if the digits are wrong.
    pub async fn help_with_code(&self, code: String, reason: String) -> Res<String> {
        let me = self.me()?;
        let (tx, mut rx) = mpsc::unbounded_channel();
        let (keys, _end) = (Keys::generate(), Ends(self));
        let reply = keys.public_key().to_bytes();
        let hello = pb::Envelope::new(None, self.now(), 0, Body::SupportHello(self.write(|t, _| self.hello(t, vec![]))?));
        let start = |key: Option<Shared>| { self.mem.lock().helping = Some(Helping { keys: keys.clone(), steps: tx.clone(), key }); self.refresh_wants(); };
        let (mailbox, proof, urls) = if let Some(l) = code.trim().strip_prefix(LINK) {
            let i = B64.decode(l).ok().and_then(|b| pb::Invite::decode(b.as_slice()).ok()).filter(|i| i.secret.len() == 32 && !i.relays.is_empty()).ok_or(input("code"))?;
            if i.until_ms < self.now() { return Err(Fail::Refused { why: "expired".into() }) }
            let key = Shared::new(&i.secret, QR);
            start(Some(key.clone()));
            (mailbox_keys(&key)?.public_key(), key.seal(me.device, false, &hello), i.relays)
        } else {
            let (code, urls) = (Code::parse(&code).ok_or(input("twelve digits"))?, self.support_relays());
            let run = Run::new(&code, false);
            start(None);
            let (first, mailbox) = (open_frame(1, &[&reply, &run.message]), code.mailbox(self.now()).public_key());
            let Step::Answer(theirs) = self.repeat(&urls, &mailbox, &first, &mut rx, |s| matches!(s, Step::Answer(_))).await? else { return Err(Fail::Timeout) };
            let key = run.finish(&theirs).ok_or(input("exchange"))?;
            start(Some(key.clone()));
            (mailbox, open_frame(3, &[&reply, &key.seal(me.device, false, &hello).encode_to_vec()]), urls)
        };
        match self.repeat(&urls, &mailbox, &proof, &mut rx, |s| !matches!(s, Step::Answer(_))).await? {
            Step::Hello(dev, h) => { let scopes = h.scopes.clone(); self.write_sync(|t, fx| self.admit(t, fx, &dev, &h, scopes.clone()))?; self.start_request(dev, scopes, reason, true) }
            _ => Err(Fail::Refused { why: "code".into() }),
        }
    }
}
/// Whatever way the attempt ends, this phone stops listening for answers.
struct Ends<'a>(&'a Node);
impl Drop for Ends<'_> { fn drop(&mut self) { self.0.mem.lock().helping = None; self.0.refresh_wants(); } }

impl Node {
    fn support_relays(&self) -> Vec<String> { self.cfg.relays.iter().take(4).cloned().collect() }
    pub(crate) fn support_wants(&self, relays: &mut Vec<(String, u64)>, boxes: &mut Vec<Keys>) {
        let m = self.mem.lock();
        let mut own: Vec<Keys> = m.helped.iter().flat_map(|h| h.boxes.iter().cloned()).chain(m.helping.iter().map(|h| h.keys.clone())).collect();
        if own.is_empty() { return }
        boxes.append(&mut own);
        for u in self.support_relays() { if !relays.iter().any(|r| r.0 == u) { relays.push((u, 0)); } }
    }
    fn support_mail(&self, to: PublicKey, f: pb::Frame) {
        let (n, urls) = (self.arc(), self.support_relays());
        self.go(async move { if let Some(e) = relaybox::mail(&Keys::generate(), &to, &f, n.now() / 1000) { n.pool.publish(&urls, &e).await; } });
    }
    /// Sends the same step again every five seconds, until there is an answer to it.
    async fn repeat(&self, urls: &[String], to: &PublicKey, f: &pb::Frame, rx: &mut mpsc::UnboundedReceiver<Step>, wanted: impl Fn(&Step) -> bool) -> Res<Step> {
        for _ in 0..6 {
            let e = relaybox::mail(&Keys::generate(), to, f, self.now() / 1000).ok_or(input("frame"))?;
            let sent = self.pool.publish(urls, &e);
            let answer = timeout(Duration::from_secs(5), async { let (_, s) = tokio::join!(sent, async { loop { match rx.recv().await { Some(s) if wanted(&s) => return Some(s), None => return None, _ => {} } } }); s });
            if let Ok(Some(s)) = answer.await { return Ok(s) }
        }
        Err(Fail::Timeout)
    }
    /// What the other side needs to know, under the shared key.
    fn hello(&self, t: &Db, scopes: Vec<String>) -> Res<pb::SupportHello> {
        let now = self.now();
        let mut a = me::account(t)?;
        let one_time_key = a.one_time_keys(1).pop().ok_or(missing("key"))?;
        me::save_account(t, &a)?;
        let mut relays: Vec<String> = circle::relays(t)?.into_iter().map(|r| r.0).take(3).collect();
        for r in self.support_relays() { if !relays.contains(&r) { relays.push(r); } }
        Ok(pb::SupportHello { cert: Some(self.my_cert(t)?), display_name: misc::get(t, "name")?.unwrap_or_default(), one_time_key, inbox_pk: me::relay_key(t, me::Use::Inbox, now)?.public_key().to_bytes().to_vec(), relays, scopes })
    }
    /// The other person is known now, for a while. The certificate shows that their phone and their name belong to one key.
    fn admit(&self, t: &Db, fx: &mut Fx, dev: &Id, h: &pb::SupportHello, scopes: Vec<String>) -> Res<()> {
        let cert = h.cert.as_ref().and_then(sign::check_cert).ok_or(input("certificate"))?;
        if cert.device_id != *dev || *dev == self.me()?.device { return Err(denied("sender")) }
        let now = self.now();
        circle::add_guest(t, &cert, h.display_name.trim().chars().take(40).collect::<String>().as_str())?;
        circle::save_endpoint_info(t, dev, &pb::EndpointInfo { inbox_pk: h.inbox_pk.clone(), relays: h.relays.clone(), one_time_keys: vec![h.one_time_key.clone()], ..Default::default() }, now)?;
        let dev = *dev;
        fx.then(move |n| { n.mem.lock().guests.insert(dev, (scopes, now + WINDOW_MS)); n.sooner(Timer::Guests, now + WINDOW_MS); });
        Ok(())
    }

    // -------------------------------------------------------------- what arrives
    pub(crate) fn take_support(&self, f: &pb::Frame, _: &Via) -> Res<()> {
        if f.session == OPEN {
            let (step, rest) = f.ct.split_first().ok_or(input("step"))?;
            return match step { 1 => self.on_start(rest), 2 => self.help_step(Step::Answer(rest.to_vec())), 3 => self.on_proof(rest), 4 => self.help_step(Step::Wrong), _ => Err(input("step")) }
        }
        let (dev, now) = (ids::id(&f.from_dev).ok_or(input("sender"))?, self.now());
        let (qr, mine) = { let m = self.mem.lock(); (m.helped.as_ref().filter(|h| h.until > now).map(|h| h.qr.clone()), m.helping.as_ref().and_then(|h| h.key.clone())) };
        if let Some(k) = qr.filter(|k| f.session == k.tag()) { let env = k.open(false, f).ok_or(denied("code"))?; return self.on_helper(&dev, &env, &k) }
        if let Some(k) = mine.filter(|k| f.session == k.tag()) && let Some(Body::SupportHello(h)) = k.open(true, f).ok_or(denied("code"))?.body { return self.help_step(Step::Hello(dev, h)) }
        Err(denied("unknown key"))
    }
    fn help_step(&self, s: Step) -> Res<()> { self.mem.lock().helping.as_ref().ok_or(missing("attempt"))?.steps.send(s).map_err(|_| Fail::Timeout) }
    /// A helper typed twelve digits, of which the first six were right. Answering tells them nothing about the rest.
    fn on_start(&self, b: &[u8]) -> Res<()> {
        let ((reply, start), now) = (b.split_first_chunk::<32>().ok_or(input("start"))?, self.now());
        let answer = {
            let mut m = self.mem.lock();
            let h = m.helped.as_mut().filter(|h| h.until > now && h.done.is_none()).ok_or(denied("no code"))?;
            match h.runs.iter().find(|r| r.reply == *reply && r.start == start) {
                Some(r) => r.answer.clone(),
                None => {
                    if h.starts >= MAX_STARTS { return Err(denied("too many tries")) }
                    h.starts += 1;
                    let run = Run::new(&h.digits, true);
                    let answer = run.message.clone();
                    h.runs.push(Exchange { reply: *reply, start: start.to_vec(), answer: answer.clone(), key: run.finish(start).ok_or(input("exchange"))? });
                    answer
                }
            }
        };
        self.support_mail(to(reply)?, open_frame(2, &[&answer]));
        Ok(())
    }
    /// The helper's certificate, readable only if the last six digits were right as well. Each exchange allows one try.
    fn on_proof(&self, b: &[u8]) -> Res<()> {
        let ((reply, sealed), now) = (b.split_first_chunk::<32>().ok_or(input("proof"))?, self.now());
        let f = pb::Frame::decode(sealed).map_err(|_| input("proof"))?;
        let dev = ids::id(&f.from_dev).ok_or(input("sender"))?;
        let r = {
            let mut m = self.mem.lock();
            let h = m.helped.as_mut().filter(|h| h.until > now).ok_or(denied("no code"))?;
            let i = h.runs.iter().position(|r| r.reply == *reply).ok_or(missing("exchange"))?;
            match h.runs[i].key.open(false, &f) { Some(env) => Ok((env, h.runs[i].key.clone())), None => { h.runs.remove(i); h.wrong += 1; Err(h.wrong) } }
        };
        match r {
            Ok((env, key)) => self.on_helper(&dev, &env, &key),
            Err(wrong) => {
                self.support_mail(to(reply)?, open_frame(4, &[]));
                self.write(|t, fx| {
                    audit::append(t, now, None, None, "wrong_code", json!({ "tries": wrong, "from": "outside" }))?;
                    if wrong >= MAX_RUNS { fx.notify(Notice::new(NoticeKind::WrongCode, Level::Urgent, "support".into(), now)); fx.then(|n| n.close_support()); }
                    Ok(())
                })
            }
        }
    }
    /// The code is used up. The same helper gets the same answer again if it was lost.
    fn on_helper(&self, dev: &Id, env: &pb::Envelope, key: &Shared) -> Res<()> {
        let Some(Body::SupportHello(h)) = &env.body else { return Err(input("hello")) };
        let (scopes, done) = { let m = self.mem.lock(); let h = m.helped.as_ref().ok_or(denied("no code"))?; (h.scopes.clone(), h.done.clone()) };
        if let Some((who, f, back)) = done { if who == *dev { self.support_mail(back, f); return Ok(()) } return Err(denied("code already used")) }
        let (back, me) = (to(&h.inbox_pk)?, self.me()?);
        let mine = self.write_sync(|t, fx| {
            self.admit(t, fx, dev, h, scopes.clone())?;
            audit::append(t, self.now(), Some(dev), None, "support_joined", json!({ "name": h.display_name.chars().take(40).collect::<String>(), "scopes": scopes }))?;
            self.hello(t, scopes.clone())
        })?;
        let f = key.seal(me.device, true, &pb::Envelope::new(None, self.now(), 0, Body::SupportHello(mine)));
        debug_assert!(frame::with_len(&f).len() < frame::MAX_RELAY_BODY);
        if let Some(h) = &mut self.mem.lock().helped { h.done = Some((*dev, f.clone(), back)); }
        self.support_mail(back, f);
        self.host.event(Event::Changed { what: What::Sessions });
        Ok(())
    }

    // -------------------------------------------------------------- guests come and go
    pub(crate) fn offered_to(&self, dev: &Id) -> Option<Vec<String>> { let now = self.now(); self.mem.lock().guests.get(dev).filter(|g| g.1 > now).map(|g| g.0.clone()) }
    /// A session with a guest is over.
    pub(crate) fn guest_leaves(&self, dev: &Id) {
        let at = self.now() + LINGER_MS;
        if let Some(g) = self.mem.lock().guests.get_mut(dev) { *g = (vec![], at); }
        self.sooner(Timer::Guests, at);
    }
    pub(crate) fn guests_leave(&self) -> Res<()> {
        let now = self.now();
        let (gone, next, code) = {
            let mut m = self.mem.lock();
            let busy: Vec<Id> = m.sessions.values().filter(|s| s.guest).map(|s| s.peer).collect();
            let gone: Vec<Id> = m.guests.iter().filter(|g| g.1.1 <= now && !busy.contains(g.0)).map(|g| *g.0).collect();
            for g in &gone { m.guests.remove(g); }
            (gone, m.guests.values().map(|g| g.1.max(now + MINUTE)).chain(m.helped.as_ref().map(|h| h.until)).filter(|t| *t > now).min(), m.helped.as_ref().is_some_and(|h| h.until <= now))
        };
        if code { self.close_support(); }
        if let Some(t) = next { self.set_timer(Timer::Guests, t); }
        if gone.is_empty() { return Ok(()) }
        self.write(|t, _| { for g in &gone { if circle::shared_circles(t, g)?.is_empty() { circle::remove_guest(t, Some(g))?; } } Ok(()) })
    }
}

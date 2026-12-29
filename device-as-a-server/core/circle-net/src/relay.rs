//! A small Nostr client made for mailboxes: it logs in with several keys at once and reports what a relay says about
//! each message, including "no one was listening". Every relay runs on its own, so a slow one delays nobody.
use crate::{dial::{Url, Web}, NetError, Result};
use circle_crypto::nostr::prelude::{Event, EventBuilder, FinalizeEvent, Keys, Kind, Tag, Timestamp};
use futures_util::{SinkExt, StreamExt};
use parking_lot::Mutex;
use serde_json::{json, Value};
use std::{collections::{HashMap, HashSet, VecDeque}, sync::Arc, time::{Duration, SystemTime, UNIX_EPOCH}};
use tokio::{sync::{mpsc, oneshot, watch}, time::{interval, sleep, timeout, Instant}};
use tokio_tungstenite::{tungstenite::{protocol::WebSocketConfig, Message}, WebSocketStream};

const CONNECT: Duration = Duration::from_secs(12);
const ANSWER: Duration = Duration::from_secs(15);
const PING: Duration = Duration::from_secs(25);
const SILENT: Duration = Duration::from_secs(60);
const MAX_MESSAGE: usize = 256 * 1024;
/// Senders date their wraps back by up to two days, so reading starts that much earlier.
const OVERLAP_S: u64 = 48 * 3600 + 3600;

/// What the phone wants from its relays right now.
#[derive(Clone, Default)]
pub struct Wants {
    /// Off: connect only to deliver something, then hang up.
    pub online: bool,
    /// Address, and the time up to which its mailbox has been read (seconds, 0 = never).
    pub relays: Vec<(String, u64)>,
    pub inbox: Vec<Keys>,
    /// Keys of the position slots that this phone may read.
    pub slots: Vec<Keys>,
}

#[derive(Debug)]
pub enum Incoming {
    Event { relay: String, event: Box<Event> },
    /// The mailbox has been read completely; the next visit may start from this time.
    CaughtUp { relay: String, since_s: u64 },
    Up { relay: String },
    Down { relay: String, why: String },
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Sent { Ok, /** Live message, and nobody is connected. */ Mute, Refused(String), Unreachable }

struct Post { id: String, json: String, done: oneshot::Sender<Sent> }

pub struct Pool { web: Web, wants: watch::Sender<Arc<Wants>>, tasks: Mutex<HashMap<String, mpsc::Sender<Post>>>, out: mpsc::Sender<Incoming>, seen: Arc<Mutex<Seen>> }

#[derive(Default)]
struct Seen { set: HashSet<[u8; 32]>, order: VecDeque<[u8; 32]> }
impl Seen {
    fn first(&mut self, id: [u8; 32]) -> bool {
        if !self.set.insert(id) { return false }
        self.order.push_back(id);
        if self.order.len() > 8192 { let old = self.order.pop_front().unwrap(); self.set.remove(&old); }
        true
    }
}
fn now_s() -> u64 { SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_secs()) }

impl Pool {
    pub fn new(web: Web, out: mpsc::Sender<Incoming>) -> Self { Self { web, wants: watch::channel(Arc::default()).0, tasks: Mutex::default(), out, seen: Arc::default() } }

    /// Must be called inside the async runtime.
    pub fn set(&self, w: Wants) {
        let mut t = self.tasks.lock();
        t.retain(|url, _| w.relays.iter().any(|r| r.0 == *url));                      // dropping the channel ends the task
        let new: Vec<String> = w.relays.iter().map(|r| r.0.clone()).filter(|u| !t.contains_key(u)).collect();
        self.wants.send_replace(Arc::new(w));
        for url in new { self.start(&mut t, url); }
    }
    fn start(&self, t: &mut HashMap<String, mpsc::Sender<Post>>, url: String) -> mpsc::Sender<Post> {
        let (tx, rx) = mpsc::channel(64);
        t.insert(url.clone(), tx.clone());
        tokio::spawn(Conn { url, web: self.web.clone(), wants: self.wants.subscribe(), posts: rx, out: self.out.clone(), seen: self.seen.clone(), pending: HashMap::new() }.run());
        tx
    }
    /// Sends to all given relays at once and returns each one's answer.
    pub async fn publish(&self, urls: &[String], e: &Event) -> Vec<(String, Sent)> {
        let json = json!(["EVENT", e]).to_string();
        let asks: Vec<_> = urls.iter().map(|url| {
            let tx = { let mut t = self.tasks.lock(); match t.get(url) { Some(tx) => tx.clone(), None => self.start(&mut t, url.clone()) } };
            let (done, rx) = oneshot::channel();
            let post = Post { id: e.id.to_hex(), json: json.clone(), done };
            async move {
                let r = timeout(ANSWER, async { tx.send(post).await.ok()?; rx.await.ok() }).await;
                (url.clone(), r.ok().flatten().unwrap_or(Sent::Unreachable))
            }
        }).collect();
        futures_util::future::join_all(asks).await
    }
    /// The network changed: reconnect now instead of waiting for a timeout.
    pub fn nudge(&self) { let mut t = self.tasks.lock(); let urls: Vec<_> = t.keys().cloned().collect(); t.clear(); if self.wants.borrow().online { for u in urls { self.start(&mut t, u); } } }
}

struct Conn { url: String, web: Web, wants: watch::Receiver<Arc<Wants>>, posts: mpsc::Receiver<Post>, out: mpsc::Sender<Incoming>, seen: Arc<Mutex<Seen>>, pending: HashMap<String, (String, oneshot::Sender<Sent>)> }

type Ws = WebSocketStream<crate::dial::Stream>;
async fn open(web: &Web, url: &str) -> Result<Ws> {
    let u = Url::parse(url).ok_or(NetError::Address)?;
    let cfg = WebSocketConfig::default().max_message_size(Some(MAX_MESSAGE)).max_frame_size(Some(MAX_MESSAGE));
    let ws = timeout(CONNECT, async { tokio_tungstenite::client_async_with_config(url, web.open(&u).await?, Some(cfg)).await.map_err(|e| NetError::Refused(e.to_string())) });
    Ok(ws.await.map_err(|_| NetError::Unreachable(u.host))??.0)
}
fn login(url: &str, challenge: &str, k: &Keys) -> Option<Event> {
    EventBuilder::new(Kind::from(22242u16), "").tag(Tag::parse(["relay", url]).ok()?).tag(Tag::parse(["challenge", challenge]).ok()?).custom_created_at(Timestamp::from(now_s())).finalize(k).ok()
}

impl Conn {
    async fn run(mut self) {
        let mut wait = Duration::from_secs(1);
        loop {
            while !self.wants.borrow_and_update().online && self.pending.is_empty() {
                tokio::select! {
                    r = self.wants.changed() => if r.is_err() { return },
                    p = self.posts.recv() => match p { Some(p) => { self.pending.insert(p.id, (p.json, p.done)); } None => return },
                }
            }
            let began = Instant::now();
            let why = match self.session().await { Ok(true) => return, Ok(false) => { wait = Duration::from_secs(1); continue } Err(e) => e.to_string() };
            let _ = self.out.send(Incoming::Down { relay: self.url.clone(), why }).await;
            if began.elapsed() > Duration::from_secs(60) { wait = Duration::from_secs(1); }
            // Whoever waits for an answer tries another relay meanwhile; the outbox repeats the message.
            for (_, (_, done)) in self.pending.drain() { let _ = done.send(Sent::Unreachable); }
            let jitter = Duration::from_millis(u64::from_be_bytes(circle_proto::ids::random()) % 1000);
            tokio::select! { _ = sleep(wait + jitter) => {}, r = self.wants.changed() => if r.is_err() { return } }
            wait = (wait * 2).min(Duration::from_secs(120));
        }
    }

    /// Ok(true): this relay is no longer wanted. Ok(false): done for now.
    async fn session(&mut self) -> Result<bool> {
        let mut ws = open(&self.web, &self.url).await?;
        let (opened, mut heard, mut ping) = (now_s(), Instant::now(), interval(PING));
        ping.tick().await;
        let mut challenge: Option<String> = None;
        let mut known: HashSet<String> = HashSet::new();                                // keys that have logged in
        let mut logins: HashSet<String> = HashSet::new();                               // login events without an answer yet
        let _ = self.out.send(Incoming::Up { relay: self.url.clone() }).await;
        self.subscribe(&mut ws, opened).await?;
        for (json, _) in self.pending.values() { put(&mut ws, json.clone()).await?; }
        loop {
            if !self.wants.borrow().online && self.pending.is_empty() { let _ = ws.close(None).await; return Ok(false) }
            tokio::select! {
                r = self.wants.changed() => {
                    if r.is_err() { return Ok(true) }
                    if let Some(c) = &challenge { self.log_in(&mut ws, c, &mut known, &mut logins).await?; }
                    self.subscribe(&mut ws, opened).await?;
                }
                p = self.posts.recv() => match p {
                    Some(p) => { put(&mut ws, p.json.clone()).await?; self.pending.insert(p.id, (p.json, p.done)); }
                    None => { let _ = ws.close(None).await; return Ok(true) }
                },
                _ = ping.tick() => {
                    if heard.elapsed() > SILENT { return Err(NetError::Closed) }
                    ws.send(Message::Ping(Default::default())).await.map_err(|_| NetError::Closed)?;
                }
                m = ws.next() => {
                    heard = Instant::now();
                    let text = match m { Some(Ok(Message::Text(t))) => t, Some(Ok(Message::Close(_))) | None => return Err(NetError::Closed), Some(Ok(_)) => continue, Some(Err(e)) => return Err(NetError::Refused(e.to_string())) };
                    let Ok(v) = serde_json::from_str::<Value>(&text) else { continue };
                    match (v[0].as_str().unwrap_or_default(), v[1].as_str()) {
                        ("EVENT", _) => if let Ok(e) = serde_json::from_value::<Event>(v[2].clone()) && self.seen.lock().first(e.id.to_bytes()) {
                            if self.out.send(Incoming::Event { relay: self.url.clone(), event: Box::new(e) }).await.is_err() { return Ok(true) }
                        },
                        ("OK", Some(id)) => {
                            let (ok, say) = (v[2] == true, v[3].as_str().unwrap_or_default());
                            if logins.remove(id) {
                                // Everything that was refused before the login is asked for again.
                                if logins.is_empty() { self.subscribe(&mut ws, opened).await?; for (json, _) in self.pending.values() { put(&mut ws, json.clone()).await?; } }
                                continue;
                            }
                            if !ok && say.starts_with("auth-required") && challenge.is_some() && !logins.is_empty() { continue }
                            if let Some((_, done)) = self.pending.remove(id) {
                                let _ = done.send(if ok || say.starts_with("duplicate") { Sent::Ok } else if say.starts_with("mute") { Sent::Mute } else { Sent::Refused(say.to_string()) });
                            }
                        }
                        ("EOSE", Some("in")) => { let _ = self.out.send(Incoming::CaughtUp { relay: self.url.clone(), since_s: opened }).await; }
                        ("AUTH", Some(c)) => { challenge = Some(c.to_string()); known.clear(); self.log_in(&mut ws, c, &mut known, &mut logins).await?; }
                        ("CLOSED", Some(sub)) => log::debug!("{} closed {sub}: {}", self.url, v[2]),
                        ("NOTICE", _) => log::debug!("{} says {}", self.url, v[1]),
                        _ => {}
                    }
                }
            }
        }
    }

    async fn log_in(&self, ws: &mut Ws, challenge: &str, known: &mut HashSet<String>, logins: &mut HashSet<String>) -> Result<()> {
        let w = self.wants.borrow().clone();
        for k in w.inbox.iter().chain(&w.slots) {
            if !known.insert(k.public_key().to_hex()) { continue }
            if let Some(e) = login(&self.url, challenge, k) { logins.insert(e.id.to_hex()); put(ws, json!(["AUTH", e]).to_string()).await?; }
        }
        Ok(())
    }
    async fn subscribe(&self, ws: &mut Ws, opened: u64) -> Result<()> {
        let w = self.wants.borrow().clone();
        if !w.online { return Ok(()) }
        let since = w.relays.iter().find(|r| r.0 == self.url).map_or(0, |r| r.1.min(opened)).saturating_sub(OVERLAP_S);
        let hex = |k: &[Keys]| k.iter().map(|k| k.public_key().to_hex()).collect::<Vec<_>>();
        if !w.inbox.is_empty() { put(ws, json!(["REQ", "in", { "kinds": [1059, 21059], "#p": hex(&w.inbox), "since": since }]).to_string()).await?; }
        if !w.slots.is_empty() { put(ws, json!(["REQ", "slots", { "kinds": [30078], "authors": hex(&w.slots) }]).to_string()).await?; }
        Ok(())
    }
}
async fn put(ws: &mut Ws, s: String) -> Result<()> { timeout(ANSWER, ws.send(Message::Text(s.into()))).await.map_err(|_| NetError::Closed)?.map_err(|_| NetError::Closed) }

/// Tests whether a relay keeps mail private and accepts back-dated messages, before the circle starts using it.
pub async fn probe(web: &Web, url: &str) -> Result<()> {
    let (me, once) = (Keys::generate(), Keys::generate());
    let refuse = |s: &str| NetError::Refused(s.to_string());
    let at = now_s() - 47 * 3600;
    let e = EventBuilder::new(Kind::from(1059u16), "x".repeat(8000)).tag(Tag::public_key(me.public_key())).tag(Tag::expiration(Timestamp::from(at + 9 * 86_400))).custom_created_at(Timestamp::from(at)).finalize(&once).map_err(|_| refuse("event"))?;
    let mut ws = open(web, url).await?;
    let req = json!(["REQ", "in", { "kinds": [1059], "#p": [me.public_key().to_hex()] }]).to_string();
    put(&mut ws, json!(["EVENT", e]).to_string()).await?;
    let (mut stored, mut logged_in, mut challenge) = (false, false, None);
    let end = Instant::now() + ANSWER;
    while let Ok(Some(Ok(m))) = tokio::time::timeout_at(end, ws.next()).await {
        let Message::Text(t) = m else { continue };
        let Ok(v) = serde_json::from_str::<Value>(&t) else { continue };
        match (v[0].as_str().unwrap_or_default(), v[1].as_str()) {
            ("AUTH", Some(c)) => { challenge = Some(c.to_string()); if stored { put(&mut ws, json!(["AUTH", login(url, c, &me)]).to_string()).await?; } }
            ("OK", Some(id)) if id == e.id.to_hex() => {
                if v[2] != true { return Err(NetError::Refused(format!("does not store sealed mail: {}", v[3].as_str().unwrap_or_default()))) }
                stored = true;
                put(&mut ws, req.clone()).await?;                                       // without a login first: this must fail
            }
            ("OK", _) => { logged_in = v[2] == true; if !logged_in { return Err(refuse("login does not work")) } put(&mut ws, req.clone()).await?; }
            ("CLOSED", _) if !logged_in => if let Some(c) = &challenge { put(&mut ws, json!(["AUTH", login(url, c, &me)]).to_string()).await?; },
            ("EVENT", _) => return if logged_in { Ok(()) } else { Err(refuse("shows mail to strangers")) },
            ("EOSE", _) if logged_in => return Err(refuse("lost the message")),
            _ => {}
        }
    }
    Err(refuse("does not answer as needed"))
}

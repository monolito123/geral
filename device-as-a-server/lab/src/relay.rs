//! A Nostr relay in memory: NIP-01, 09, 40 and 42, with switches for the ways real relays fail.
use circle_crypto::nostr::prelude::Event;
use futures_util::{SinkExt, StreamExt};
use parking_lot::Mutex;
use serde_json::{json, Value};
use std::{collections::{HashMap, HashSet}, sync::{atomic::{AtomicU64, Ordering}, Arc}, time::{SystemTime, UNIX_EPOCH}};
use tokio::{net::TcpListener, sync::{broadcast, watch}};
use tokio_tungstenite::tungstenite::Message;

#[derive(Default)]
pub struct Rules { pub open_mail: bool, pub refuse_old: bool, pub no_store: bool, pub silent: bool }
#[derive(Default)]
struct State { events: Vec<Event>, live: HashMap<u64, Vec<(String, Value, HashSet<String>)>>, rules: Rules, received: HashMap<u16, usize>, bytes: usize }
#[derive(Clone)]
pub struct Relay { pub url: String, state: Arc<Mutex<State>>, up: Arc<watch::Sender<bool>>, news: broadcast::Sender<Event> }

fn now() -> u64 { SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_secs() }
fn tag<'a>(e: &'a Event, name: &str) -> Option<&'a str> { e.tags.iter().find(|t| t.as_slice()[0] == name).and_then(|t| t.as_slice().get(1)).map(|s| s.as_str()) }
fn list(v: &Value) -> Vec<&str> { v.as_array().into_iter().flatten().filter_map(|x| x.as_str()).collect() }
fn matches(f: &Value, e: &Event) -> bool {
    f["kinds"].as_array().is_none_or(|k| k.iter().any(|k| k == e.kind.as_u16())) && (f["authors"].is_null() || list(&f["authors"]).contains(&e.pubkey.to_hex().as_str()))
        && (f["#p"].is_null() || tag(e, "p").is_some_and(|p| list(&f["#p"]).contains(&p))) && f["since"].as_u64().is_none_or(|s| e.created_at.as_secs() >= s)
}
/// Mail and slots are shown only to the keys they belong to.
fn allowed(f: &Value, who: &HashSet<String>) -> bool {
    let private = f["kinds"].as_array().is_none_or(|k| k.iter().any(|k| [1059, 21059, 30078].contains(&k.as_u64().unwrap_or(0))));
    let ids = [list(&f["#p"]), list(&f["authors"])].concat();
    !private || (!ids.is_empty() && ids.iter().all(|i| who.contains(*i)))
}

impl Relay {
    pub async fn start() -> Self {
        let l = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let r = Self { url: format!("ws://{}", l.local_addr().unwrap()), state: Arc::default(), up: Arc::new(watch::channel(true).0), news: broadcast::channel(1024).0 };
        let me = r.clone();
        let n = Arc::new(AtomicU64::new(0));
        tokio::spawn(async move { while let Ok((s, _)) = l.accept().await { let (me, id) = (me.clone(), n.fetch_add(1, Ordering::Relaxed)); if *me.up.borrow() { tokio::spawn(async move { me.serve(s, id).await; me.state.lock().live.remove(&id); }); } } });
        r
    }
    /// Off: all connections drop and new ones are refused.
    pub fn power(&self, on: bool) { self.up.send_replace(on); }
    pub fn rules(&self, f: impl FnOnce(&mut Rules)) { f(&mut self.state.lock().rules) }
    pub fn stored(&self, kind: u16) -> usize { self.state.lock().events.iter().filter(|e| e.kind.as_u16() == kind).count() }
    pub fn received(&self, kind: u16) -> usize { self.state.lock().received.get(&kind).copied().unwrap_or(0) }
    pub fn bytes(&self) -> usize { self.state.lock().bytes }
    pub fn events(&self) -> Vec<Event> { self.state.lock().events.clone() }

    async fn serve(&self, s: tokio::net::TcpStream, id: u64) -> Option<()> {
        let mut ws = tokio_tungstenite::accept_async(s).await.ok()?;
        let (challenge, mut who, mut news, mut up) = (format!("c{id}-{}", now()), HashSet::<String>::new(), self.news.subscribe(), self.up.subscribe());
        let say = |v: Value| Message::Text(v.to_string().into());
        ws.send(say(json!(["AUTH", challenge]))).await.ok()?;
        loop {
            tokio::select! {
                _ = up.changed() => if !*up.borrow() { return None },
                e = news.recv() => { let e = e.ok()?; let subs: Vec<String> = self.state.lock().live.get(&id).into_iter().flatten().filter(|(_, f, w)| matches(f, &e) && allowed(f, w)).map(|x| x.0.clone()).collect(); for sub in subs { ws.send(say(json!(["EVENT", sub, e]))).await.ok()?; } }
                m = ws.next() => {
                    let Message::Text(t) = m?.ok()? else { continue };
                    let v: Value = serde_json::from_str(&t).ok()?;
                    if self.state.lock().rules.silent { continue }
                    match v[0].as_str()? {
                        "AUTH" => {
                            let e: Event = serde_json::from_value(v[1].clone()).ok()?;
                            let ok = e.verify().is_ok() && e.kind.as_u16() == 22242 && tag(&e, "challenge") == Some(&challenge) && tag(&e, "relay") == Some(&self.url) && e.created_at.as_secs().abs_diff(now()) < 600;
                            if ok { who.insert(e.pubkey.to_hex()); }
                            ws.send(say(json!(["OK", e.id.to_hex(), ok, if ok { "" } else { "error: login" }]))).await.ok()?;
                        }
                        "EVENT" => { let e: Event = serde_json::from_value(v[1].clone()).ok()?; let (ok, why) = self.take(&e, t.len()); ws.send(say(json!(["OK", e.id.to_hex(), ok, why]))).await.ok()?; }
                        "REQ" => {
                            let (sub, f) = (v[1].as_str()?.to_string(), v[2].clone());
                            if !self.state.lock().rules.open_mail && !allowed(&f, &who) { ws.send(say(json!(["CLOSED", sub, "auth-required: log in first"]))).await.ok()?; continue }
                            let old: Vec<Event> = { let mut s = self.state.lock(); let t = now(); s.events.retain(|e| tag(e, "expiration").and_then(|x| x.parse::<u64>().ok()).is_none_or(|x| x > t)); s.events.iter().filter(|e| matches(&f, e)).cloned().collect() };
                            let l = { let mut s = self.state.lock(); let l = s.live.entry(id).or_default(); l.retain(|x| x.0 != sub); l.push((sub.clone(), f, who.clone())); l.len() };
                            assert!(l < 10);
                            for e in old { ws.send(say(json!(["EVENT", sub, e]))).await.ok()?; }
                            ws.send(say(json!(["EOSE", sub]))).await.ok()?;
                        }
                        "CLOSE" => { let mut s = self.state.lock(); if let Some(l) = s.live.get_mut(&id) { l.retain(|x| Some(x.0.as_str()) != v[1].as_str()); } }
                        _ => {}
                    }
                }
            }
        }
    }
    fn take(&self, e: &Event, len: usize) -> (bool, &'static str) {
        let mut s = self.state.lock();
        let k = e.kind.as_u16();
        *s.received.entry(k).or_default() += 1;
        s.bytes += len;
        if e.verify().is_err() { return (false, "invalid: signature") }
        if s.rules.no_store { return (false, "blocked: full") }
        if s.rules.refuse_old && e.created_at.as_secs() + 3600 < now() { return (false, "invalid: too old") }
        if s.events.iter().any(|x| x.id == e.id) { return (true, "duplicate: already have it") }
        if (20000..30000).contains(&k) {
            let heard = s.live.values().flatten().any(|(_, f, w)| matches(f, e) && allowed(f, w));
            drop(s);
            if !heard { return (false, "mute: no one was listening to this") }
            let _ = self.news.send(e.clone());
            return (true, "")
        }
        if k == 5 {
            let ids: Vec<String> = e.tags.iter().filter(|t| t.as_slice()[0] == "e").filter_map(|t| t.as_slice().get(1).cloned()).collect();
            let me = e.pubkey.to_hex();
            s.events.retain(|x| !(ids.contains(&x.id.to_hex()) && (x.pubkey.to_hex() == me || tag(x, "p") == Some(&me))));
            return (true, "")
        }
        if (30000..40000).contains(&k) {
            if s.events.iter().any(|x| x.kind == e.kind && x.pubkey == e.pubkey && tag(x, "d") == tag(e, "d") && x.created_at > e.created_at) { return (true, "duplicate: have a newer one") }
            s.events.retain(|x| !(x.kind == e.kind && x.pubkey == e.pubkey && tag(x, "d") == tag(e, "d")));
        }
        s.events.push(e.clone());
        drop(s);
        let _ = self.news.send(e.clone());
        (true, "")
    }
}

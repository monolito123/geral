//! The one server of the system. It reads a push token out of a sealed handle, sends one push, and forgets both.
//! Nothing is written to disk or to a log. All state is a few counters that vanish after an hour.
use aws_lc_rs::{hmac, rand::SystemRandom, signature::{EcdsaKeyPair, RsaKeyPair, ECDSA_P256_SHA256_FIXED_SIGNING, RSA_PKCS1_SHA256}};
use axum::{extract::{DefaultBodyLimit, State}, http::StatusCode, response::{IntoResponse, Response}, routing::{get, post}, Json, Router};
use base64::{engine::general_purpose::{STANDARD as B64, URL_SAFE_NO_PAD as URL64}, Engine};
use circle_crypto::handle::{Class, GatewayKey, Handle, KeysReply, Service, TurnReply, TurnRequest, WakeRequest};
use parking_lot::Mutex;
use serde_json::{json, Value};
use std::{collections::HashMap, sync::Arc, time::{Duration, SystemTime, UNIX_EPOCH}};

pub const MAX_FRAME: usize = 2_800;
/// Sealing keys change every 30 days. The previous one is still accepted, because handles live for seven.
const KEY_DAYS: u64 = 30;
const TURN_TTL_S: u64 = 600;
const HOUR_S: u64 = 3600;
const MAX_COUNTERS: usize = 500_000;

pub struct Google { pub project: String, pub email: String, pub key_pem: String, pub token_url: String, pub api: String }
pub struct Apple { pub key_pem: String, pub key_id: String, pub team_id: String, pub api: String, pub sandbox_api: String }
#[derive(Default)]
pub struct Config { pub secret: [u8; 32], pub google: Option<Google>, pub apple: Option<Apple>, pub turn_urls: Vec<String>, pub turn_secret: String }

impl Config {
    /// All settings come from the environment, so the container needs no files of its own.
    pub fn from_env() -> Result<Self, String> {
        let var = |k: &str| std::env::var(k).ok().filter(|v| !v.is_empty());
        let need = |k: &str| var(k).ok_or(format!("{k} is missing"));
        let secret = hex::decode(need("GATEWAY_SECRET")?).ok().and_then(|b| b.try_into().ok()).ok_or("GATEWAY_SECRET must be 64 hex digits")?;
        let google = match var("FCM_SERVICE_ACCOUNT") {
            Some(s) => {
                let v: Value = serde_json::from_str(&s).map_err(|_| "FCM_SERVICE_ACCOUNT is not JSON")?;
                let g = |k: &str| v[k].as_str().map(String::from).ok_or(format!("FCM_SERVICE_ACCOUNT has no {k}"));
                Some(Google { project: g("project_id")?, email: g("client_email")?, key_pem: g("private_key")?, token_url: g("token_uri")?, api: "https://fcm.googleapis.com".into() })
            }
            None => None,
        };
        let apple = match var("APNS_KEY") {
            Some(key_pem) => Some(Apple { key_pem, key_id: need("APNS_KEY_ID")?, team_id: need("APNS_TEAM_ID")?, api: "https://api.push.apple.com".into(), sandbox_api: "https://api.sandbox.push.apple.com".into() }),
            None => None,
        };
        let turn_urls = var("TURN_URLS").map(|s| s.split(',').map(|u| u.trim().to_string()).collect()).unwrap_or_default();
        Ok(Self { secret, google, apple, turn_urls, turn_secret: var("TURN_SECRET").unwrap_or_default() })
    }
}

#[derive(Default)]
struct Counters { hour: u64, n: HashMap<([u8; 16], u8), u32> }
pub struct Gateway { cfg: Config, http: reqwest::Client, counters: Mutex<Counters>, google_token: tokio::sync::Mutex<(String, u64)>, apple_token: Mutex<(String, u64)> }

fn now_s() -> u64 { SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_secs()) }
fn der(pem: &str) -> Option<Vec<u8>> { B64.decode(pem.replace("\\n", "\n").lines().filter(|l| !l.starts_with("-----")).map(str::trim).collect::<String>()).ok() }
fn jwt(head: Value, claims: Value, sign: impl FnOnce(&[u8]) -> Option<Vec<u8>>) -> Option<String> {
    let body = format!("{}.{}", URL64.encode(head.to_string()), URL64.encode(claims.to_string()));
    Some(format!("{body}.{}", URL64.encode(sign(body.as_bytes())?)))
}

#[derive(Debug, PartialEq, Eq)]
enum Pushed { Yes, Gone, Slow, Failed }

impl Gateway {
    pub fn new(cfg: Config) -> Arc<Self> {
        let http = reqwest::Client::builder().timeout(Duration::from_secs(10)).build().expect("TLS works");
        Arc::new(Self { cfg, http, counters: Mutex::default(), google_token: Default::default(), apple_token: Default::default() })
    }
    pub fn router(self: &Arc<Self>) -> Router {
        Router::new().route("/v1/wake", post(wake)).route("/v1/turn", post(turn)).route("/v1/keys", get(keys)).route("/healthz", get(|| async { "ok" }))
            .layer(DefaultBodyLimit::max(8 * 1024)).with_state(self.clone())
    }

    fn key(&self, period: u64) -> GatewayKey {
        let k = hmac::Key::new(hmac::HMAC_SHA256, &self.cfg.secret);
        GatewayKey::derive(hmac::sign(&k, format!("circle/1 gateway {period}").as_bytes()).as_ref().try_into().expect("32 bytes"))
    }
    fn open(&self, handle: &str) -> Option<Handle> {
        let b = B64.decode(handle).ok()?;
        let p = now_s() / (KEY_DAYS * 86_400);
        let h = [p, p + 1, p.saturating_sub(1)].into_iter().find_map(|p| self.key(p).open(&b))?;
        (h.until_s > now_s()).then_some(h)
    }
    /// Per handle and class, one hour at a time. A hash is kept, not the handle.
    fn allow(&self, handle: &str, class: u8, max: u32) -> bool {
        let id: [u8; 16] = aws_lc_rs::digest::digest(&aws_lc_rs::digest::SHA256, handle.as_bytes()).as_ref()[..16].try_into().expect("32 bytes");
        let mut c = self.counters.lock();
        let hour = now_s() / HOUR_S;
        if c.hour != hour { *c = Counters { hour, n: HashMap::new() }; }
        if c.n.len() >= MAX_COUNTERS && !c.n.contains_key(&(id, class)) { return false }
        let n = c.n.entry((id, class)).or_default();
        *n += 1;
        *n <= max
    }

    async fn push(&self, h: &Handle, r: &WakeRequest) -> Pushed {
        match h.service { Service::Fcm => self.google(h, r).await, _ => self.apple(h, r).await }.unwrap_or(Pushed::Failed)
    }

    async fn google(&self, h: &Handle, r: &WakeRequest) -> Option<Pushed> {
        let g = self.cfg.google.as_ref()?;
        let bearer = {
            let mut t = self.google_token.lock().await;
            if t.1 < now_s() + 60 {
                let at = now_s();
                let claims = json!({ "iss": g.email, "scope": "https://www.googleapis.com/auth/firebase.messaging", "aud": g.token_url, "iat": at, "exp": at + 3600 });
                let key = RsaKeyPair::from_pkcs8(&der(&g.key_pem)?).ok()?;
                let a = jwt(json!({ "alg": "RS256", "typ": "JWT" }), claims, |m| { let mut s = vec![0; key.public_modulus_len()]; key.sign(&RSA_PKCS1_SHA256, &SystemRandom::new(), m, &mut s).ok()?; Some(s) })?;
                // One reply is enough for an hour, whatever the clocks say.
                let v: Value = self.http.post(&g.token_url).header("content-type", "application/x-www-form-urlencoded").body(format!("grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion={a}")).send().await.ok()?.json().await.ok()?;
                *t = (v["access_token"].as_str()?.to_string(), at + v["expires_in"].as_u64().unwrap_or(3000));
            }
            t.0.clone()
        };
        let class = json!(r.class).as_str()?.to_string();
        let mut android = json!({ "priority": if r.class == Class::Silent { "NORMAL" } else { "HIGH" }, "ttl": format!("{}s", r.ttl_s) });
        if let (Some(c), Class::Location | Class::Silent) = (&r.collapse, r.class) { android["collapse_key"] = json!(c); }
        let m = json!({ "message": { "token": h.token, "data": { "c": class, "f": r.frame }, "android": android } });
        let a = self.http.post(format!("{}/v1/projects/{}/messages:send", g.api, g.project)).bearer_auth(bearer).json(&m).send().await.ok()?;
        Some(match a.status().as_u16() { 200 => Pushed::Yes, 404 => Pushed::Gone, 429 => Pushed::Slow, 401 => { self.google_token.lock().await.1 = 0; Pushed::Failed } _ => Pushed::Failed })
    }

    async fn apple(&self, h: &Handle, r: &WakeRequest) -> Option<Pushed> {
        let a = self.cfg.apple.as_ref()?;
        let bearer = {
            let mut t = self.apple_token.lock();
            if t.1 + 3000 < now_s() {
                let key = EcdsaKeyPair::from_pkcs8(&ECDSA_P256_SHA256_FIXED_SIGNING, &der(&a.key_pem)?).ok()?;
                let at = now_s();
                *t = (jwt(json!({ "alg": "ES256", "kid": a.key_id }), json!({ "iss": a.team_id, "iat": at }), |m| Some(key.sign(&SystemRandom::new(), m).ok()?.as_ref().to_vec()))?, at);
            }
            t.0.clone()
        };
        let alert = |sound: Value, level: &str| json!({ "alert": { "title": "Circle", "body": "New family alert" }, "mutable-content": 1, "sound": sound, "interruption-level": level });
        let (kind, topic, prio, aps) = match r.class {
            Class::Location => ("location", format!("{}.location-query", h.app), 10, json!({})),
            Class::Silent => ("background", h.app.clone(), 5, json!({ "content-available": 1 })),
            Class::Alert => ("alert", h.app.clone(), 10, alert(json!("default"), "time-sensitive")),
            Class::Critical => ("alert", h.app.clone(), 10, alert(json!({ "critical": 1, "name": "alarm.caf", "volume": 1.0 }), "critical")),
            Class::Call => ("voip", format!("{}.voip", h.app), 10, json!({})),
        };
        let base = if h.service == Service::ApnsSandbox { &a.sandbox_api } else { &a.api };
        let until = if r.ttl_s == 0 { 0 } else { now_s() + r.ttl_s as u64 };
        let mut q = self.http.post(format!("{base}/3/device/{}", h.token)).bearer_auth(bearer).header("apns-push-type", kind).header("apns-topic", topic)
            .header("apns-priority", prio.to_string()).header("apns-expiration", until.to_string());
        if let (Some(c), Class::Location | Class::Silent) = (&r.collapse, r.class) { q = q.header("apns-collapse-id", c); }
        let a = q.json(&json!({ "aps": aps, "c": r.class, "f": r.frame })).send().await.ok()?;
        let status = a.status().as_u16();
        let why = a.json::<Value>().await.ok().and_then(|v| v["reason"].as_str().map(String::from)).unwrap_or_default();
        Some(match status {
            200 => Pushed::Yes, 429 => Pushed::Slow,
            410 => Pushed::Gone, 400 if matches!(why.as_str(), "BadDeviceToken" | "DeviceTokenNotForTopic") => Pushed::Gone,
            403 if why == "ExpiredProviderToken" => { self.apple_token.lock().1 = 0; Pushed::Failed }
            _ => Pushed::Failed,
        })
    }
}

async fn wake(State(g): State<Arc<Gateway>>, Json(r): Json<WakeRequest>) -> Response {
    if B64.decode(&r.frame).map_or(true, |f| f.len() > MAX_FRAME) || r.ttl_s > 7 * 86_400 || r.collapse.as_ref().is_some_and(|c| c.len() > 64 || !c.bytes().all(|b| b.is_ascii_alphanumeric())) { return StatusCode::BAD_REQUEST.into_response() }
    let Some(h) = g.open(&r.handle) else { return StatusCode::GONE.into_response() };
    if !h.classes.contains(&r.class) || !h.token.bytes().all(|b| b.is_ascii_alphanumeric() || b"_-:.".contains(&b)) { return StatusCode::FORBIDDEN.into_response() }
    let max = match r.class { Class::Location => 120, Class::Silent => 30, Class::Alert | Class::Critical => 60, Class::Call => 20 };
    if !g.allow(&r.handle, r.class as u8, max) { return StatusCode::TOO_MANY_REQUESTS.into_response() }
    match g.push(&h, &r).await { Pushed::Yes => StatusCode::ACCEPTED, Pushed::Gone => StatusCode::GONE, Pushed::Slow => StatusCode::TOO_MANY_REQUESTS, Pushed::Failed => StatusCode::BAD_GATEWAY }.into_response()
}

/// Logins in the form coturn checks by itself (`use-auth-secret`): it needs no list of users.
async fn turn(State(g): State<Arc<Gateway>>, Json(r): Json<TurnRequest>) -> Response {
    if g.open(&r.handle).is_none() { return StatusCode::GONE.into_response() }
    if g.cfg.turn_urls.is_empty() || g.cfg.turn_secret.is_empty() { return StatusCode::NOT_FOUND.into_response() }
    if !g.allow(&r.handle, 0, 60) { return StatusCode::TOO_MANY_REQUESTS.into_response() }
    let mut n = [0u8; 8];
    aws_lc_rs::rand::fill(&mut n).expect("the system has random numbers");
    let username = format!("{}:{}", now_s() + TURN_TTL_S, hex::encode(n));
    let credential = B64.encode(hmac::sign(&hmac::Key::new(hmac::HMAC_SHA1_FOR_LEGACY_USE_ONLY, g.cfg.turn_secret.as_bytes()), username.as_bytes()));
    Json(TurnReply { urls: g.cfg.turn_urls.clone(), username, credential, ttl_s: TURN_TTL_S as u32 }).into_response()
}
async fn keys(State(g): State<Arc<Gateway>>) -> Json<KeysReply> {
    let len = KEY_DAYS * 86_400;
    let p = now_s() / len;
    Json(KeysReply { current: B64.encode(g.key(p).pk), next: Some(B64.encode(g.key(p + 1).pk)), renew_after_s: (p + 1) * len - now_s() })
}

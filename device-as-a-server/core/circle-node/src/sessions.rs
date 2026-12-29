//! Sessions: one phone sees, hears or controls another, for a while, with its owner's consent and with both screens
//! saying so. The phone being accessed decides everything; nothing here can start or continue without it.
use crate::{api::*, links::Conn, node::*, recv::Msg, send::Post};
use circle_crypto::handle::Class;
use circle_proto::{ids, pb, token::{self, Claims, Judge, Limits, Opening, CHALLENGE_S}, Body, Id};
use circle_store::{audit, circle, grants, me, misc, queue, Db};
use serde_json::json;
use std::{collections::BTreeMap, sync::{atomic::{AtomicU32, Ordering}, Arc}, time::Duration};
use tokio::{sync::mpsc, time::sleep};

#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq)]
pub enum SessionPhase { /** the owner has not answered yet */ Asking, Connecting, Open }
#[derive(uniffi::Record, Clone, Debug)]
pub struct SessionInfo { pub id: String, pub device: String, pub user: String, pub who: String, pub verified: bool, pub guest: bool, /** this phone is the one being accessed */ pub viewed: bool, pub scopes: Vec<String>, pub phase: SessionPhase, pub since_ms: i64, pub until_ms: i64 }
#[derive(uniffi::Record, Clone, Debug)]
pub struct PastSession { pub id: String, pub who: String, pub viewed: bool, pub scopes: Vec<String>, /** `lan`, `p2p` or `turn` */ pub via: String, pub started_ms: i64, pub ended_ms: i64, pub reason: String }

type Outgoing = mpsc::UnboundedSender<(pb::Envelope, bool)>;
#[derive(Clone)]
pub(crate) struct Session {
    pub peer: Id, pub viewed: bool, pub guest: bool, pub scopes: Vec<String>, reason: String, pub phase: SessionPhase, /** since when it is in this phase */ at: u64, until: u64, minutes: u32,
    standing: bool, token: Vec<u8>, grant: Option<Id>, challenge: [u8; 32], code: Option<String>, needs_code: bool, wrong: u32, sent: bool,
    pub media: Vec<Media>, conn: Option<Arc<Conn>>, lost: Option<u64>, out: Option<Outgoing>, seq: Arc<AtomicU32>, last_move: u32,
}
impl Session {
    /// What the other side sends. Only a voice call goes both ways.
    pub fn media_back(&self) -> Vec<Media> { self.media.iter().copied().filter(|m| *m == Media::Voice).collect() }
    fn has(&self, scope: &str) -> bool { self.scopes.iter().any(|s| s == scope) }
}
fn media(scopes: &[String]) -> Vec<Media> { scopes.iter().filter_map(|s| match s.as_str() { "screen.view" => Some(Media::Screen), "cam.view" => Some(Media::Camera), "mic.listen" => Some(Media::Listen), "voice.call" => Some(Media::Voice), _ => None }).collect() }

const ANSWER_MS: u64 = 60_000;
const CONNECT_MS: u64 = 30_000;
const LOST_MS: u64 = 30_000;
/// Reasons as they are stored. Everything else is an error.
const REASONS: [&str; 8] = ["owner_stop", "kill_all", "peer_left", "expired", "screen_locked", "protected_app", "network", "error"];

#[uniffi::export]
impl Node {
    // -------------------------------------------------------------- the helper
    /// Asks another phone for access. What happens next arrives as events: `NeedCode`, `SessionStart` or `SessionStop`.
    pub fn request_session(&self, device: String, scopes: Vec<String>, reason: String) -> Res<String> { self.start_request(id(&device)?, scopes, reason, false) }
    /// The code that the owner reads from the other phone.
    pub fn enter_code(&self, session: String, code: String) -> Res<()> {
        let (k, code) = (id(&session)?, code.chars().filter(|c| c.is_ascii_digit()).collect::<String>());
        if code.len() != 6 { return Err(input("six digits")) }
        self.mem.lock().sessions.get_mut(&k).filter(|s| !s.viewed && s.phase != SessionPhase::Open).ok_or(missing("session"))?.code = Some(code);
        self.try_open(&k);
        Ok(())
    }
    pub fn send_input(&self, session: String, input: Input) -> Res<()> {
        let mv = matches!(&input, Input::Touch { phase: Phase::Move, .. });
        let what = match input {
            Input::Touch { phase, fingers, frame_id } => pb::input_event::What::Touch(pb::Touch { phase: phase as i32, fingers: fingers.into_iter().take(10).map(|f| pb::Finger { id: f.id as u32, x: f.x.clamp(0, 65_535) as u32, y: f.y.clamp(0, 65_535) as u32 }).collect(), frame_id: frame_id as u32 }),
            Input::Nav { key } => pb::input_event::What::Nav(key as u32),
            Input::Text { text } => pb::input_event::What::Text(text.chars().take(2_000).collect()),
            Input::Key { code } => pb::input_event::What::Key(code as u32),
        };
        self.into_session(&session, "screen.control", mv, |s, now| Body::Input(pb::InputEvent { seq: s.seq.fetch_add(1, Ordering::Relaxed) + 1, t_ms: now.saturating_sub(s.at) as u32, what: Some(what) }))
    }
    pub fn send_stroke(&self, session: String, stroke: Stroke) -> Res<()> {
        if stroke.xy.len() > 2_000 { return Err(input("stroke")) }
        self.into_session(&session, "annotate", false, |_, _| Body::Stroke(pb::Stroke { shape: stroke.shape as i32, xy: stroke.xy.iter().map(|v| (*v).clamp(0, 65_535) as u32).collect(), color: stroke.color as u32, lives_ms: stroke.lives_ms.max(0) as u32, frame_id: stroke.frame_id as u32, clear: stroke.clear }))
    }
    /// Flip the camera, switch the lamp, ask for less picture, or say that this side is muted.
    pub fn send_control(&self, session: String, what: MediaWish, value: i32) -> Res<()> { self.into_session(&session, "", false, |_, _| Body::MediaControl(pb::MediaControl { what: what as i32, value: value.max(0) as u32 })) }

    // -------------------------------------------------------------- the phone being accessed
    /// Questions that wait for the owner.
    pub fn pending_asks(&self) -> Vec<Ask> {
        let v: Vec<(Id, Session)> = self.mem.lock().sessions.iter().filter(|s| s.1.viewed && s.1.phase == SessionPhase::Asking).map(|s| (*s.0, s.1.clone())).collect();
        v.into_iter().filter_map(|(k, s)| self.ask_for(&k, &s)).collect()
    }
    /// The owner's tap on Allow or Refuse. `minutes` 0: the usual time.
    pub fn answer_session(&self, session: String, allow: bool, minutes: i32) -> Res<()> {
        let k = id(&session)?;
        let s = self.mem.lock().sessions.get(&k).filter(|s| s.viewed && s.phase == SessionPhase::Asking).cloned().ok_or(missing("question"))?;
        if allow { return self.offer_session(&k, &s, minutes) }
        let _ = self.write(|t, _| Ok(audit::append(t, self.now(), None, Some(&k), "session_refused", json!({ "device": hex(&s.peer), "why": "owner" }))?));
        self.refuse(&k, &s.peer, "no");
        self.finish(&k, "owner_stop", false);
        Ok(())
    }
    /// More time, given on the phone being accessed.
    pub fn extend_session(&self, session: String, minutes: i32) -> Res<()> {
        let (k, now) = (id(&session)?, self.now());
        let (s, conn) = { let mut m = self.mem.lock(); let s = m.sessions.get_mut(&k).filter(|s| s.viewed && s.phase == SessionPhase::Open).ok_or(missing("session"))?; s.until = s.until.max(now) + minutes.clamp(1, 240) as u64 * MINUTE; (s.clone(), s.conn.clone()) };
        self.time_session(&k);
        if let Some(c) = conn { self.say(c, Body::SessionReady(pb::SessionReady { session_id: k.to_vec(), scopes: s.scopes.clone(), seconds_left: ((s.until - now) / 1000) as u32 })); }
        self.host.event(Event::Changed { what: What::Sessions });
        Ok(())
    }
    /// Ends one session. Either side may.
    pub fn end_session(&self, session: String) -> Res<()> { let k = id(&session)?; let viewed = self.mem.lock().sessions.get(&k).map(|s| s.viewed).ok_or(missing("session"))?; self.finish(&k, if viewed { "owner_stop" } else { "peer_left" }, true); Ok(()) }
    /// STOP ALL. Needs no network: every session ends, every link closes, and every permission beyond membership is void.
    pub fn stop_all(&self) -> Res<()> {
        let v: Vec<Id> = { let mut m = self.mem.lock(); m.monitor_until = 0; m.sessions.keys().copied().collect() };
        for k in v { self.finish(&k, "kill_all", true); }
        self.close_support();
        self.write(|t, fx| {
            let now = self.now();
            me::raise_revoke_epoch(t)?;
            audit::append(t, now, None, None, "stop_all", json!({}))?;
            for p in circle::peers(t)? { if let Some(c) = self.shared(t, &p.device_id)? { self.post(t, fx, &p.device_id, Some(c), Body::SessionEnd(pb::SessionEnd { session_id: vec![], reason: "kill_all".into(), all: true }), Post::control())?; } }
            self.basic_grants(t, fx)?;
            fx.changed(What::Access);
            Ok(())
        })?;
        self.stop_serving();
        Ok(())
    }
    /// The screen went dark. Nobody may keep looking at it.
    pub fn screen_locked(&self) { for (k, _) in self.open_viewed(|s| s.scopes.iter().any(|x| x.starts_with("screen."))) { self.finish(&k, "screen_locked", true); } }
    /// The phone becomes a baby monitor: whoever already may see or hear it needs no tap, until the screen is left or
    /// the time is over. Can only be switched on here, and is gone after a restart.
    pub fn arm_monitor(&self, minutes: i32) -> Res<()> {
        let now = self.now();
        self.mem.lock().monitor_until = now + minutes.clamp(1, 720) as u64 * MINUTE;
        self.write(|t, _| Ok(audit::append(t, now, None, None, "monitor_on", json!({ "minutes": minutes.clamp(1, 720) }))?))
    }
    pub fn disarm_monitor(&self) {
        if std::mem::take(&mut self.mem.lock().monitor_until) == 0 { return }
        let _ = self.write(|t, _| Ok(audit::append(t, self.now(), None, None, "monitor_off", json!({}))?));
        for (k, _) in self.open_viewed(|s| s.scopes.iter().all(|x| x == "cam.view" || x == "mic.listen")) { self.finish(&k, "owner_stop", true); }
    }

    pub fn sessions(&self) -> Res<Vec<SessionInfo>> {
        let v: Vec<(Id, Session)> = self.mem.lock().sessions.iter().map(|s| (*s.0, s.1.clone())).collect();
        Ok(self.store.read(|c| {
            Ok(v.iter().map(|(k, s)| {
                let p = circle::peer(c, &s.peer).ok().flatten();
                let (who, verified) = p.as_ref().and_then(|p| circle::name_of(c, &p.user_id).ok().flatten()).unwrap_or_default();
                SessionInfo { id: hex(k), device: hex(&s.peer), user: p.map(|p| hex(&p.user_id)).unwrap_or_default(), who, verified, guest: s.guest, viewed: s.viewed, scopes: s.scopes.clone(), phase: s.phase, since_ms: s.at as i64, until_ms: s.until as i64 }
            }).collect())
        })?)
    }
    pub fn past_sessions(&self, limit: i32) -> Res<Vec<PastSession>> {
        Ok(self.store.read(|c| Ok(misc::sessions(c, limit.clamp(1, 200) as u32)?.into_iter().map(|s| {
            let who = circle::name_of_device(c, &s.peer).ok().flatten().unwrap_or_default().0;
            PastSession { id: hex(&s.id), who, viewed: s.viewed, scopes: s.scopes, via: s.via, started_ms: s.started as i64, ended_ms: s.ended.unwrap_or(0) as i64, reason: s.reason.unwrap_or_default() }
        }).collect()))?)
    }
}

impl Node {
    fn new_session(&self, peer: Id, viewed: bool, guest: bool, scopes: Vec<String>, reason: String) -> Session {
        Session { peer, viewed, guest, media: media(&scopes), scopes, reason, phase: SessionPhase::Asking, at: self.now(), until: 0, minutes: 30, standing: false, token: vec![], grant: None, challenge: [0; 32], code: None, needs_code: false, wrong: 0, sent: false, conn: None, lost: None, out: None, seq: Arc::default(), last_move: 0 }
    }
    pub(crate) fn start_request(&self, peer: Id, mut scopes: Vec<String>, reason: String, guest: bool) -> Res<String> {
        scopes.sort();
        scopes.dedup();
        if scopes.is_empty() || scopes.len() > 8 { return Err(input("scopes")) }
        let (k, reason): (Id, String) = (ids::random(), reason.trim().chars().take(200).collect());
        let call = scopes.iter().any(|s| s == "voice.call");
        self.mem.lock().sessions.insert(k, self.new_session(peer, false, guest, scopes.clone(), reason.clone()));
        self.time_session(&k);
        let r = self.write(|t, fx| {
            if !guest { circle::peer(t, &peer)?.ok_or(missing("phone"))?; }
            let circle = self.shared(t, &peer)?;
            let body = Body::SessionRequest(pb::SessionRequest { session_id: k.to_vec(), scopes, reason, nonce: ids::random::<16>().to_vec() });
            self.post(t, fx, &peer, circle, body, Post::new(queue::CONTROL).wake(if call { Class::Call } else { Class::Alert }).ttl((ANSWER_MS / 1000) as u32))
        });
        if let Err(e) = r { self.mem.lock().sessions.remove(&k); return Err(e) }
        self.host.event(Event::Changed { what: What::Sessions });
        Ok(hex(&k))
    }
    /// The session, if any, in which this phone may do something right now.
    pub(crate) fn session_for(&self, m: &Msg, scope: &str) -> Option<Id> { self.session_on(m.dev(), m.conn.as_ref(), scope) }
    pub(crate) fn session_on(&self, dev: &Id, conn: Option<&Arc<Conn>>, scope: &str) -> Option<Id> {
        let c = conn?;
        self.mem.lock().sessions.iter().find(|(_, s)| s.viewed && s.phase == SessionPhase::Open && s.peer == *dev && s.has(scope) && s.conn.as_ref().is_some_and(|x| x.binding == c.binding)).map(|s| *s.0)
    }
    fn open_viewed(&self, f: impl Fn(&Session) -> bool) -> Vec<(Id, Session)> { self.mem.lock().sessions.iter().filter(|(_, s)| s.viewed && s.phase == SessionPhase::Open && f(s)).map(|s| (*s.0, s.1.clone())).collect() }
    pub(crate) fn end_sessions_using(&self, scope: &str) { let v: Vec<Id> = self.mem.lock().sessions.iter().filter(|s| s.1.viewed && s.1.has(scope)).map(|s| *s.0).collect(); for k in v { self.finish(&k, "owner_stop", true); } }
    pub(crate) fn end_sessions_by(&self, grant: &Id) { let v: Vec<Id> = self.mem.lock().sessions.iter().filter(|s| s.1.viewed && s.1.grant == Some(*grant)).map(|s| *s.0).collect(); for k in v { self.finish(&k, "owner_stop", true); } }
    pub(crate) fn end_sessions_with(&self, peer: &Id, reason: &str) { let v: Vec<Id> = self.mem.lock().sessions.iter().filter(|s| s.1.peer == *peer).map(|s| *s.0).collect(); for k in v { self.finish(&k, reason, false); } }

    fn say(&self, c: Arc<Conn>, body: Body) { let env = pb::Envelope::new(None, self.now(), 60, body); self.go(async move { let _ = c.envelope(&env).await; }); }
    /// Reliable, because the other person is waiting for it, but worthless after a minute and a half.
    fn tell(&self, peer: &Id, body: Body) { let _ = self.write(|t, fx| { let circle = self.shared(t, peer)?; self.post(t, fx, peer, circle, body, Post::control().ttl(90)) }); }
    fn refuse(&self, k: &Id, peer: &Id, why: &str) { self.tell(peer, Body::SessionGrant(pb::SessionGrant { session_id: k.to_vec(), denied: why.into(), ..Default::default() })); }

    // -------------------------------------------------------------- a request arrives
    pub(crate) fn on_session_request(&self, t: &Db, fx: &mut Fx, m: &Msg, r: &pb::SessionRequest, family: bool) -> Res<()> {
        let k = ids::id(&r.session_id).ok_or(input("session"))?;
        let mut scopes = r.scopes.clone();
        scopes.sort();
        scopes.dedup();
        if scopes.is_empty() || scopes.len() > 8 || r.reason.chars().count() > 300 || self.mem.lock().sessions.contains_key(&k) { return Err(input("request")) }
        let peer = *m.dev();
        let mut why = None;
        // Whoever came with a code may ask for what the owner offered with it, and for nothing else.
        let offered = self.offered_to(&peer);
        if offered.is_none() && !family { return Err(denied("guest")) }
        for s in &scopes { match (grants::scope(t, s)?, &offered) { (None, _) => why = Some("unknown"), (_, Some(o)) => if !o.contains(s) { why = Some("guest"); }, (Some(d), None) => if !d.enabled { why = Some("off"); } } }
        if audit::count_since(t, &peer, "session_request", m.now.saturating_sub(HOUR))? >= 12 { why = Some("too often"); }
        audit::append(t, m.now, Some(&peer), Some(&k), "session_request", json!({ "scopes": scopes, "refused": why }))?;
        fx.changed(What::Sessions);
        if let Some(why) = why { fx.then(move |n| n.refuse(&k, &peer, why)); return Ok(()) }

        let mut s = self.new_session(peer, true, offered.is_some(), scopes, r.reason.clone());
        let mut standing = offered.is_none();
        for x in &s.scopes { match grants::allowed(t, &peer, x, m.now)? { Some(l) => if let Some(n) = l.minutes { s.minutes = s.minutes.min(n); }, None => standing = false } }
        s.standing = standing;
        let tap = s.scopes.iter().any(|x| x == "voice.call" || grants::scope(t, x).ok().flatten().is_none_or(|d| d.tap));
        let watching = m.now < self.mem.lock().monitor_until && s.scopes.iter().all(|x| x == "cam.view" || x == "mic.listen");
        fx.then(move |n| {
            // A new question replaces an older one from the same phone.
            let old: Vec<Id> = n.mem.lock().sessions.iter().filter(|x| x.1.viewed && x.1.peer == peer && x.1.phase == SessionPhase::Asking).map(|x| *x.0).collect();
            for o in old { n.finish(&o, "peer_left", false); }
            n.mem.lock().sessions.insert(k, s.clone());
            n.time_session(&k);
            if standing && (!tap || watching) { if let Err(e) = n.offer_session(&k, &s, 0) { log::warn!("session: {e}"); } }
            else if let Some(ask) = n.ask_for(&k, &s) { n.host.event(Event::Ask { ask }); }
        });
        Ok(())
    }
    fn ask_for(&self, k: &Id, s: &Session) -> Option<Ask> {
        self.store.read(|c| {
            let Some(p) = circle::peer(c, &s.peer)? else { return Ok(None) };
            let (who, verified) = circle::name_of(c, &p.user_id)?.unwrap_or_default();
            Ok(Some(Ask { session: hex(k), user: hex(&p.user_id), who, verified, guest: s.guest, phone: p.label, scopes: s.scopes.clone(), reason: s.reason.clone(), standing: s.standing, minutes: s.minutes as i32 }))
        }).ok().flatten()
    }
    /// The owner agreed: hand out a challenge, and a token that works once if there is no standing permission.
    fn offer_session(&self, k: &Id, s: &Session, minutes: i32) -> Res<()> {
        let (me, now) = (self.me()?, self.now());
        let mut s = s.clone();
        let monitor = self.mem.lock().monitor_until;
        let most = if monitor > now { ((monitor - now) / MINUTE) as u32 } else if s.has("mic.listen") { 60 } else { 240 };
        s.minutes = if minutes > 0 { minutes as u32 } else if monitor > now { most } else { s.minutes }.clamp(1, most.max(1));
        s.challenge = ids::random();
        s.phase = SessionPhase::Connecting;
        s.at = now;
        let token = if s.standing { vec![] } else {
            // In a call the voice proves who it is, and a guest has already proven a code.
            s.needs_code = !s.guest && s.scopes.iter().any(|x| x != "voice.call");
            self.write(|t, _| {
                let p = circle::peer(t, &s.peer)?.ok_or(missing("phone"))?;
                let c = Claims { issuer: me.device, holder: s.peer, expires_s: now / 1000 + 600, not_before_s: now / 1000, grant_id: ids::uuid7(now), holder_pk: p.sign_pk, scopes: s.scopes.iter().map(|x| (x.clone(), Limits { minutes: Some(s.minutes), ..Default::default() })).collect::<BTreeMap<_, _>>(), epoch: me::load(t)?.map_or(1, |m| m.revoke_epoch), trusted: false };
                let token = token::issue(&me.sign, &c, None).ok_or(input("permission"))?;
                grants::add(t, &c, &token, Some(1), now)?;
                audit::append(t, now, None, Some(k), "allowed_once", json!({ "device": hex(&s.peer), "scopes": s.scopes }))?;
                s.grant = Some(c.grant_id);
                Ok(token)
            })?
        };
        if s.needs_code { s.code = Some(format!("{:06}", u32::from_be_bytes(ids::random()) % 1_000_000)); }
        let link = self.conn(&s.peer).filter(|_| s.media.is_empty() && !s.guest);
        let (send, back, guest, peer, code) = (s.media.clone(), s.media_back(), s.guest, s.peer, s.code.clone());
        let grant = Body::SessionGrant(pb::SessionGrant { session_id: k.to_vec(), token, challenge: s.challenge.to_vec(), denied: if s.needs_code { "code".into() } else { String::new() } });
        self.mem.lock().sessions.insert(*k, s);
        self.time_session(k);
        match link { Some(c) => self.say(c, grant), None => { self.tell(&peer, grant); self.rtc_open(*k, peer, true, guest, send, back); } }
        if let Some(code) = code { self.host.event(Event::ShowCode { session: hex(k), code }); }
        self.host.event(Event::Changed { what: What::Sessions });
        Ok(())
    }

    // -------------------------------------------------------------- the helper's answer
    /// `denied` also carries the word "code": allowed, but the owner has a number to read out.
    pub(crate) fn on_session_grant(&self, t: &Db, fx: &mut Fx, m: &Msg, k: Id, g: &pb::SessionGrant) -> Res<()> {
        let now = m.now;
        if g.challenge.is_empty() {
            let why = g.denied.clone();
            fx.then(move |n| n.finish(&k, if why.is_empty() { "error" } else { &why }, false));
            return Ok(())
        }
        let challenge = ids::key32(&g.challenge).ok_or(input("challenge"))?;
        let wanted = self.mem.lock().sessions.get(&k).map(|s| s.scopes.clone()).ok_or(missing("session"))?;
        let token = if !g.token.is_empty() { g.token.clone() } else { grants::held(t, m.dev(), now)?.into_iter().find(|t| token::peek(t).is_ok_and(|c| wanted.iter().all(|s| c.scopes.contains_key(s)))).ok_or(missing("permission"))? };
        let (conn, code) = (m.conn.clone(), g.denied == "code");
        fx.then(move |n| {
            {
                let mut m = n.mem.lock();
                let Some(s) = m.sessions.get_mut(&k) else { return };
                let again = s.phase != SessionPhase::Asking;
                (s.token, s.challenge, s.phase, s.at, s.needs_code, s.code, s.sent) = (token, challenge, SessionPhase::Connecting, now, code, None, false);
                if !again && s.media.is_empty() && !s.guest && conn.is_some() { s.conn = conn; }
            }
            n.time_session(&k);
            if code { n.host.event(Event::NeedCode { session: hex(&k) }); }
            n.host.event(Event::Changed { what: What::Sessions });
            n.try_open(&k);
        });
        Ok(())
    }
    /// The session's own connection stands.
    pub(crate) fn session_linked(&self, k: &Id, c: &Arc<Conn>) {
        let mut m = self.mem.lock();
        let Some(s) = m.sessions.get_mut(k).filter(|s| s.peer == c.peer) else { return };
        s.lost = None;
        if !s.viewed { s.conn = Some(c.clone()); }
        drop(m);
        self.time_session(k);
        self.try_open(k);
    }
    /// Everything is there: the token, the link, and the code if one is needed. The proof is worth something on this link only.
    fn try_open(&self, k: &Id) {
        let Ok(me) = self.me() else { return };
        let (c, open) = {
            let mut m = self.mem.lock();
            let Some(s) = m.sessions.get_mut(k).filter(|s| !s.viewed && s.phase == SessionPhase::Connecting && !s.sent && !s.token.is_empty()) else { return };
            let Some(c) = s.conn.clone().filter(|c| c.is_open()) else { return };
            if s.needs_code && s.code.is_none() { return }
            let o = Opening { token: &s.token, challenge: &s.challenge, session_id: k, binding: &c.binding };
            let open = pb::SessionOpen { session_id: k.to_vec(), token: s.token.clone(), proof: o.prove(&me.sign), code_mac: s.code.as_deref().map(|x| o.code_mac(x)).unwrap_or_default() };
            s.sent = true;
            (c, open)
        };
        self.say(c, Body::SessionOpen(open));
    }

    // -------------------------------------------------------------- the check
    pub(crate) fn on_session_open(&self, t: &Db, fx: &mut Fx, m: &Msg, o: &pb::SessionOpen) -> Res<()> {
        let (k, me, now) = (ids::id(&o.session_id).ok_or(input("session"))?, self.me()?, m.now);
        let conn = m.conn.clone().ok_or(denied("outside a link"))?;
        let mut s = self.mem.lock().sessions.get(&k).filter(|s| s.viewed && s.phase == SessionPhase::Connecting && s.peer == *m.dev()).cloned().ok_or(missing("session"))?;
        let epoch = me::load(t)?.map_or(1, |m| m.revoke_epoch);
        let enabled = |x: &str| s.guest || grants::scope(t, x).ok().flatten().is_some_and(|s| s.enabled);
        let tier = |x: &str| grants::scope(t, x).ok().flatten().map_or(3, |s| s.tier);
        let check = || -> Result<Claims, token::Refused> {
            let c = Judge { my_sign_pk: &me.sign.verifying_key().to_bytes(), my_hw_pk: &me.hw_pk, peer_pk: &m.from.sign_pk, now_s: now / 1000, epoch, wanted: &s.scopes, enabled: &enabled, tier: &tier, revoked: &|g| grants::is_revoked(t, g).unwrap_or(true) }.check(&o.token)?;
            if c.trusted != s.standing || (!c.trusted && Some(c.grant_id) != s.grant) { return Err(token::Refused::Scope) }
            if now.saturating_sub(s.at) > CHALLENGE_S * 1000 { return Err(token::Refused::Challenge) }
            let x = Opening { token: &o.token, challenge: &s.challenge, session_id: &k, binding: &conn.binding };
            x.check_proof(&m.from.sign_pk, &o.proof)?;
            if let Some(code) = &s.code { x.check_code(code, &o.code_mac)?; }
            Ok(c)
        };
        let peer = s.peer;
        let c = match check() {
            Ok(c) => c,
            Err(token::Refused::Code) if s.wrong < 2 => {
                audit::append(t, now, Some(&peer), Some(&k), "wrong_code", json!({ "tries": s.wrong + 1 }))?;
                let again = pb::SessionGrant { session_id: k.to_vec(), token: o.token.clone(), challenge: s.challenge.to_vec(), denied: "code".into() };
                fx.then(move |n| { if let Some(s) = n.mem.lock().sessions.get_mut(&k) { s.wrong += 1; } n.say(conn, Body::SessionGrant(again)); });
                return Ok(())
            }
            Err(e) => {
                audit::append(t, now, Some(&peer), Some(&k), "session_refused", json!({ "why": e.to_string() }))?;
                if let Some(g) = &s.grant { grants::revoke(t, g, now)?; }
                if e == token::Refused::Code { fx.notify(Notice { ..self.about(t, m, NoticeKind::WrongCode, Level::Urgent, format!("code:{}", hex(&peer)))? }); }
                fx.then(move |n| n.finish(&k, "error", true));
                return Ok(())
            }
        };
        if c.scopes.iter().any(|(x, l)| l.lan_only && s.scopes.contains(x)) && conn.route() != "lan" && s.media.is_empty() { fx.then(move |n| n.finish(&k, "error", true)); return Ok(()) }
        grants::spend(t, &ids::id(&s.challenge[..16]).unwrap_or_default(), &c.grant_id, &k, now)?;
        s.grant = Some(c.grant_id);
        let via = self.via(&k, &conn);
        misc::start_session(t, &misc::SessionRow { id: k, viewed: true, peer, grant: s.grant, scopes: s.scopes.clone(), via: via.into(), started: now, ended: None, reason: None, bytes_out: 0, bytes_in: 0 })?;
        audit::append(t, now, Some(&peer), Some(&k), "session_open", json!({ "scopes": s.scopes, "via": via, "minutes": s.minutes }))?;
        for x in &s.scopes { self.unusual(t, fx, m.from, x, now)?; }
        (s.phase, s.at, s.until, s.conn, s.code) = (SessionPhase::Open, now, now + s.minutes as u64 * MINUTE, Some(conn.clone()), None);
        fx.changed(What::Sessions);
        fx.then(move |n| {
            let ready = pb::SessionReady { session_id: k.to_vec(), scopes: s.scopes.clone(), seconds_left: s.minutes * 60 };
            let ev = Event::SessionStart { session: hex(&k), device: hex(&peer), viewed: true, media: s.media.clone(), scopes: s.scopes.clone(), until_ms: s.until as i64 };
            s.out = Some(n.outgoing(conn.clone()));
            n.mem.lock().sessions.insert(k, s);
            n.time_session(&k);
            n.say(conn, Body::SessionReady(ready));
            n.host.event(ev);
        });
        Ok(())
    }
    fn via(&self, k: &Id, c: &Conn) -> &'static str { if c.route() == "lan" { "lan" } else if self.mem.lock().rtc.get(k).is_some_and(|d| d.relayed) { "turn" } else { "p2p" } }
    /// The helper hears that the session is open, or that there is more time.
    pub(crate) fn on_session_ready(&self, t: &Db, fx: &mut Fx, m: &Msg, r: &pb::SessionReady) -> Res<()> {
        let (k, now) = (ids::id(&r.session_id).ok_or(input("session"))?, m.now);
        let conn = m.conn.clone().ok_or(denied("outside a link"))?;
        let (s, new) = {
            let mut mem = self.mem.lock();
            let s = mem.sessions.get_mut(&k).filter(|s| !s.viewed && s.peer == *m.dev() && s.sent).ok_or(missing("session"))?;
            let new = s.phase != SessionPhase::Open;
            if new { (s.at, s.phase) = (now, SessionPhase::Open); s.out = Some(self.outgoing(conn.clone())); }
            s.until = now + r.seconds_left.min(720 * 60) as u64 * 1000;
            (s.clone(), new)
        };
        if new { misc::start_session(t, &misc::SessionRow { id: k, viewed: false, peer: s.peer, grant: None, scopes: s.scopes.clone(), via: self.via(&k, &conn).into(), started: now, ended: None, reason: None, bytes_out: 0, bytes_in: 0 })?; }
        fx.changed(What::Sessions);
        fx.then(move |n| { n.time_session(&k); if new { n.host.event(Event::SessionStart { session: hex(&k), device: hex(&s.peer), viewed: false, media: s.media.clone(), scopes: s.scopes, until_ms: s.until as i64 }); } });
        Ok(())
    }

    // -------------------------------------------------------------- while it runs
    /// One queue per session keeps touches in order. What was meant for an interrupted picture is not sent later.
    fn outgoing(&self, c: Arc<Conn>) -> Outgoing {
        let (tx, mut rx) = mpsc::unbounded_channel::<(pb::Envelope, bool)>();
        self.go(async move { while let Some((env, pointer)) = rx.recv().await { if !c.is_open() { continue } let _ = if pointer { c.pointer(&env).await } else { c.envelope(&env).await }; } });
        tx
    }
    fn into_session(&self, session: &str, scope: &str, pointer: bool, body: impl FnOnce(&Session, u64) -> Body) -> Res<()> {
        let (k, now) = (id(session)?, self.now());
        let m = self.mem.lock();
        let s = m.sessions.get(&k).filter(|s| s.phase == SessionPhase::Open && (scope.is_empty() || (!s.viewed && s.has(scope)))).ok_or(missing("session"))?;
        s.out.as_ref().ok_or(Fail::Offline)?.send((pb::Envelope::new(None, now, 30, body(s, now)), pointer)).map_err(|_| Fail::Offline)
    }
    pub(crate) fn on_input(&self, fx: &mut Fx, m: &Msg, e: &pb::InputEvent) -> Res<()> {
        let k = self.session_for(m, "screen.control").ok_or(denied("screen.control"))?;
        let input = match e.what.as_ref().ok_or(input("event"))? {
            pb::input_event::What::Touch(t) => {
                let phase = [Phase::Down, Phase::Move, Phase::Up, Phase::Cancel][t.phase.clamp(0, 3) as usize];
                // Moves may overtake each other or get lost. An old one is worth nothing.
                { let mut mem = self.mem.lock(); let s = mem.sessions.get_mut(&k).ok_or(missing("session"))?; if phase == Phase::Move && e.seq < s.last_move { return Ok(()) } s.last_move = s.last_move.max(e.seq); }
                Input::Touch { phase, fingers: t.fingers.iter().take(10).map(|f| Finger { id: f.id as i32, x: f.x.min(65_535) as i32, y: f.y.min(65_535) as i32 }).collect(), frame_id: t.frame_id as i32 }
            }
            pb::input_event::What::Nav(n) => Input::Nav { key: *n as i32 },
            pb::input_event::What::Text(t) => Input::Text { text: t.clone() },
            pb::input_event::What::Key(c) => Input::Key { code: *c as i32 },
        };
        fx.event(Event::Input { session: hex(&k), seq: e.seq as i32, t_ms: e.t_ms as i32, input });
        Ok(())
    }
    pub(crate) fn on_stroke(&self, fx: &mut Fx, m: &Msg, s: &pb::Stroke) -> Res<()> {
        let k = self.session_for(m, "annotate").ok_or(denied("annotate"))?;
        if s.xy.len() > 2_000 { return Err(input("stroke")) }
        let shape = [Shape::Freehand, Shape::Arrow, Shape::Box, Shape::TapHere][s.shape.clamp(0, 3) as usize];
        fx.event(Event::Draw { session: hex(&k), stroke: Stroke { shape, xy: s.xy.iter().map(|v| *v as i32).collect(), color: s.color as i64, lives_ms: s.lives_ms.clamp(500, 60_000) as i32, frame_id: s.frame_id as i32, clear: s.clear } });
        Ok(())
    }
    pub(crate) fn on_media_control(&self, fx: &mut Fx, m: &Msg, c: &pb::MediaControl) -> Res<()> {
        let what = [MediaWish::FlipCamera, MediaWish::Torch, MediaWish::Mute, MediaWish::Pause, MediaWish::MaxKbps, MediaWish::MaxFps][c.what.clamp(0, 5) as usize];
        let b = m.conn.as_ref().ok_or(denied("outside a link"))?.binding;
        let k = self.mem.lock().sessions.iter().find(|(_, s)| s.phase == SessionPhase::Open && s.peer == *m.dev() && s.conn.as_ref().is_some_and(|x| x.binding == b) && (!matches!(what, MediaWish::FlipCamera | MediaWish::Torch) || (s.viewed && s.has("cam.view")))).map(|s| *s.0).ok_or(denied("no session"))?;
        fx.event(Event::Control { session: hex(&k), what, value: c.value as i32 });
        Ok(())
    }

    // -------------------------------------------------------------- the end
    pub(crate) fn on_session_end(&self, t: &Db, fx: &mut Fx, m: &Msg, e: &pb::SessionEnd) -> Res<()> {
        let peer = *m.dev();
        if e.all {
            // Whatever that phone allowed before is void. What it has allowed since then stays.
            for tok in grants::held(t, &peer, m.now)? { if let Ok(c) = token::peek(&tok) && c.not_before_s < m.env.sent_ms / 1000 { grants::drop_held(t, &peer, &c.grant_id)?; } }
            fx.changed(What::Access);
            fx.then(move |n| n.end_sessions_with(&peer, "kill_all"));
            return Ok(())
        }
        let k = ids::id(&e.session_id).ok_or(input("session"))?;
        let reason = e.reason.chars().take(30).collect::<String>();
        fx.then(move |n| { let mine = n.mem.lock().sessions.get(&k).is_some_and(|s| s.peer == peer); if mine { n.finish(&k, if reason.is_empty() { "peer_left" } else { &reason }, false) } });
        Ok(())
    }
    /// The app hears it first and stops at once; the database and the other phone come after.
    pub(crate) fn finish(&self, k: &Id, reason: &str, tell: bool) {
        let Some(s) = ({ let mut m = self.mem.lock(); m.timers.remove(&Timer::Session(*k)); m.sessions.remove(k) }) else { return };
        self.host.event(Event::SessionStop { session: hex(k), reason: reason.into() });
        let now = self.now();
        let stored = REASONS.iter().find(|r| **r == reason).copied().unwrap_or("error");
        let _ = self.write(|t, fx| {
            fx.changed(What::Sessions);
            if s.phase == SessionPhase::Open {
                misc::end_session(t, k, stored, 0, 0, now)?;
                if s.viewed { audit::append(t, now, None, Some(k), "session_end", json!({ "reason": reason, "seconds": now.saturating_sub(s.at) / 1000 }))?; }
            } else if s.viewed && !s.standing && let Some(g) = &s.grant { grants::revoke(t, g, now)?; }
            let refused = !s.viewed && s.phase != SessionPhase::Open && !matches!(reason, "peer_left");
            if refused { let u = circle::peer(t, &s.peer)?.map_or([0; 16], |p| p.user_id); fx.notify(Notice { who: circle::name_of(t, &u)?.unwrap_or_default().0, user: hex(&u), device: hex(&s.peer), what: s.scopes.join(" "), text: reason.into(), ..Notice::new(NoticeKind::SessionRefused, Level::Normal, format!("session:{}", hex(k)), now) }); }
            Ok(())
        });
        let end = pb::SessionEnd { session_id: k.to_vec(), reason: reason.into(), all: false };
        let (n, k, own) = (self.arc(), *k, self.mem.lock().rtc.contains_key(k));
        self.go(async move {
            if tell {
                let sent = match s.conn.as_ref().filter(|c| c.is_open()) { Some(c) => c.envelope(&pb::Envelope::new(None, now, 60, Body::SessionEnd(end.clone()))).await.is_ok(), None => false };
                if !sent { n.tell(&s.peer, Body::SessionEnd(end)); } else { sleep(Duration::from_millis(200)).await; }
            }
            if own { n.rtc_close(&k); }
        });
        if s.guest { self.guest_leaves(&s.peer); }
    }
    pub(crate) fn session_lost(&self, k: &Id) {
        let now = self.now();
        { let mut m = self.mem.lock(); let Some(s) = m.sessions.get_mut(k) else { return }; s.lost.get_or_insert(now); }
        self.time_session(k);
    }
    /// A link closed. Sessions on it have half a minute to get it back.
    pub(crate) fn conn_down(&self, c: &Arc<Conn>) { let v: Vec<Id> = self.mem.lock().sessions.iter().filter(|s| s.1.conn.as_ref().is_some_and(|x| x.binding == c.binding)).map(|s| *s.0).collect(); for k in v { self.session_lost(&k); } }
    fn deadline(s: &Session) -> u64 {
        let end = match s.phase { SessionPhase::Asking => s.at + ANSWER_MS, SessionPhase::Connecting => s.at + if s.needs_code { CHALLENGE_S * 1000 } else { CONNECT_MS }, SessionPhase::Open => s.until };
        s.lost.map_or(end, |l| end.min(l + LOST_MS))
    }
    fn time_session(&self, k: &Id) { let at = self.mem.lock().sessions.get(k).map(Self::deadline); if let Some(at) = at { self.set_timer(Timer::Session(*k), at); } }
    pub(crate) fn session_timer(&self, k: &Id) {
        let now = self.now();
        let Some(s) = self.mem.lock().sessions.get(k).cloned() else { return };
        if Self::deadline(&s) > now { return self.time_session(k) }
        let reason = match s.phase { SessionPhase::Asking => "no_answer", SessionPhase::Connecting => "network", SessionPhase::Open if s.until <= now => "expired", SessionPhase::Open => "network" };
        self.finish(k, reason, true);
    }
}

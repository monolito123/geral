//! Emergencies: SOS, crash, check-ins, timed escorts and the medical card. These use every route at once and never
//! wait for a server.
use crate::{api::*, node::*, position::{coord, Coord}, recv::Msg, send::Post};
use circle_crypto::handle::Class;
use circle_engine::{crash::{Crash, Imu}, geo, sos};
use circle_proto::{ids, location::{self, Point}, pb, sign, Body, Id, Message};
use circle_store::{circle, misc, queue, safety::{self as db, CAUSES}, track, Db};
use serde::{Deserialize, Serialize};

#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq)]
pub enum Cause { Hold, Button, Widget, Crash, Escort, Test }
#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq)]
pub enum Reply { Seen, OnMyWay, CalledHelp }
#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq)]
pub enum CloseReason { Safe, FalseAlarm }
/// One reading of the motion sensors: acceleration in g with gravity in it, turning rate in °/s, air pressure in Pa.
#[derive(uniffi::Record, Clone, Copy, Debug)]
pub struct ImuReading { pub at_ms: i64, pub x: f64, pub y: f64, pub z: f64, pub spin: f64, pub pressure_pa: Option<f64> }
#[derive(uniffi::Record, Clone, Debug)]
pub struct Answered { pub device: String, pub who: String, /** `trying`, `sent`, `seen`, `answered` or `failed` */ pub state: String, pub channel: String, pub reply: String, pub at_ms: i64 }
#[derive(uniffi::Record, Clone, Debug)]
pub struct Emergency {
    pub id: String, pub device: String, pub user: String, pub who: String, pub me: bool, pub cause: Cause, pub silent: bool, pub opened_ms: i64, /** 0: open */ pub closed_ms: i64, pub reason: String,
    pub at: Option<Coord>, pub accuracy_m: f64, pub battery: i32, pub answers: Vec<Answered>, pub has_sound: bool,
}
/// The countdown before an SOS goes out.
#[derive(uniffi::Record, Clone, Debug)]
pub struct Countdown { pub cause: Cause, pub silent: bool, pub sends_ms: i64 }
#[derive(uniffi::Record, Clone, Debug)]
pub struct CheckInInfo { pub user: String, pub who: String, pub at_ms: i64, pub at: Option<Coord>, pub note: String }
#[derive(uniffi::Record, Clone, Debug)]
pub struct EscortInfo { pub id: String, pub circle: String, pub user: String, pub who: String, pub me: bool, pub place: String, pub to: Option<Coord>, pub started_ms: i64, pub due_ms: i64, pub alarm_ms: i64, pub overdue: bool }
#[derive(uniffi::Record, Clone, Debug, Default, PartialEq)]
pub struct IceContact { pub name: String, pub relation: String, pub phone: String }
#[derive(uniffi::Record, Clone, Debug, Default, PartialEq)]
pub struct IceInfo { pub full_name: String, pub birth_date: String, pub blood_type: String, pub allergies: Vec<String>, pub conditions: Vec<String>, pub medicines: Vec<String>, pub contacts: Vec<IceContact>, pub instructions: String, pub language: String }

/// A countdown survives a restart of the app.
#[derive(Serialize, Deserialize, Clone, Debug)]
pub(crate) struct Pending { cause: u8, silent: bool, at: u64 }
/// This phone's own open SOS.
#[derive(Clone, Debug)]
pub(crate) struct OwnSos { pub id: Id, pub cause: i32, pub since: u64, pub step: u32, pub answered: bool }

const LINGER_MS: u64 = 60_000;
const SOUND_PART: usize = 4_096;
const TRUST_SOS_MS: u64 = 24 * HOUR;
fn cause(s: &str) -> Cause { [Cause::Hold, Cause::Button, Cause::Widget, Cause::Crash, Cause::Escort, Cause::Test][CAUSES.iter().position(|c| *c == s).unwrap_or(0)] }

#[uniffi::export]
impl Node {
    // -------------------------------------------------------------- SOS
    /// Starts the countdown: ten seconds, or thirty after a crash. Silent: no sound and no picture on this phone.
    pub fn sos_start(&self, cause: Cause, silent: bool) -> Res<()> {
        let now = self.now();
        if self.mem.lock().own_sos.is_some() { return Err(denied("an SOS is open")) }
        let at = now + if cause == Cause::Crash { sos::CRASH_COUNTDOWN_MS } else { sos::COUNTDOWN_MS };
        self.write(|t, fx| {
            if misc::get::<Pending>(t, "sos")?.is_some() { return Ok(()) }                     // a second press changes nothing
            misc::set(t, "sos", &Pending { cause: cause as u8, silent, at })?;
            fx.changed(What::Safety);
            fx.then(move |n| n.set_timer(Timer::SosCount, at));
            Ok(())
        })
    }
    pub fn sos_countdown(&self) -> Option<Countdown> {
        let p: Pending = self.store.read(|c| misc::get(c, "sos")).ok()??;
        Some(Countdown { cause: [Cause::Hold, Cause::Button, Cause::Widget, Cause::Crash, Cause::Escort, Cause::Test][p.cause.min(5) as usize], silent: p.silent, sends_ms: p.at as i64 })
    }
    pub fn sos_cancel(&self) -> Res<()> { self.write(|t, fx| { misc::unset(t, "sos")?; db::crash_outcome(t, false)?; fx.changed(What::Safety); fx.then(|n| { n.mem.lock().timers.remove(&Timer::SosCount); }); Ok(()) }) }
    /// Without waiting for the end of the countdown.
    pub fn sos_now(&self) -> Res<()> { self.open_own_sos() }
    /// Only the person who opened it closes it, after the phone has checked that it is them.
    pub fn sos_close(&self, reason: CloseReason) -> Res<()> {
        let (me, now) = (self.me()?, self.now());
        let Some(own) = self.mem.lock().own_sos.take() else { return Err(missing("open SOS")) };
        let reason = match reason { CloseReason::Safe => "safe", CloseReason::FalseAlarm => "false_alarm" };
        self.write(|t, fx| {
            db::close_sos(t, &own.id, &me.user, reason, now)?;
            let s = pb::Sos { sos_id: own.id.to_vec(), phase: 2, cause: own.cause, step: own.step + 1, close_reason: reason.into(), ..Default::default() };
            self.post_family(t, fx, Body::Sos(s), &Post::new(queue::SOS).wake(Class::Alert).ttl(86_400))?;
            fx.changed(What::Safety);
            fx.then(move |n| { { let mut m = n.mem.lock(); m.timers.remove(&Timer::SosUpdate); m.timers.remove(&Timer::SosQuiet); } n.telegram_sos(own.id, false); n.replan(); });
            Ok(())
        })
    }
    /// The answer of someone who was alerted.
    pub fn sos_reply(&self, sos_id: String, reply: Reply) -> Res<()> {
        let k = id(&sos_id)?;
        self.write(|t, fx| {
            let s = db::sos(t, &k)?.ok_or(missing("SOS"))?;
            let kind = reply as i32;
            misc::set(t, &format!("sos-reply:{}", hex(&k)), &(kind, self.now()))?;
            self.post(t, fx, &s.device, self.shared(t, &s.device)?, Body::SosReply(pb::SosReply { sos_id: k.to_vec(), kind }), Post::new(queue::SOS).wake(Class::Alert).ttl(86_400))?;
            Ok(())
        })
    }
    /// Thirty seconds of sound around the phone, recorded only if the owner chose that beforehand. Opus in Ogg.
    pub fn sos_sound(&self, opus: Vec<u8>) -> Res<()> {
        let Some(own) = self.mem.lock().own_sos.clone() else { return Err(missing("open SOS")) };
        if opus.is_empty() || opus.len() > 64 * SOUND_PART { return Err(input("sound")) }
        self.write(|t, fx| {
            let n = opus.len().div_ceil(SOUND_PART) as u32;
            for (i, part) in opus.chunks(SOUND_PART).enumerate() {
                db::add_clip(t, &own.id, i as u32, n, part)?;
                self.post_family(t, fx, Body::SosClip(pb::SosClip { sos_id: own.id.to_vec(), index: i as u32, count: n, opus: part.to_vec() }), &Post::normal().ttl(86_400))?;
            }
            fx.then(move |n| n.telegram_sound(own.id, opus));
            Ok(())
        })
    }
    pub fn emergency_sound(&self, sos_id: String) -> Res<Vec<u8>> { let k = id(&sos_id)?; self.store.read(|c| db::clip(c, &k))?.ok_or(missing("sound")) }
    /// Open ones first, then the last twenty.
    pub fn emergencies(&self) -> Res<Vec<Emergency>> {
        let me = self.me()?;
        Ok(self.store.read(|c| {
            let mut all = db::incidents(c, 20)?;
            all.sort_by_key(|s| s.closed.is_some());
            all.into_iter().map(|s| {
                let mine = s.device == me.device;
                let user = if mine { me.user } else { circle::peer(c, &s.device)?.map_or([0; 16], |p| p.user_id) };
                let p = misc::get::<(i32, i32, u32, u64)>(c, &format!("sos-at:{}", hex(&s.id)))?.or(if mine { track::latest(c, &s.device)?.map(|p| (p.lat_e7, p.lon_e7, p.acc_dm, p.t)) } else { None });
                let answers = db::deliveries(c, &s.id)?.into_iter().map(|d| {
                    let dev: Option<Id> = ids::id(&d.target);
                    let u = dev.and_then(|x| circle::peer(c, &x).ok().flatten()).map(|p| p.user_id);
                    Answered { device: hex(&d.target), who: u.and_then(|u| circle::name_of(c, &u).ok().flatten()).map(|n| n.0).unwrap_or_else(|| if d.channel == "telegram" { "Telegram".into() } else { String::new() }), state: d.state, channel: d.channel, reply: d.remote_ref.unwrap_or_default(), at_ms: d.at as i64 }
                }).collect();
                Ok(Emergency { id: hex(&s.id), device: hex(&s.device), user: hex(&user), who: circle::name_of(c, &user)?.unwrap_or_default().0, me: mine, cause: cause(&s.cause), silent: s.silent, opened_ms: s.opened as i64, closed_ms: s.closed.unwrap_or(0) as i64, reason: s.reason.unwrap_or_default(),
                    at: p.map(|p| coord(p.0, p.1, p.3)), accuracy_m: p.map_or(0.0, |p| p.2 as f64 / 10.0), battery: db::health(c, &s.device)?.map_or(0, |h| h.0.battery as i32), answers, has_sound: db::clip(c, &s.id)?.is_some() })
            }).collect()
        })?)
    }

    // -------------------------------------------------------------- crash detection
    /// Readings at high rate, only asked for while driving with crash detection on.
    pub fn imu(&self, readings: Vec<ImuReading>) -> Res<()> {
        let hit = { let mut g = self.follow.lock(); if !g.crash_on { return Ok(()) } readings.into_iter().filter_map(|r| g.crash.motion(Imu { t: r.at_ms.max(0) as u64, a: [r.x, r.y, r.z], spin: r.spin, pa: r.pressure_pa })).last() };
        match hit { Some(c) => self.crashed(c), None => Ok(()) }
    }

    // -------------------------------------------------------------- check-ins
    pub fn check_in(&self, circle: String, note: String) -> Res<()> {
        let (me, k, now) = (self.me()?, id(&circle)?, self.now());
        self.write(|t, fx| {
            circle::circle(t, &k)?;
            let p = track::latest(t, &me.device)?;
            let note: String = note.trim().chars().take(200).collect();
            db::add_check_in(t, &db::CheckIn { id: ids::uuid7(now), circle: k, device: me.device, at: now, lat_e7: p.map(|p| p.lat_e7), lon_e7: p.map(|p| p.lon_e7), note: note.clone() })?;
            fx.changed(What::Safety);
            self.post_circle(t, fx, &k, Body::CheckIn(pb::CheckIn { r#where: p.map(|p| self.here(&me, p)), note, ask: false }), Post::alert().ttl(86_400))
        })
    }
    /// "Please check in", to one person.
    pub fn ask_check_in(&self, circle: String, user: String) -> Res<()> {
        let (k, u) = (id(&circle)?, id(&user)?);
        self.write(|t, fx| {
            if self.count_recent(t, "ask_check_in", HOUR)? >= 6 { return Err(Fail::Refused { why: "too often".into() }) }
            circle_store::audit::append(t, self.now(), None, None, "ask_check_in", serde_json::json!({ "user": hex(&u) }))?;
            for p in circle::peers_of_user(t, &u)? { self.post(t, fx, &p.device_id, Some(k), Body::CheckIn(pb::CheckIn { ask: true, ..Default::default() }), Post::alert().ttl(3_600))?; }
            Ok(())
        })
    }
    pub fn check_ins(&self, circle: String, since_ms: i64) -> Res<Vec<CheckInInfo>> {
        let (me, k) = (self.me()?, id(&circle)?);
        Ok(self.store.read(|c| Ok(db::check_ins(c, &k, since_ms.max(0) as u64)?.into_iter().map(|x| {
            let u = if x.device == me.device { me.user } else { circle::peer(c, &x.device).ok().flatten().map_or([0; 16], |p| p.user_id) };
            CheckInInfo { user: hex(&u), who: circle::name_of(c, &u).ok().flatten().unwrap_or_default().0, at_ms: x.at as i64, at: x.lat_e7.zip(x.lon_e7).map(|(a, b)| coord(a, b, x.at)), note: x.note }
        }).collect()))?)
    }

    // -------------------------------------------------------------- escorts
    /// "Walk me home": the circle is alarmed if the owner neither arrives nor answers in time.
    pub fn escort_start(&self, circle: String, place: Option<String>, to: Option<Coord>, minutes: i32) -> Res<String> {
        let (me, k, now) = (self.me()?, id(&circle)?, self.now());
        if !(1..=1_440).contains(&minutes) { return Err(input("minutes")) }
        let place = place.map(|p| id(&p)).transpose()?;
        self.write(|t, fx| {
            circle::circle(t, &k)?;
            if db::running_escorts(t)?.iter().any(|e| e.device == me.device) { return Err(denied("an escort is running")) }
            let dest = match (&place, &to) { (Some(p), _) => { let p = track::place(t, p)?.ok_or(missing("place"))?; Some((p.lat_e7, p.lon_e7)) } (None, Some(c)) => Some((geo::e7(c.lat), geo::e7(c.lon))), _ => None };
            let e = db::Escort { id: ids::uuid7(now), circle: k, device: me.device, place, lat_e7: dest.map(|d| d.0), lon_e7: dest.map(|d| d.1), started: now, due: now + minutes as u64 * MINUTE, grace_s: 300, state: "running".into() };
            self.put_escort(t, fx, &e, 0)?;
            Ok(hex(&e.id))
        })
    }
    pub fn escort_extend(&self, minutes: i32) -> Res<()> { self.own_escort(|e, now| { e.due = e.due.max(now) + minutes.clamp(1, 1_440) as u64 * MINUTE; e.state = "extended".into(); 1 }) }
    pub fn escort_arrived(&self) -> Res<()> { self.own_escort(|e, _| { e.state = "arrived".into(); 2 }) }
    pub fn escort_cancel(&self) -> Res<()> { self.own_escort(|e, _| { e.state = "cancelled".into(); 4 }) }
    pub fn escorts(&self) -> Res<Vec<EscortInfo>> {
        let me = self.me()?;
        Ok(self.store.read(|c| Ok(db::running_escorts(c)?.into_iter().map(|e| {
            let u = if e.device == me.device { me.user } else { circle::peer(c, &e.device).ok().flatten().map_or([0; 16], |p| p.user_id) };
            EscortInfo { id: hex(&e.id), circle: hex(&e.circle), user: hex(&u), who: circle::name_of(c, &u).ok().flatten().unwrap_or_default().0, me: e.device == me.device, place: e.place.and_then(|p| track::place(c, &p).ok().flatten()).map(|p| p.name).unwrap_or_default(),
                to: e.lat_e7.zip(e.lon_e7).map(|(a, b)| coord(a, b, 0)), started_ms: e.started as i64, due_ms: e.due as i64, alarm_ms: (e.due + e.grace_s as u64 * 1000) as i64, overdue: e.state == "overdue" }
        }).collect()))?)
    }

    // -------------------------------------------------------------- the medical card
    /// An empty card erases it everywhere.
    pub fn set_ice(&self, card: IceInfo) -> Res<()> {
        let (me, now) = (self.me()?, self.now());
        let cut = |s: String, n: usize| s.trim().chars().take(n).collect::<String>();
        let list = |v: Vec<String>| v.into_iter().map(|s| cut(s, 80)).filter(|s| !s.is_empty()).take(12).collect::<Vec<_>>();
        self.write(|t, fx| {
            let version = db::ice(t, &me.user)?.map_or(0, |c| c.version) + 1;
            let mut w = pb::IceCard { full_name: cut(card.full_name, 80), birth_date: cut(card.birth_date, 20), blood_type: cut(card.blood_type, 10), allergies: list(card.allergies), conditions: list(card.conditions), medicines: list(card.medicines),
                contacts: card.contacts.into_iter().take(5).map(|c| pb::ice_card::Contact { name: cut(c.name, 60), relation: cut(c.relation, 30), phone: cut(c.phone, 30) }).collect(), instructions: cut(card.instructions, 800), language: cut(card.language, 10), version, sig: vec![] };
            w.sig = sign::sign(&me.sign, sign::ICE, &w.encode_to_vec());
            db::save_ice(t, &me.user, &w, now)?;
            fx.changed(What::Safety);
            self.post_family(t, fx, Body::IceCard(w), &Post::control().merge("ice"))
        })
    }
    pub fn ice(&self, user: String) -> Res<Option<IceInfo>> {
        let u = id(&user)?;
        Ok(self.store.read(|c| db::ice(c, &u))?.filter(|c| !(c.full_name.is_empty() && c.contacts.is_empty() && c.blood_type.is_empty() && c.instructions.is_empty() && c.allergies.is_empty() && c.conditions.is_empty() && c.medicines.is_empty())).map(|c| IceInfo {
            full_name: c.full_name, birth_date: c.birth_date, blood_type: c.blood_type, allergies: c.allergies, conditions: c.conditions, medicines: c.medicines, contacts: c.contacts.into_iter().map(|c| IceContact { name: c.name, relation: c.relation, phone: c.phone }).collect(), instructions: c.instructions, language: c.language }))
    }
}

impl Node {
    /// Every phone of every circle, each once.
    pub(crate) fn post_family(&self, t: &Db, fx: &mut Fx, body: Body, p: &Post) -> Res<()> {
        for d in circle::peers(t)? { if !circle::is_blocked(t, &d.user_id)? && let Some(k) = self.shared(t, &d.device_id)? { self.post(t, fx, &d.device_id, Some(k), body.clone(), p.clone())?; } }
        Ok(())
    }
    pub(crate) fn here(&self, me: &Me, p: Point) -> pb::LocationBatch { location::pack(&me.device, &[Point { seq: 0, ..p }], 0, 0, 7, false) }
    fn sos_message(&self, t: &Db, own: &OwnSos, phase: i32) -> Res<pb::Sos> {
        let me = self.me()?;
        Ok(pb::Sos { sos_id: own.id.to_vec(), phase, cause: own.cause, step: own.step, r#where: track::latest(t, &me.device)?.map(|p| self.here(&me, p)), battery: db::health(t, &me.device)?.map_or(0, |h| h.0.battery),
            ice_version: db::ice(t, &me.user)?.map_or(0, |c| c.version), audio_offered: misc::get(t, "sos_audio")?.unwrap_or(false), close_reason: String::new() })
    }
    /// The countdown is over.
    pub(crate) fn open_own_sos(&self) -> Res<()> {
        let (me, now) = (self.me()?, self.now());
        let own = self.write(|t, fx| {
            let Some(p) = misc::get::<Pending>(t, "sos")? else { return Ok(None) };
            misc::unset(t, "sos")?;
            self.begin_sos(t, fx, &me, p.cause as i32, p.silent, now).map(Some)
        })?;
        if let Some(own) = own { self.sos_is_open(own); }
        Ok(())
    }
    fn begin_sos(&self, t: &Db, fx: &mut Fx, me: &Me, cause: i32, silent: bool, now: u64) -> Res<OwnSos> {
        let own = OwnSos { id: ids::uuid7(now), cause, since: now, step: 0, answered: false };
        db::open_sos(t, &own.id, &me.device, CAUSES[cause.clamp(0, 5) as usize], silent, Some(now), now)?;
        db::crash_outcome(t, true)?;
        let m = self.sos_message(t, &own, 0)?;
        self.post_family(t, fx, Body::Sos(m), &Post::new(queue::SOS).wake(Class::Critical).ttl(86_400))?;
        for d in circle::peers(t)? { if circle::shared_circles(t, &d.device_id)?.is_empty() { continue } db::delivery(t, &own.id, "nostr", &d.device_id, "trying", now, None, None)?; }
        fx.changed(What::Safety);
        Ok(own)
    }
    fn sos_is_open(&self, own: OwnSos) {
        let (k, now) = (own.id, self.now());
        self.mem.lock().own_sos = Some(own);
        self.set_timer(Timer::SosUpdate, now + 2_000);
        self.set_timer(Timer::SosQuiet, now + sos::NO_ANSWER_MS);
        self.replan();
        self.publish_slots(false);
        self.telegram_sos(k, true);
        self.beacon_sos();
    }
    /// At start: an SOS that was open when the app died is still open.
    pub(crate) fn resume_safety(&self) -> Res<()> {
        let (me, now) = (self.me()?, self.now());
        let (pending, open, escorts) = self.store.read(|c| Ok((misc::get::<Pending>(c, "sos")?, db::open_incidents(c)?, db::running_escorts(c)?)))?;
        if let Some(p) = pending { self.set_timer(Timer::SosCount, p.at); }
        if let Some(s) = open.into_iter().find(|s| s.device == me.device) {
            let answered = self.store.read(|c| db::is_answered(c, &s.id))?;
            self.mem.lock().own_sos = Some(OwnSos { id: s.id, cause: cause(&s.cause) as i32, since: s.opened, step: (now.saturating_sub(s.opened) / 1000) as u32, answered });
            self.set_timer(Timer::SosUpdate, now);
            if !answered { self.set_timer(Timer::SosQuiet, now + sos::NO_ANSWER_MS); }
        }
        for e in escorts { self.time_escort(&me, &e); }
        Ok(())
    }
    /// The position while an SOS is open: every two seconds to phones with a direct link, else every ten.
    pub(crate) fn sos_update(&self) -> Res<()> {
        let now = self.now();
        let Some(own) = ({ let mut m = self.mem.lock(); if let Some(s) = &mut m.own_sos { s.step += 1; } m.own_sos.clone() }) else { return Ok(()) };
        self.set_timer(Timer::SosUpdate, now + sos::update_every(now.saturating_sub(own.since), true).max(2_000));
        let (body, to) = self.store.read(|c| {
            let to: Vec<(Id, Option<Id>)> = circle::peers(c)?.into_iter().filter(|p| !circle::is_blocked(c, &p.user_id).unwrap_or(true)).map(|p| (p.device_id, circle::shared_circles(c, &p.device_id).ok().and_then(|k| k.first().copied()))).filter(|p| p.1.is_some()).collect();
            Ok((self.sos_message(c, &own, 1).ok(), to))
        })?;
        let Some(body) = body else { return Ok(()) };
        let relay_too = { let mut m = self.mem.lock(); let due = m.sos_relayed + sos::update_every(now.saturating_sub(own.since), false) <= now; if due { m.sos_relayed = now; } due };
        for (d, k) in to { if relay_too || self.conn(&d).is_some() { self.live_soon(d, k, Body::Sos(body.clone()), None); } }
        if relay_too { self.telegram_move(own.id); }
        Ok(())
    }
    /// A minute without an answer: alarm everyone once more and offer the owner a phone call.
    pub(crate) fn sos_unanswered(&self) -> Res<()> {
        let now = self.now();
        let Some(own) = self.mem.lock().own_sos.clone().filter(|s| !s.answered) else { return Ok(()) };
        self.write(|t, fx| {
            let m = self.sos_message(t, &own, 0)?;
            self.post_family(t, fx, Body::Sos(m), &Post::new(queue::SOS).wake(Class::Critical).ttl(86_400))?;
            fx.notify(Notice { reference: hex(&own.id), ..Notice::new(NoticeKind::SosNoAnswer, Level::Critical, "sos:own".into(), now) });
            Ok(())
        })
    }
    pub(crate) fn on_sos(&self, t: &Db, fx: &mut Fx, m: &Msg, s: &pb::Sos) -> Res<()> {
        let (k, me) = (ids::id(&s.sos_id).ok_or(input("SOS"))?, self.me()?);
        let name = CAUSES[s.cause.clamp(0, 5) as usize];
        let known = db::sos(t, &k)?;
        if known.as_ref().is_some_and(|x| x.device != *m.dev()) { return Err(denied("SOS of someone else")) }
        let key = format!("sos-step:{}", hex(&k));
        let last: u32 = misc::get(t, &key)?.unwrap_or(0);
        if let Some(b) = &s.r#where && let Some((d, p)) = location::unpack(b) && d == *m.dev() && let Some(p) = p.last() && (s.step >= last || known.is_none()) {
            track::add_batch(t, m.dev(), &[*p], s.battery, 0, 7, m.now)?;
            misc::set(t, &format!("sos-at:{}", hex(&k)), &(p.lat_e7, p.lon_e7, p.acc_dm, p.t))?;
            misc::set(t, &key, &s.step.max(last))?;
            fx.changed(What::Positions);
        }
        fx.changed(What::Safety);
        let level = if s.cause == 5 { Level::Urgent } else { Level::Critical };
        let n = Notice { what: name.into(), reference: hex(&k), ..self.about(t, m, NoticeKind::SosOpen, level, format!("sos:{}", hex(&k)))? };
        if s.phase == 2 {
            if known.is_none() { db::open_sos(t, &k, m.dev(), name, false, Some(m.env.sent_ms), m.now)?; }
            for e in db::running_escorts(t)?.iter().filter(|e| e.device == *m.dev() && e.state == "overdue") { db::escort_state(t, &e.id, "escalated")?; }
            if db::close_sos(t, &k, m.user(), if s.close_reason == "false_alarm" { "false_alarm" } else { "safe" }, m.now)? { fx.notify(Notice { kind: NoticeKind::SosClosed, level: Level::Normal, text: s.close_reason.clone(), ..n }); }
            return Ok(())
        }
        // An old call that arrives late is history, not an alarm.
        if known.as_ref().is_some_and(|x| x.closed.is_some()) || m.now.saturating_sub(m.env.sent_ms) > TRUST_SOS_MS { return Ok(()) }
        let new = db::open_sos(t, &k, m.dev(), name, false, Some(m.env.sent_ms), m.now)?;
        let replied: Option<(i32, u64)> = misc::get(t, &format!("sos-reply:{}", hex(&k)))?;
        if new || (s.phase == 0 && replied.is_none()) { fx.notify(n); }
        if new && me.device != *m.dev() { let d = *m.dev(); fx.then(move |n| { n.go({ let n = n.arc(); async move { n.link_to(&d).await; } }); }); }
        Ok(())
    }
    pub(crate) fn on_sos_reply(&self, t: &Db, fx: &mut Fx, m: &Msg, r: &pb::SosReply) -> Res<()> {
        let (k, me) = (ids::id(&r.sos_id).ok_or(input("SOS"))?, self.me()?);
        if db::sos(t, &k)?.is_none_or(|s| s.device != me.device) { return Err(missing("SOS")) }
        let what = ["seen", "on_my_way", "called_help"][r.kind.clamp(0, 2) as usize];
        let channel = match &m.conn { Some(c) if c.route() == "lan" => "lan", Some(_) => "webrtc", None => "nostr" };
        for old in db::deliveries(t, &k)?.iter().filter(|d| d.target == m.dev() && d.channel != channel) { db::delivery(t, &k, &old.channel, &old.target, if r.kind == 0 { "seen" } else { "answered" }, m.now, None, Some(what))?; }
        db::delivery(t, &k, channel, m.dev(), if r.kind == 0 { "seen" } else { "answered" }, m.now, None, Some(what))?;
        fx.changed(What::Safety);
        fx.notify(Notice { what: what.into(), reference: hex(&k), ..self.about(t, m, NoticeKind::SosAnswer, Level::Urgent, format!("answer:{}", hex(m.user())))? });
        fx.then(move |n| { let mut m = n.mem.lock(); if let Some(s) = m.own_sos.as_mut().filter(|s| s.id == k) { s.answered = true; } m.timers.remove(&Timer::SosQuiet); });
        Ok(())
    }
    pub(crate) fn on_sos_clip(&self, t: &Db, fx: &mut Fx, m: &Msg, c: &pb::SosClip) -> Res<()> {
        let k = ids::id(&c.sos_id).ok_or(input("SOS"))?;
        if db::sos(t, &k)?.is_none_or(|s| s.device != *m.dev()) || c.opus.len() > SOUND_PART { return Err(missing("SOS")) }
        if db::add_clip(t, &k, c.index, c.count, &c.opus)?.is_some() { fx.changed(What::Safety); }
        Ok(())
    }

    pub(crate) fn crashed(&self, c: Crash) -> Res<()> {
        let (now, last) = (self.now(), self.follow.lock().last);
        let i = c.impact;
        self.write(|t, fx| {
            db::add_crash(t, &db::Crash { id: ids::uuid7(now), at: i.t, lat_e7: last.map(|l| geo::e7(l.at.0)), lon_e7: last.map(|l| geo::e7(l.at.1)), peak_mg: (i.peak_g * 1000.0) as u32, delta_v_cms: (i.delta_v * 100.0) as u32, baro_pa: (i.pulse_pa != 0.0).then_some(i.pulse_pa as i32), before_cms: (i.before_mps * 100.0) as u32, after_cms: (c.after_mps.unwrap_or(0.0) * 100.0) as u32, score: c.score })?;
            fx.notify(Notice { number: c.score as i64, ..Notice::new(NoticeKind::CrashSuspected, Level::Critical, "crash".into(), now) });
            Ok(())
        })?;
        self.sos_start(Cause::Crash, false)
    }

    pub(crate) fn on_check_in(&self, t: &Db, fx: &mut Fx, m: &Msg, c: &pb::CheckIn) -> Res<()> {
        let k = m.circle()?;
        let n = Notice { text: c.note.chars().take(200).collect(), ..self.about(t, m, if c.ask { NoticeKind::CheckInAsked } else { NoticeKind::CheckIn }, Level::Normal, format!("check:{}", hex(m.user())))? };
        if !c.ask {
            let p = c.r#where.as_ref().and_then(location::unpack).filter(|x| x.0 == *m.dev()).and_then(|x| x.1.last().copied());
            if let Some(p) = p { track::add_batch(t, m.dev(), &[Point { seq: 0, ..p }], 0, 0, 7, m.now)?; }
            if !db::add_check_in(t, &db::CheckIn { id: m.id(), circle: k, device: *m.dev(), at: m.env.sent_ms, lat_e7: p.map(|p| p.lat_e7), lon_e7: p.map(|p| p.lon_e7), note: n.text.clone() })? { return Ok(()) }
            fx.changed(What::Safety);
        }
        fx.notify(n);
        Ok(())
    }

    // -------------------------------------------------------------- escorts
    fn put_escort(&self, t: &Db, fx: &mut Fx, e: &db::Escort, state: i32) -> Res<()> {
        let me = self.me()?;
        db::save_escort(t, e)?;
        fx.changed(What::Safety);
        let b = pb::Escort { escort_id: e.id.to_vec(), state, due_ms: e.due, grace_s: e.grace_s, dest_place: e.place.map(|p| p.to_vec()).unwrap_or_default(), lat_e7: e.lat_e7.unwrap_or(0), lon_e7: e.lon_e7.unwrap_or(0) };
        let (e, circle) = (e.clone(), e.circle);
        fx.then(move |n| n.time_escort(&me, &e));
        self.post_circle(t, fx, &circle, Body::Escort(b), Post::alert())
    }
    fn own_escort(&self, f: impl FnOnce(&mut db::Escort, u64) -> i32) -> Res<()> {
        let (me, now) = (self.me()?, self.now());
        self.write(|t, fx| {
            let mut e = db::running_escorts(t)?.into_iter().find(|e| e.device == me.device).ok_or(missing("escort"))?;
            let state = f(&mut e, now);
            fx.notify(Notice { gone: true, ..Notice::new(NoticeKind::EscortDue, Level::Urgent, "escort:own".into(), now) });
            self.put_escort(t, fx, &e, state)
        })
    }
    /// Alarms of this phone: at the due time for the traveller, a minute after the grace period for everyone else,
    /// so that a dead phone does not mean silence.
    fn time_escort(&self, me: &Me, e: &db::Escort) {
        let t = Timer::Escort(e.id);
        if !matches!(e.state.as_str(), "running" | "extended") { self.mem.lock().timers.remove(&t); return }
        let last = e.due + e.grace_s as u64 * 1000;
        self.set_timer(t, if e.device == me.device { if self.now() < e.due { e.due } else { last } } else { last + LINGER_MS });
    }
    pub(crate) fn escort_due(&self, k: &Id) -> Res<()> {
        let (me, now) = (self.me()?, self.now());
        let own = self.write(|t, fx| {
            let Some(mut e) = db::escort(t, k)?.filter(|e| matches!(e.state.as_str(), "running" | "extended")) else { return Ok(None) };
            if e.device != me.device {
                db::escort_state(t, k, "overdue")?;
                let u = circle::peer(t, &e.device)?.map_or([0; 16], |p| p.user_id);
                let (who, verified) = circle::name_of(t, &u)?.unwrap_or_default();
                fx.notify(Notice { who, verified, user: hex(&u), device: hex(&e.device), reference: hex(k), ..Notice::new(NoticeKind::EscortOverdue, Level::Critical, format!("escort:{}", hex(k)), now) });
                fx.changed(What::Safety);
                return Ok(None)
            }
            match sos::escort(e.due, e.grace_s, now) {
                sos::Escort::Escalate => {
                    e.state = "escalated".into();
                    self.put_escort(t, fx, &e, 3)?;
                    if self.mem.lock().own_sos.is_some() { return Ok(None) }
                    return self.begin_sos(t, fx, &me, 4, false, now).map(Some)
                }
                sos::Escort::Ask => fx.notify(Notice { number: (e.due + e.grace_s as u64 * 1000) as i64, ..Notice::new(NoticeKind::EscortDue, Level::Critical, "escort:own".into(), now) }),
                sos::Escort::Wait(_) => {}
            }
            fx.then(move |n| if let Ok(me) = n.me() { n.time_escort(&me, &e) });
            Ok(None)
        })?;
        if let Some(own) = own { self.sos_is_open(own); }
        Ok(())
    }
    pub(crate) fn on_escort(&self, t: &Db, fx: &mut Fx, m: &Msg, w: &pb::Escort) -> Res<()> {
        let (k, circle) = (ids::id(&w.escort_id).ok_or(input("escort"))?, m.circle()?);
        let old = db::escort(t, &k)?;
        if old.as_ref().is_some_and(|e| e.device != *m.dev()) { return Err(denied("escort of someone else")) }
        if w.due_ms > m.now + 2 * DAY || w.grace_s > 3_600 { return Err(input("escort")) }
        let (state, kind, level) = match w.state { 1 => ("extended", NoticeKind::EscortStarted, Level::Quiet), 2 => ("arrived", NoticeKind::EscortArrived, Level::Normal), 3 => ("overdue", NoticeKind::EscortOverdue, Level::Critical), 4 => ("cancelled", NoticeKind::EscortCancelled, Level::Normal), _ => ("running", NoticeKind::EscortStarted, Level::Normal) };
        // One at a time: a new one ends whatever was left of the last.
        for e in db::running_escorts(t)?.iter().filter(|e| e.device == *m.dev() && e.id != k) { db::escort_state(t, &e.id, "cancelled")?; }
        let e = db::Escort { id: k, circle, device: *m.dev(), place: ids::id(&w.dest_place), lat_e7: (w.lat_e7 != 0).then_some(w.lat_e7), lon_e7: (w.lon_e7 != 0).then_some(w.lon_e7), started: old.map_or(m.env.sent_ms, |o| o.started), due: w.due_ms, grace_s: w.grace_s, state: state.into() };
        db::save_escort(t, &e)?;
        fx.changed(What::Safety);
        let what = e.place.and_then(|p| track::place(t, &p).ok().flatten()).map(|p| p.name).unwrap_or_default();
        fx.notify(Notice { what, number: w.due_ms as i64, reference: hex(&k), ..self.about(t, m, kind, level, format!("escort:{}", hex(&k)))? });
        fx.then(move |n| if let Ok(me) = n.me() { n.time_escort(&me, &e) });
        Ok(())
    }
    /// Reaching the destination ends the own escort.
    pub(crate) fn arrived_somewhere(&self, t: &Db, fx: &mut Fx, place: &Id) -> Res<()> {
        let me = self.me()?;
        let Some(mut e) = db::running_escorts(t)?.into_iter().find(|e| e.device == me.device) else { return Ok(()) };
        if e.place != Some(*place) { return Ok(()) }
        e.state = "arrived".into();
        fx.notify(Notice { gone: true, ..Notice::new(NoticeKind::EscortDue, Level::Urgent, "escort:own".into(), self.now()) });
        self.put_escort(t, fx, &e, 2)
    }
    /// A destination that is no place: within 100 m of it counts.
    pub(crate) fn near_destination(&self) -> Res<()> {
        let (me, last) = (self.me()?, self.follow.lock().last);
        let Some(l) = last else { return Ok(()) };
        let there = self.store.read(db::running_escorts)?.into_iter().any(|e| e.device == me.device && e.place.is_none() && e.lat_e7.zip(e.lon_e7).is_some_and(|(a, b)| geo::dist((geo::deg(a), geo::deg(b)), l.at) + l.acc_m.min(50.0) < 150.0));
        if there { self.escort_arrived()?; }
        Ok(())
    }

    pub(crate) fn on_ice(&self, t: &Db, fx: &mut Fx, m: &Msg, c: &pb::IceCard) -> Res<()> {
        let bare = pb::IceCard { sig: vec![], ..c.clone() }.encode_to_vec();
        if !sign::verify(&m.from.sign_pk, sign::ICE, &bare, &c.sig) { return Err(denied("signature of the card")) }
        if db::save_ice(t, m.user(), c, m.now)? { fx.changed(What::Safety); }
        Ok(())
    }
}

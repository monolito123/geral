//! Helping with a phone from afar: ring, lock, wipe, settings and a look at its condition.
use crate::{api::*, node::*, position::{health_info, HealthInfo}, recv::Msg, send::{Back, Post}};
use circle_crypto::handle::Class;
use circle_proto::{pb, pb::log_body::Op, sign, token, Body, Id};
use circle_store::{audit, circle, grants, safety, Db};
use serde_json::json;
use std::time::{Duration, Instant};
use tokio::time::sleep;

/// To be signed by this phone's hardware key after a biometric check. The other phone checks it.
#[derive(uniffi::Record, Clone, Debug)]
pub struct WipeOrder { pub device: String, pub at_ms: i64, pub to_sign: Vec<u8> }
#[derive(uniffi::Record, Clone, Debug)]
pub struct RemoteDiagnosis { pub phone: Diagnosis, /** there and back */ pub rtt_ms: i32, pub health: Option<HealthInfo> }

const SETTINGS: [(Setting, &str); 7] = [(Setting::Wifi, "wifi"), (Setting::Bluetooth, "bluetooth"), (Setting::Brightness, "brightness"), (Setting::Volume, "volume"), (Setting::BatterySaver, "battery_saver"), (Setting::Location, "location"), (Setting::AppPermissions, "app_permissions")];
const OUTCOMES: [Outcome; 4] = [Outcome::Done, Outcome::PanelShown, Outcome::NotPossible, Outcome::Refused];
/// A phone that is switched off gets lock and wipe when it comes back within a week. A ring would only startle by then.
const RING_S: u32 = 3_600;
const WEEK_S: u32 = 7 * 86_400;
fn wipe_text(target: &Id, at_ms: u64) -> Vec<u8> { sign::labelled(sign::WIPE, &[&target[..], &at_ms.to_be_bytes()].concat()) }

#[uniffi::export]
impl Node {
    /// Makes a phone ring at full volume, also when it is silent. `on` false stops it.
    pub fn ring(&self, device: String, on: bool, flash: bool) -> Res<()> { self.order(&device, "ring", Body::Ring(pb::Ring { on, for_s: 300, flash }), Post::control().wake(if on { Class::Critical } else { Class::Silent }).merge("ring").ttl(RING_S)) }
    /// Locks an Android phone and shows a message on it.
    pub fn lock(&self, device: String, message: String) -> Res<()> { self.order(&device, "lock", Body::Lock(pb::LockNow { message: message.trim().chars().take(200).collect() }), Post::control().wake(Class::Alert).merge("lock").ttl(WEEK_S)) }
    pub fn prepare_wipe(&self, device: String) -> Res<WipeOrder> { let (d, at) = (id(&device)?, self.now()); self.need_now(&device, "vault.wipe")?; Ok(WipeOrder { device, at_ms: at as i64, to_sign: wipe_text(&d, at) }) }
    /// Destroys everything this app keeps on that phone, and takes the phone out of all circles.
    pub fn wipe(&self, order: WipeOrder, signature: Vec<u8>) -> Res<()> {
        let (me, d) = (self.me()?, id(&order.device)?);
        if !sign::verify_hw(&me.hw_pk, &wipe_text(&d, order.at_ms as u64), &signature) { return Err(input("signature")) }
        self.order(&order.device, "vault.wipe", Body::VaultWipe(pb::VaultWipe { hw_sig: signature, at_ms: order.at_ms as u64 }), Post::control().wake(Class::Alert).ttl(WEEK_S))
    }
}

#[uniffi::export(async_runtime = "tokio")]
impl Node {
    /// Changes brightness or volume (0 to 100), or opens the right page of the settings over there. The answer says what really happened.
    pub async fn change_setting(&self, device: String, setting: Setting, value: i32) -> Res<Outcome> {
        self.need_now(&device, "settings.assist")?;
        match self.command(&device, Body::Setting(pb::SettingRequest { what: setting as i32, value }), 30).await? { Body::SettingResult(r) => Ok(OUTCOMES[r.outcome.clamp(0, 3) as usize]), _ => Err(Fail::Refused { why: "answer".into() }) }
    }
    pub async fn diagnose(&self, device: String) -> Res<RemoteDiagnosis> {
        self.need_now(&device, "diag.read")?;
        let start = Instant::now();
        let Body::Diag(r) = self.command(&device, Body::Diag(pb::DiagReport::default()), 30).await? else { return Err(Fail::Refused { why: "answer".into() }) };
        Ok(RemoteDiagnosis { rtt_ms: start.elapsed().as_millis() as i32, health: r.health.as_ref().map(|h| health_info(h, self.now())), phone: Diagnosis { disk_free: r.disk_free as i64, disk_total: r.disk_total as i64, ram_free: r.ram_free as i64, ram_total: r.ram_total as i64, os: r.os, model: r.model, net: r.net, uptime_h: r.uptime_h as i32 } })
    }
    /// The apps of an Android phone that can be started there.
    pub async fn remote_apps(&self, device: String) -> Res<Vec<AppInfo>> {
        self.need_now(&device, "app.list")?;
        match self.question(&device, Body::AppList(pb::AppList::default()), 20).await? { Body::AppList(l) => Ok(l.apps.into_iter().map(|a| AppInfo { package: a.package, label: a.label, version: a.version, bytes: a.bytes as i64 }).collect()), _ => Err(Fail::Refused { why: "answer".into() }) }
    }
}

impl Node {
    // -------------------------------------------------------------- asking
    /// Does this phone hold a standing permission of that phone? Saves a useless question.
    pub(crate) fn holds(&self, c: &Db, dev: &Id, scope: &str, now: u64) -> bool { grants::held(c, dev, now).unwrap_or_default().iter().any(|t| token::peek(t).is_ok_and(|c| c.scopes.contains_key(scope))) }
    pub(crate) fn need(&self, c: &Db, dev: &Id, scope: &str) -> Res<()> { if self.holds(c, dev, scope, self.now()) { Ok(()) } else { Err(denied(scope)) } }
    pub(crate) fn need_now(&self, device: &str, scope: &str) -> Res<()> { let d = id(device)?; self.store.read(|c| Ok(self.need(c, &d, scope)))? }
    fn order(&self, device: &str, scope: &str, body: Body, p: Post) -> Res<()> { let d = id(device)?; self.write(|t, fx| { self.need(t, &d, scope)?; self.post(t, fx, &d, self.shared(t, &d)?, body, p).map(|_| ()) }) }
    /// An urgent message must wake an Android phone at once; on an iPhone it may not show an alert that means nothing.
    pub(crate) fn urgent_class(&self, dev: &Id) -> Class { if self.store.read(|c| Ok(circle::peer(c, dev)?.is_some_and(|p| p.platform == "android"))).unwrap_or(false) { Class::Alert } else { Class::Silent } }
    /// A question with a short answer, over whatever route there is.
    pub(crate) async fn command(&self, device: &str, body: Body, wait_s: u64) -> Res<Body> {
        let d = id(device)?;
        match self.ask(&d, body, Some(self.urgent_class(&d)), Duration::from_secs(wait_s)).await? { Body::FileOpResult(r) if !r.ok => Err(Fail::Refused { why: r.error }), b => Ok(b) }
    }
    /// Asks the phone for something after the transaction, away from the network threads, and sends the answer.
    pub(crate) fn later(&self, fx: &mut Fx, f: impl FnOnce(&Node) -> Res<Body> + Send + 'static, b: Back) {
        fx.then(move |n| { let n = n.arc(); let k = n.clone(); k.go(async move {
            let r = n.blocking(f).await;
            n.reply(&b, r.unwrap_or_else(|e| Body::FileOpResult(pb::FileOpResult { ok: false, error: e.to_string(), entry: None })));
        }); });
    }

    // -------------------------------------------------------------- being asked
    pub(crate) fn on_ring(&self, t: &Db, fx: &mut Fx, m: &Msg, r: &pb::Ring) -> Res<()> {
        if let Err(e) = self.permit(t, m, "ring") { return self.say_no(t, fx, m, "ring", e) }
        let n = self.about(t, m, NoticeKind::Rang, Level::Critical, "ring".into())?;
        if !r.on { fx.event(Event::Ring { on: false, seconds: 0, flash: false, by: n.who.clone() }); fx.notify(Notice { gone: true, ..n }); return Ok(()) }
        if audit::count_since(t, m.dev(), "ring", m.now.saturating_sub(HOUR))? >= 6 { return self.say_no(t, fx, m, "ring", denied("six an hour")) }
        self.log_use(t, fx, m.from, m.conn.as_ref(), "ring", "ring", json!({}))?;
        fx.event(Event::Ring { on: true, seconds: r.for_s.clamp(5, 300) as i32, flash: r.flash, by: n.who.clone() });
        fx.notify(n);
        Ok(())
    }
    pub(crate) fn on_lock(&self, t: &Db, fx: &mut Fx, m: &Msg, l: &pb::LockNow) -> Res<()> {
        if let Err(e) = self.permit(t, m, "lock") { return self.say_no(t, fx, m, "lock", e) }
        if audit::count_since(t, m.dev(), "lock", m.now.saturating_sub(5 * MINUTE))? >= 1 { return self.say_no(t, fx, m, "lock", denied("once in five minutes")) }
        self.log_use(t, fx, m.from, m.conn.as_ref(), "lock", "lock", json!({}))?;
        let message: String = l.message.chars().take(200).collect();
        let n = self.about(t, m, NoticeKind::Locked, Level::Urgent, "lock".into())?;
        fx.event(Event::Lock { message: message.clone(), by: n.who.clone() });
        fx.notify(Notice { text: message, ..n });
        Ok(())
    }
    /// The signature proves a finger or face at the other phone, not only that the app there was open.
    pub(crate) fn on_wipe(&self, t: &Db, fx: &mut Fx, m: &Msg, w: &pb::VaultWipe) -> Res<()> {
        if let Err(e) = self.permit(t, m, "vault.wipe") { return self.say_no(t, fx, m, "vault.wipe", e) }
        let me = self.me()?;
        let fresh = w.at_ms <= m.now + 2 * MINUTE && w.at_ms + 8 * DAY > m.now;
        if !fresh || !sign::verify_hw(&m.from.hw_pk, &wipe_text(&me.device, w.at_ms), &w.hw_sig) { return self.say_no(t, fx, m, "vault.wipe", denied("signature")) }
        self.log_use(t, fx, m.from, m.conn.as_ref(), "vault.wipe", "wipe", json!({}))?;
        fx.notify(self.about(t, m, NoticeKind::WipeAsked, Level::Critical, "wipe".into())?);
        // The circles hear that this phone is gone, which is also the confirmation. Then the key goes, and with it everything else.
        for k in circle::circles(t)? {
            let others = circle::peers_of_circle(t, &k.id)?.iter().any(|p| p.user_id == me.user);
            let op = if others { Op::DeviceRevoke(me.device.to_vec()) } else { Op::MemberRemove(me.user.to_vec()) };
            if let Err(e) = part(t, || self.enact(t, fx, &me, &k.id, op)) { log::warn!("leaving before the wipe: {e}"); }
        }
        fx.then(|n| { let n = n.arc(); let k = n.clone(); k.go(async move {
            for _ in 0..80 { sleep(Duration::from_millis(100)).await; if n.store.read(circle_store::queue::waiting).unwrap_or(0) == 0 { break } }
            n.host.event(Event::Wipe);
        }); });
        Ok(())
    }
    pub(crate) fn on_setting(&self, t: &Db, fx: &mut Fx, m: &Msg, s: &pb::SettingRequest) -> Res<()> {
        if let Err(e) = self.permit(t, m, "settings.assist") { return self.say_no(t, fx, m, "settings.assist", e) }
        let (setting, name) = *SETTINGS.get(s.what as usize).ok_or(input("setting"))?;
        self.log_use(t, fx, m.from, m.conn.as_ref(), "settings.assist", "setting", json!({ "what": name, "value": s.value }))?;
        let (b, value, note) = (m.back(), s.value, Notice { what: name.into(), number: s.value as i64, ..self.about(t, m, NoticeKind::SettingChanged, Level::Normal, format!("setting:{name}"))? });
        self.later(fx, move |n| {
            let o = n.host.change_setting(setting, value);
            if matches!(o, Outcome::Done | Outcome::PanelShown) { n.host.event(Event::Notify { notice: note }); }
            Ok(Body::SettingResult(pb::SettingResult { outcome: OUTCOMES.iter().position(|x| *x == o).unwrap_or(2) as i32 }))
        }, b);
        Ok(())
    }
    pub(crate) fn on_diag(&self, t: &Db, fx: &mut Fx, m: &Msg) -> Res<()> {
        if let Err(e) = self.permit(t, m, "diag.read") { return self.say_no(t, fx, m, "diag.read", e) }
        self.used(t, fx, m, "diag.read", "diag", json!({}))?;
        let health = safety::health(t, &self.me()?.device)?.map(|h| h.0);
        let (b, apple) = (m.back(), self.cfg.platform == "ios");
        self.later(fx, move |n| {
            let d = n.host.diagnose();
            // Apple allows neither free storage nor uptime to leave an iPhone.
            let not_apple = |v: i64| if apple { 0 } else { v.max(0) as u64 };
            Ok(Body::Diag(pb::DiagReport { disk_free: not_apple(d.disk_free), disk_total: not_apple(d.disk_total), ram_free: d.ram_free.max(0) as u64, ram_total: d.ram_total.max(0) as u64, os: d.os, model: d.model, rtt_ms: 0, net: d.net, uptime_h: not_apple(d.uptime_h as i64) as u32, health }))
        }, b);
        Ok(())
    }
    pub(crate) fn on_app_list(&self, t: &Db, fx: &mut Fx, m: &Msg) -> Res<()> {
        if let Err(e) = self.permit(t, m, "app.list") { return self.say_no(t, fx, m, "app.list", e) }
        self.used(t, fx, m, "app.list", "app_list", json!({}))?;
        let b = m.back();
        self.later(fx, |n| { let mut size = 0; Ok(Body::AppList(pb::AppList { apps: n.host.apps().into_iter().map(|a| pb::app_list::App { package: a.package, label: a.label, version: a.version, bytes: a.bytes.max(0) as u64 }).take_while(|a| { size += a.package.len() + a.label.len() + a.version.len() + 16; size < 200_000 }).collect() })) }, b);
        Ok(())
    }
}

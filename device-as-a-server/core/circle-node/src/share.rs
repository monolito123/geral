//! Small things sent on: clipboard, links, mirrored notifications and text messages.
use crate::{api::*, node::*, recv::Msg, send::Post};
use circle_engine::redact;
use circle_proto::{frame, ids, pb, Body, Id, Message};
use circle_store::{audit, circle, grants, misc, Db};
use serde_json::json;

#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq)]
pub enum ClipKind { Text, Link, /** lives for a minute and never shows in a notification */ Secret }
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct ClipInfo { pub id: String, pub device: String, pub who: String, pub kind: ClipKind, pub text: String, pub at_ms: i64, pub until_ms: i64 }
#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq)]
pub enum MirrorRule { Off, TitleOnly, Full }
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct AppRule { pub package: String, pub rule: MirrorRule, /** bank, password or authenticator app: never mirrored */ pub locked: bool }
/// A notification on this phone.
#[derive(uniffi::Record, Clone, Debug, Default)]
pub struct PhoneNote { pub key: String, pub package: String, pub app: String, pub title: String, pub text: String, pub at_ms: i64, pub actions: Vec<String>, pub can_reply: bool, /** small PNG or empty */ pub icon: Vec<u8>, pub ongoing: bool, pub summary: bool, pub secret: bool }

const CLIP_BYTES: usize = 64 << 10;
const HIDDEN: &str = "••••••";
fn cut(s: &str, n: usize) -> String { s.chars().take(n).collect() }

#[uniffi::export]
impl Node {
    pub fn clips(&self) -> Res<Vec<ClipInfo>> { let now = self.now(); Ok(self.store.read(|c| Ok(misc::clips(c, now)?.into_iter().map(|x| clip_info(c, x)).collect()))?) }
    pub fn forget_clip(&self, clip: String) -> Res<()> { let k = id(&clip)?; self.write(|t, fx| { t.execute("DELETE FROM clip_item WHERE clip_id = ?", [k]).map_err(circle_store::StoreError::from)?; fx.changed(What::Clips); Ok(()) }) }
    /// The clipboard changed while the app is on the screen. Goes to the owner's other phones that sync with this one.
    pub fn clipboard(&self, text: String, secret: bool) -> Res<()> {
        if text.is_empty() || text.len() > 4_000 { return Ok(()) }
        let (me, now) = (self.me()?, self.now());
        if !self.new_clip(&text) { return Ok(()) }
        self.write(|t, fx| {
            for p in circle::peers_of_user(t, &me.user)? {
                if !self.holds(t, &p.device_id, "clip.sync", now) { continue }
                let c = pb::ClipPush { kind: if secret { pb::clip_push::Kind::Secret } else { pb::clip_push::Kind::Text } as i32, text: text.clone(), expires_s: if secret { 60 } else { 600 } };
                self.post(t, fx, &p.device_id, self.shared(t, &p.device_id)?, Body::Clip(c), Post::normal().merge("clip-sync").ttl(60))?;
            }
            Ok(())
        })
    }
    /// Opens in the browser over there after a tap. Only `https`.
    pub fn send_link(&self, device: String, url: String, note: String) -> Res<()> {
        let d = id(&device)?;
        redact::link_domain(&url).ok_or(input("web address"))?;
        self.write(|t, fx| { self.need(t, &d, "url.push")?; self.post(t, fx, &d, self.shared(t, &d)?, Body::Url(pb::UrlPush { url: url.trim().into(), note: cut(note.trim(), 200) }), Post::alert().ttl(86_400)).map(|_| ()) })
    }

    // -------------------------------------------------------------- notifications of this phone
    /// Apps the owner has decided about. All others are never mirrored.
    pub fn mirror_rules(&self) -> Res<Vec<AppRule>> { Ok(self.store.read(misc::notif_rules)?.into_iter().map(|(package, m, locked)| AppRule { package, rule: match m.as_str() { "mirror" => MirrorRule::Full, "title_only" => MirrorRule::TitleOnly, _ => MirrorRule::Off }, locked }).collect()) }
    /// False for apps that hold money, passwords or codes.
    pub fn may_mirror(&self, package: String) -> bool { !redact::is_protected(&package) }
    pub fn set_mirror_rule(&self, package: String, rule: MirrorRule) -> Res<()> {
        if rule != MirrorRule::Off && redact::is_protected(&package) { return Err(denied("protected app")) }
        let now = self.now();
        self.write(|t, fx| {
            misc::set_notif_rule(t, &package, match rule { MirrorRule::Off => None, MirrorRule::TitleOnly => Some("title_only"), MirrorRule::Full => Some("mirror") }, now)?;
            audit::append(t, now, None, None, "mirror_rule", json!({ "app": package, "rule": format!("{rule:?}") }))?;
            fx.changed(What::Settings);
            Ok(())
        })
    }
    /// A notification appeared. Decides whether and to whom it is shown; it is never stored.
    pub fn phone_notification(&self, note: PhoneNote) -> Res<()> {
        let now = self.now();
        self.write(|t, fx| {
            let to = grants::holders(t, "notif.read", now)?;
            if to.is_empty() { return Ok(()) }
            let rule = misc::notif_rule(t, &note.package)?;
            let n = redact::Notice { package: &note.package, title: &note.title, text: &note.text, ongoing: note.ongoing, summary: note.summary, secret: note.secret };
            let redact::Mirror::Yes { title, text } = redact::mirror(&n, rule.as_deref(), HIDDEN) else { return Ok(()) };
            let key = {
                let mut m = self.mem.lock();
                m.notes_at.retain(|at| *at + MINUTE > now);
                if m.notes_at.len() >= 60 { return Ok(()) }
                m.notes_at.push(now);
                let known = m.notes.iter().find(|x| x.1.0 == note.key).map(|x| *x.0);
                let k: Id = known.unwrap_or_else(ids::random);
                if m.notes.len() > 300 { let old = m.notes.iter().min_by_key(|x| x.1.1).map(|x| *x.0); if let Some(o) = old { m.notes.remove(&o); } }
                m.notes.insert(k, (note.key.clone(), now));
                k
            };
            let b = pb::NotifMirror { key: key.to_vec(), app: cut(&note.app, 60), title: cut(&title, 200), text: cut(&text, 1_000), at_ms: note.at_ms.max(0) as u64, actions: note.actions.iter().take(4).map(|a| cut(a, 40)).collect(), can_reply: note.can_reply, removed: false, icon: if note.icon.len() <= 2_000 { note.icon.clone() } else { vec![] } };
            for d in to { self.show_note(t, fx, d, &b, now)?; }
            Ok(())
        })
    }
    /// It was read or dismissed here, so it disappears over there.
    pub fn phone_notification_gone(&self, key: String) -> Res<()> {
        let now = self.now();
        let Some(k) = ({ let mut m = self.mem.lock(); let k = m.notes.iter().find(|x| x.1.0 == key).map(|x| *x.0); if let Some(k) = k { m.notes.remove(&k); } k }) else { return Ok(()) };
        self.write(|t, fx| { for d in grants::holders(t, "notif.read", now)? { self.show_note(t, fx, d, &pb::NotifMirror { key: k.to_vec(), removed: true, ..Default::default() }, now)?; } Ok(()) })
    }
    /// Answers or dismisses a mirrored notification on the phone it came from.
    pub fn act_on_notification(&self, device: String, key: String, action: i32, reply: String, dismiss: bool) -> Res<()> {
        let (d, k, now) = (id(&device)?, id(&key)?, self.now());
        let circle = self.store.read(|c| Ok(if self.holds(c, &d, "notif.reply", now) { Some(circle::shared_circles(c, &d)?.first().copied()) } else { None }))?.ok_or(denied("notif.reply"))?;
        self.live_soon(d, circle, Body::NotifAction(pb::NotifAction { key: k.to_vec(), action: action.max(0) as u32, reply: cut(&reply, 2_000), dismiss }), None);
        Ok(())
    }
}

#[uniffi::export(async_runtime = "tokio")]
impl Node {
    /// Up to 64 KB of text. Longer ones travel as a file.
    pub async fn send_clip(&self, device: String, kind: ClipKind, text: String) -> Res<()> {
        let (d, now) = (id(&device)?, self.now());
        if text.is_empty() || text.len() > CLIP_BYTES { return Err(input("text")) }
        let k = match kind { ClipKind::Text => pb::clip_push::Kind::Text, ClipKind::Link => pb::clip_push::Kind::Url, ClipKind::Secret => pb::clip_push::Kind::Secret };
        let ttl = if kind == ClipKind::Secret { 60 } else { 86_400 };
        let body = Body::Clip(pb::ClipPush { kind: k as i32, text, expires_s: ttl });
        self.store.read(|c| Ok(if self.holds(c, &d, "clip.sync", now) { Ok(()) } else { self.need(c, &d, "clip.push") }))??;
        if pb::Envelope::new(None, now, ttl, body.clone()).encoded_len() > frame::MAX_RELAY_BODY - 100 { return self.question(&device, body, 20).await.map(|_| ()) }
        self.write(|t, fx| self.post(t, fx, &d, self.shared(t, &d)?, body, Post::alert().ttl(ttl)).map(|_| ()))
    }
    /// Fifty text messages of another Android phone, newest first. `before_ms` 0: from now on back.
    pub async fn read_sms(&self, device: String, before_ms: i64) -> Res<Vec<Sms>> {
        self.need_now(&device, "sms.read")?;
        let q = pb::SmsPage { items: vec![], next_page: before_ms.max(0).to_be_bytes().to_vec() };
        match self.question(&device, Body::SmsPage(q), 20).await? { Body::SmsPage(p) => Ok(p.items.into_iter().map(|s| Sms { id: s.id as i64, address: s.address, body: s.body, at_ms: s.at_ms as i64, sent: s.sent }).collect()), _ => Err(Fail::Refused { why: "answer".into() }) }
    }
    pub async fn send_sms(&self, device: String, address: String, text: String, sim_slot: i32) -> Res<()> {
        self.need_now(&device, "sms.send")?;
        if !redact::sms_allowed(&address) || text.is_empty() || text.chars().count() > 1_000 { return Err(input("number or text")) }
        self.command(&device, Body::SmsSend(pb::SmsSend { address, body: text, sim_slot: sim_slot.max(0) as u32 }), 40).await.map(|_| ())
    }
}

fn clip_info(c: &Db, x: misc::Clip) -> ClipInfo {
    let who = circle::peer(c, &x.from).ok().flatten().and_then(|p| circle::name_of(c, &p.user_id).ok().flatten()).unwrap_or_default().0;
    ClipInfo { id: hex(&x.id), device: hex(&x.from), who, kind: match x.kind.as_str() { "url" => ClipKind::Link, "secret" => ClipKind::Secret, _ => ClipKind::Text }, text: x.body, at_ms: x.at as i64, until_ms: x.expires_at as i64 }
}

impl Node {
    /// Remembers the last text, so that two phones do not send it back and forth.
    fn new_clip(&self, text: &str) -> bool { let h = ids::sha256(&[text.as_bytes()]); let mut m = self.mem.lock(); let new = m.last_clip != h; m.last_clip = h; new }
    pub(crate) fn on_clip(&self, t: &Db, fx: &mut Fx, m: &Msg, c: &pb::ClipPush) -> Res<()> {
        let sync = self.permit(t, m, "clip.sync").is_ok();
        if !sync && let Err(e) = self.permit(t, m, "clip.push") { return self.say_no(t, fx, m, "clip.push", e) }
        if c.text.is_empty() || c.text.len() > CLIP_BYTES { return Err(input("text")) }
        let kind = [ClipKind::Text, ClipKind::Link, ClipKind::Secret][c.kind.clamp(0, 2) as usize];
        if kind == ClipKind::Link && redact::link_domain(&c.text).is_none() { return Err(input("web address")) }
        let lives = if kind == ClipKind::Secret { 60_000 } else { (c.expires_s as u64 * 1000).clamp(60_000, DAY) };
        self.new_clip(&c.text);
        let x = misc::Clip { id: m.id(), from: *m.dev(), kind: match kind { ClipKind::Text => "text", ClipKind::Link => "url", ClipKind::Secret => "secret" }.into(), body: c.text.clone(), at: m.now, expires_at: m.now + lives };
        misc::add_clip(t, &x)?;
        self.used(t, fx, m, if sync { "clip.sync" } else { "clip.push" }, "clip", json!({ "kind": x.kind, "bytes": c.text.len() }))?;
        fx.changed(What::Clips);
        let key = format!("clip:{}", hex(m.dev()));
        if sync && *m.user() == self.me()?.user && self.mem.lock().mode == Mode::Open { fx.event(Event::Paste { clip: clip_info(t, x) }); }
        else {
            let text = match kind { ClipKind::Secret => String::new(), ClipKind::Text if redact::has_code(&c.text) => String::new(), _ => cut(&c.text, 120) };
            fx.notify(Notice { text, what: match kind { ClipKind::Secret => "secret", ClipKind::Link => "url", ClipKind::Text => "text" }.into(), reference: hex(&m.id()), number: c.text.len() as i64, ..self.about(t, m, NoticeKind::ClipArrived, Level::Normal, key)? });
        }
        if m.env.encoded_len() > frame::MAX_RELAY_BODY - 200 { let b = m.back(); fx.then(move |n| n.reply(&b, Body::FileOpResult(pb::FileOpResult { ok: true, ..Default::default() }))); }
        Ok(())
    }
    pub(crate) fn on_url(&self, t: &Db, fx: &mut Fx, m: &Msg, u: &pb::UrlPush) -> Res<()> {
        if let Err(e) = self.permit(t, m, "url.push") { return self.say_no(t, fx, m, "url.push", e) }
        let what = redact::link_domain(&u.url).ok_or(input("web address"))?;
        self.used(t, fx, m, "url.push", "link", json!({ "domain": what }))?;
        fx.notify(Notice { what, text: cut(&u.note, 200), reference: u.url.clone(), ..self.about(t, m, NoticeKind::LinkArrived, Level::Normal, format!("link:{}", hex(&m.id())))? });
        Ok(())
    }

    fn show_note(&self, t: &Db, fx: &mut Fx, to: Id, n: &pb::NotifMirror, now: u64) -> Res<()> {
        let circle = self.shared(t, &to)?;
        if circle.is_none() { return Ok(()) }
        if self.mem.lock().once(&to, "notif", 6 * HOUR, now) { audit::append(t, now, Some(&to), None, "notif_read", json!({}))?; }
        let n = n.clone();
        fx.then(move |k| k.live_soon(to, circle, Body::Notif(n), None));
        Ok(())
    }
    /// Shown only if that phone has allowed this one to see its notifications.
    pub(crate) fn on_notif(&self, t: &Db, fx: &mut Fx, m: &Msg, n: &pb::NotifMirror) -> Res<()> {
        if !self.holds(t, m.dev(), "notif.read", m.now) { return Err(denied("notif.read")) }
        let key = ids::id(&n.key).ok_or(input("key"))?;
        fx.event(Event::Mirror { notif: Mirrored { key: hex(&key), device: hex(m.dev()), phone: m.from.label.clone(), app: cut(&n.app, 60), title: cut(&n.title, 200), text: cut(&n.text, 1_000), at_ms: n.at_ms as i64, actions: n.actions.iter().take(4).map(|a| cut(a, 40)).collect(), can_reply: n.can_reply, removed: n.removed, icon: if n.icon.len() <= 4_000 { n.icon.clone() } else { vec![] } } });
        Ok(())
    }
    pub(crate) fn on_notif_action(&self, t: &Db, fx: &mut Fx, m: &Msg, a: &pb::NotifAction) -> Res<()> {
        if let Err(e) = self.permit(t, m, "notif.reply") { return self.say_no(t, fx, m, "notif.reply", e) }
        let key = ids::id(&a.key).and_then(|k| self.mem.lock().notes.get(&k).map(|x| x.0.clone())).ok_or(missing("notification"))?;
        self.log_use(t, fx, m.from, m.conn.as_ref(), "notif.reply", "notif_reply", json!({ "bytes": a.reply.len(), "dismiss": a.dismiss }))?;
        let (action, reply, dismiss) = (a.action as i32, cut(&a.reply, 2_000), a.dismiss);
        fx.then(move |n| n.host.notif_action(key, action, reply, dismiss));
        Ok(())
    }

    pub(crate) fn on_sms_page(&self, t: &Db, fx: &mut Fx, m: &Msg, q: &pb::SmsPage) -> Res<()> {
        if let Err(e) = self.permit(t, m, "sms.read") { return self.say_no(t, fx, m, "sms.read", e) }
        self.used(t, fx, m, "sms.read", "sms_read", json!({}))?;
        let before = q.next_page.as_slice().try_into().map_or(0, i64::from_be_bytes);
        let (b, before) = (m.back(), if before > 0 { before } else { i64::MAX });
        self.later(fx, move |n| {
            let mut size = 0;
            let items = n.host.sms_page(before, 50)?.into_iter().map(|s| pb::sms_page::Sms { id: s.id as u64, address: s.address, body: redact::hide_code(&s.body, HIDDEN), at_ms: s.at_ms.max(0) as u64, sent: s.sent }).take_while(|s| { size += s.body.len() + 60; size < 200_000 }).collect();
            Ok(Body::SmsPage(pb::SmsPage { items, next_page: vec![] }))
        }, b);
        Ok(())
    }
    pub(crate) fn on_sms_send(&self, t: &Db, fx: &mut Fx, m: &Msg, s: &pb::SmsSend) -> Res<()> {
        if let Err(e) = self.permit(t, m, "sms.send") { return self.say_no(t, fx, m, "sms.send", e) }
        if !redact::sms_allowed(&s.address) || s.body.is_empty() || s.body.chars().count() > 1_000 { return self.say_no(t, fx, m, "sms.send", input("number or text")) }
        if audit::count_since(t, m.dev(), "sms_send", m.now.saturating_sub(HOUR))? >= 20 { return self.say_no(t, fx, m, "sms.send", denied("20 an hour")) }
        self.log_use(t, fx, m.from, m.conn.as_ref(), "sms.send", "sms_send", json!({ "to": s.address, "chars": s.body.chars().count() }))?;
        let (b, s) = (m.back(), s.clone());
        self.later(fx, move |n| { n.host.sms_send(s.address, s.body, s.sim_slot as i32)?; Ok(Body::FileOpResult(pb::FileOpResult { ok: true, ..Default::default() })) }, b);
        Ok(())
    }
}

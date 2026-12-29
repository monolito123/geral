//! Places, who hears of arrivals there, and the routers that prove "at home" without satellites.
use crate::{api::*, node::*, position::coord, position::Coord, recv::Msg, send::Post};
use circle_crypto::derive;
use circle_engine::{engine::By, geo, wifi::Verdict};
use circle_proto::{ids, pb, Body, Id};
use circle_store::{circle, misc, track, Db};

/// A place of a circle. For a new one leave `id` empty.
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct PlaceInfo { pub id: String, pub circle: String, pub name: String, pub icon: String, pub at: Coord, pub radius_m: i32, /** How far outside someone must be, and for how long either side must hold, before it counts. 0: the usual values. */ pub exit_pad_m: i32, pub enter_dwell_s: i32, pub exit_dwell_s: i32, pub routers: i32 }
/// Who is told when someone arrives or leaves. Both people see the rule.
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct WatchRule { pub place: String, pub place_name: String, pub subject: String, pub subject_name: String, pub watcher: String, pub watcher_name: String, pub on_arrive: bool, pub on_leave: bool, pub muted: bool }
#[derive(uniffi::Record, Clone, Debug)]
pub struct PlaceNews { pub place: String, pub user: String, pub who: String, pub arrived: bool, pub at_ms: i64 }

#[uniffi::export]
impl Node {
    pub fn places(&self) -> Res<Vec<PlaceInfo>> {
        Ok(self.store.read(|c| track::places(c)?.into_iter().map(|p| Ok(PlaceInfo { id: hex(&p.id), circle: hex(&p.circle), routers: track::routers(c, &p.id)?.len() as i32, name: p.name, icon: p.icon, at: coord(p.lat_e7, p.lon_e7, 0), radius_m: p.radius_m as i32, exit_pad_m: p.exit_pad_m as i32, enter_dwell_s: p.enter_dwell_s as i32, exit_dwell_s: p.exit_dwell_s as i32 })).collect())?)
    }
    /// Adds or changes a place for the whole circle.
    pub fn save_place(&self, place: PlaceInfo) -> Res<String> {
        let (me, k, now) = (self.me()?, id(&place.circle)?, self.now());
        let name: String = place.name.trim().chars().take(40).collect();
        if name.is_empty() || !(place.at.lat.abs() <= 90.0 && place.at.lon.abs() <= 180.0) { return Err(input("name or position")) }
        let usual = |v: i32, d: u32| if v > 0 { v as u32 } else { d };
        let key = self.write(|t, fx| {
            circle::circle(t, &k)?;
            let old = if place.id.is_empty() { None } else { Some(track::place(t, &id(&place.id)?)?.filter(|p| p.circle == k).ok_or(missing("place"))?) };
            let def = pb::PlaceDef {
                place_id: old.as_ref().map_or(ids::uuid7(now), |p| p.id).to_vec(), name, icon: place.icon.chars().take(20).collect(), lat_e7: geo::e7(place.at.lat), lon_e7: geo::e7(place.at.lon), radius_m: place.radius_m.clamp(100, 5000) as u32,
                exit_pad_m: usual(place.exit_pad_m, 50), enter_dwell_s: usual(place.enter_dwell_s, 60), exit_dwell_s: usual(place.exit_dwell_s, 120),
                wifi_salt: old.as_ref().map_or_else(|| ids::random::<16>().to_vec(), |p| p.wifi_salt.clone()), bssid_hashes: match &old { Some(p) => track::routers(t, &p.id)?.iter().map(|h| h.to_vec()).collect(), None => vec![] },
                version: old.as_ref().map_or(0, |p| p.version) + 1, deleted: false };
            self.put_place(t, fx, &me, &k, def)
        })?;
        Ok(hex(&key))
    }
    pub fn delete_place(&self, place: String) -> Res<()> {
        let (me, p) = (self.me()?, id(&place)?);
        self.write(|t, fx| {
            let old = track::place(t, &p)?.ok_or(missing("place"))?;
            self.put_place(t, fx, &me, &old.circle, pb::PlaceDef { version: old.version + 1, deleted: true, bssid_hashes: vec![], ..track::def_of(t, &old)? })?;
            Ok(())
        })
    }

    pub fn watch_rules(&self) -> Res<Vec<WatchRule>> {
        Ok(self.store.read(|c| {
            let name = |u: &Id| circle::name_of(c, u).ok().flatten().unwrap_or_default().0;
            Ok(track::watches(c)?.into_iter().filter_map(|w| { let p = track::place(c, &w.place).ok()??; Some(WatchRule { place: hex(&w.place), place_name: p.name, subject: hex(&w.subject), subject_name: name(&w.subject), watcher: hex(&w.watcher), watcher_name: name(&w.watcher), on_arrive: w.on_arrive, on_leave: w.on_leave, muted: w.muted }) }).collect())
        })?)
    }
    /// Tell me when this person arrives at or leaves a place. They see the rule and may silence it.
    pub fn watch_place(&self, place: String, user: String, on_arrive: bool, on_leave: bool) -> Res<()> {
        let (me, p, u) = (self.me()?, id(&place)?, id(&user)?);
        self.write(|t, fx| {
            let x = track::place(t, &p)?.filter(|p| !p.deleted).ok_or(missing("place"))?;
            let w = pb::PlaceWatch { place_id: p.to_vec(), subject: u.to_vec(), watcher: me.user.to_vec(), on_arrive, on_leave, off: !(on_arrive || on_leave) };
            track::save_watch(t, &w)?;
            fx.changed(What::Places);
            self.post_circle(t, fx, &x.circle, Body::PlaceWatch(w), Post::control())
        })
    }
    /// The person a rule is about decides whether it still sends anything.
    pub fn mute_rule(&self, place: String, watcher: String, on: bool) -> Res<()> { let (me, p, w) = (self.me()?, id(&place)?, id(&watcher)?); self.write(|t, fx| { fx.changed(What::Places); Ok(track::mute_watch(t, &p, &me.user, &w, on)?) }) }
    /// Arrivals and departures, newest first.
    pub fn place_news(&self, since_ms: i64) -> Res<Vec<PlaceNews>> {
        let me = self.me()?;
        Ok(self.store.read(|c| Ok(track::crossings(c, None, since_ms.max(0) as u64, 200)?.into_iter().filter_map(|x| {
            let u = if x.device == me.device { me.user } else { circle::peer(c, &x.device).ok()??.user_id };
            Some(PlaceNews { place: track::place(c, &x.place).ok()??.name, user: hex(&u), who: circle::name_of(c, &u).ok()??.0, arrived: x.arrived, at_ms: x.at as i64 })
        }).collect()))?)
    }

    /// The router this phone is connected to, or None. Only a salted fingerprint of it is ever stored.
    pub fn router(&self, bssid: Option<String>) -> Res<()> {
        let now = self.now();
        let bssid = bssid.map(|b| b.to_lowercase()).filter(|b| b.len() == 17 && b != "02:00:00:00:00:00");
        let known: Vec<Id> = match &bssid {
            Some(b) => self.store.read(|c| { let mut v = vec![]; for p in track::places(c)? { if track::routers(c, &p.id)?.contains(&derive::router_hash(&p.wifi_salt, b)) { v.push(p.id); } } Ok(v) })?,
            None => vec![],
        };
        { let mut g = self.follow.lock(); (g.router, g.wifi) = (bssid, known.clone()); }
        if !known.is_empty() { let ev = self.step(|e, _, _| e.joined(now, &known, By::Wifi)); self.record(ev)?; }
        Ok(())
    }
}

impl Node {
    fn put_place(&self, t: &Db, fx: &mut Fx, me: &Me, circle: &Id, def: pb::PlaceDef) -> Res<Id> {
        track::save_place(t, circle, &def, &me.device, self.now())?;
        let key = ids::id(&def.place_id).ok_or(input("place"))?;
        self.post_circle(t, fx, circle, Body::Place(def), Post::control().merge(format!("place:{}", hex(&key))))?;
        self.places_changed(fx);
        Ok(key)
    }
    fn places_changed(&self, fx: &mut Fx) { fx.changed(What::Places); fx.then(|n| { let _ = n.load_places(); n.replan(); }); }
    pub(crate) fn on_place(&self, t: &Db, fx: &mut Fx, m: &Msg, d: &pb::PlaceDef) -> Res<()> {
        if d.place_id.len() != 16 || d.name.chars().count() > 60 || d.lat_e7.unsigned_abs() > 900_000_000 || d.lon_e7.unsigned_abs() > 1_800_000_000 { return Err(input("place")) }
        if track::save_place(t, &m.circle()?, d, m.dev(), m.now)? { self.places_changed(fx); }
        Ok(())
    }
    pub(crate) fn on_place_watch(&self, t: &Db, fx: &mut Fx, m: &Msg, w: &pb::PlaceWatch) -> Res<()> {
        let me = self.me()?;
        if w.watcher != m.user() { return Err(denied("a rule for someone else")) }
        track::save_watch(t, w)?;
        fx.changed(What::Places);
        if w.subject == me.user && let Some(p) = track::place(t, &w.place_id)? { fx.notify(Notice { what: p.name, gone: w.off, ..self.about(t, m, NoticeKind::WatchedByRule, Level::Normal, format!("rule:{}:{}", hex(&w.place_id), hex(m.user())))? }); }
        Ok(())
    }

    /// This phone arrived at or left a place.
    pub(crate) fn crossed(&self, t: &Db, fx: &mut Fx, me: &Me, place: &Id, arrived: bool, by: By, at: u64) -> Res<()> {
        let now = self.now();
        let source = match by { By::Gps => "gps", By::Wifi => "wifi", By::Lan => "lan" };
        if !track::add_crossing(t, &track::Crossing { id: ids::uuid7(now), place: *place, device: me.device, arrived, at, source: source.into() })? { return Ok(()) }
        fx.changed(What::Places);
        let b = pb::PlaceEvent { place_id: place.to_vec(), arrived, at_ms: at, source: match by { By::Gps => 0, By::Wifi => 1, By::Lan => 2 } };
        for u in track::watchers(t, place, &me.user, arrived)? {
            if circle::mode_towards(t, &me.user, &u, now)? != "precise" { continue }
            for p in circle::peers_of_user(t, &u)? { self.post(t, fx, &p.device_id, self.shared(t, &p.device_id)?, Body::PlaceEvent(b.clone()), Post::alert().ttl(86_400))?; }
        }
        if arrived { self.arrived_somewhere(t, fx, place)?; }
        Ok(())
    }
    pub(crate) fn on_place_event(&self, t: &Db, fx: &mut Fx, m: &Msg, e: &pb::PlaceEvent) -> Res<()> {
        let me = self.me()?;
        let p = track::place(t, &e.place_id)?.filter(|p| !p.deleted).ok_or(missing("place"))?;
        let source = match e.source { 1 => "wifi", 2 => "lan", _ => "gps" };
        if !track::add_crossing(t, &track::Crossing { id: m.id(), place: p.id, device: *m.dev(), arrived: e.arrived, at: e.at_ms.min(m.now), source: source.into() })? { return Ok(()) }
        fx.changed(What::Places);
        fx.changed(What::Positions);
        let mine = track::watches(t)?.into_iter().any(|w| w.place == p.id && w.subject == *m.user() && w.watcher == me.user && if e.arrived { w.on_arrive } else { w.on_leave });
        if mine { fx.notify(Notice { what: p.name, at_ms: e.at_ms as i64, ..self.about(t, m, if e.arrived { NoticeKind::Arrived } else { NoticeKind::Departed }, Level::Normal, format!("place:{}:{}", hex(m.user()), hex(&e.place_id)))? }); }
        Ok(())
    }

    /// After ten minutes inside on two different days, a router belongs to a place; seen far away, it no longer does.
    pub(crate) fn learn_router(&self) -> Res<()> {
        let (me, now) = (self.me()?, self.now());
        let found = {
            let g = &mut *self.follow.lock();
            let (Some(b), Some(l)) = (g.router.clone(), g.last) else { return Ok(()) };
            if now.saturating_sub(l.t) > 2 * MINUTE || g.places.is_empty() { return Ok(()) }
            (b, g.places.iter().map(|p| (p.id, geo::dist(p.at, l.at), g.engine.is_inside(&p.id))).collect::<Vec<_>>())
        };
        let mut verdicts = vec![];
        for (p, d, inside) in found.1 {
            let Some((salt, known)) = self.store.read(|c| Ok(match track::place(c, &p)? { Some(x) => { let h = derive::router_hash(&x.wifi_salt, &found.0); let k = track::routers(c, &p)?.contains(&h); Some((h, k)) } None => None }))? else { continue };
            let v = self.follow.lock().learner.look(now, p, &salt, d, inside, known);
            if v != Verdict::Nothing { verdicts.push((p, salt, v)); }
        }
        if verdicts.is_empty() && !self.mem.lock().once(&me.device, "learner", 10 * MINUTE, now) { return Ok(()) }
        let learner = serde_json::to_value(&self.follow.lock().learner).unwrap_or_default();
        self.write(|t, fx| {
            misc::set(t, "learner", &learner)?;
            for (p, h, v) in verdicts {
                if v == Verdict::Learned { track::add_router(t, &p, &h, now)?; } else { track::drop_router(t, &p, &h)?; }
                let x = track::place(t, &p)?.ok_or(missing("place"))?;
                self.put_place(t, fx, &me, &x.circle, pb::PlaceDef { version: x.version + 1, ..track::def_of(t, &x)? })?;
            }
            Ok(())
        })
    }
    /// Someone of the circle who is known to be at a place answers in the same network: so this phone is there too.
    pub(crate) fn met_at_place(&self, dev: &Id) {
        let now = self.now();
        let Ok(Some((p, since))) = self.store.read(|c| track::at_place(c, dev)) else { return };
        let fresh = self.store.read(|c| Ok(circle::peer(c, dev)?.and_then(|p| p.last_seen).unwrap_or(0) as u64)).unwrap_or(0) + 30 * MINUTE > now;
        if !fresh || since > now { return }
        let ev = self.step(|e, _, _| e.joined(now, &[p.id], By::Lan));
        let _ = self.record(ev);
    }
}

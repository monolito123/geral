//! Permissions: what each phone may ask of this one, and what this phone may ask of others.
use crate::{api::*, node::*, recv::Msg, send::Post};
use circle_proto::{ids, pb, sign, token::{self, Claims, Judge, Limits}, Body, Id, Message};
use circle_store::{circle, grants, me, safety, track, Db};
use std::collections::BTreeMap;

/// Every member gives these when joining: see me on the map, see my battery, make my phone ring.
pub(crate) const BASIC: [&str; 3] = ["loc.live", "health.read", "ring"];

impl Node {
    /// Membership includes the basic rights. Renewed a month before they end, and after STOP ALL.
    pub(crate) fn basic_grants(&self, t: &Db, fx: &mut Fx) -> Res<()> {
        let (me, now) = (self.me()?, self.now());
        let epoch = me::load(t)?.map_or(1, |m| m.revoke_epoch);
        for p in circle::peers(t)? {
            if circle::shared_circles(t, &p.device_id)?.is_empty() || circle::is_blocked(t, &p.user_id)? { continue }
            let live = grants::live(t, Some(&p.device_id), now)?;
            if live.iter().any(|g| g.trusted && g.expires_at > now + 30 * DAY && g.scopes.contains_key(BASIC[0])) { continue }
            let c = Claims { issuer: me.device, holder: p.device_id, expires_s: (now + 365 * DAY) / 1000, not_before_s: now / 1000, grant_id: ids::uuid7(now), holder_pk: p.sign_pk,
                scopes: BASIC.iter().map(|s| (s.to_string(), Limits::default())).collect::<BTreeMap<_, _>>(), epoch, trusted: true };
            let token = token::issue(&me.sign, &c, None).ok_or(input("permission"))?;
            grants::add(t, &c, &token, None, now)?;
            self.post(t, fx, &p.device_id, self.shared(t, &p.device_id)?, Body::SessionGrant(pb::SessionGrant { token, ..Default::default() }), Post::control())?;
        }
        Ok(())
    }
    /// How often something has happened lately, for limits.
    pub(crate) fn count_recent(&self, t: &Db, action: &str, within: u64) -> Res<u32> {
        Ok(t.query_row("SELECT count(*) FROM audit_log WHERE action = ? AND actor_dev IS NULL AND at > ?", (action, self.now().saturating_sub(within) as i64), |r| r.get(0)).map_err(circle_store::StoreError::from)?)
    }
    /// What a new phone of a circle must know beyond the log: places, rules, how much this person shares, the medical card.
    pub(crate) fn greet(&self, t: &Db, fx: &mut Fx, circle: &Id, dev: &Id) -> Res<()> {
        let me = self.me()?;
        for d in track::place_defs(t, circle)? { let key = format!("place:{}", hex(&d.place_id)); self.post(t, fx, dev, Some(*circle), Body::Place(d), Post::control().merge(key))?; }
        for w in track::watches(t)?.into_iter().filter(|w| w.watcher == me.user) {
            if track::place(t, &w.place)?.is_some_and(|p| p.circle == *circle) { self.post(t, fx, dev, Some(*circle), Body::PlaceWatch(pb::PlaceWatch { place_id: w.place.to_vec(), subject: w.subject.to_vec(), watcher: w.watcher.to_vec(), on_arrive: w.on_arrive, on_leave: w.on_leave, off: false }), Post::control())?; }
        }
        if let Some(c) = safety::ice(t, &me.user)?.filter(|c| c.version > 0 && sign::verify(&me.sign.verifying_key().to_bytes(), sign::ICE, &pb::IceCard { sig: vec![], ..c.clone() }.encode_to_vec(), &c.sig)) { self.post(t, fx, dev, Some(*circle), Body::IceCard(c), Post::control().merge("ice"))?; }
        let u = circle::peer(t, dev)?.map_or([0; 16], |p| p.user_id);
        self.announce_sharing(t, fx, Some(&u), false)?;
        fx.then(|n| n.publish_slots(false));
        Ok(())
    }
    /// A standing permission arrived, or was taken back.
    pub(crate) fn on_grant(&self, t: &Db, fx: &mut Fx, m: &Msg, g: &pb::SessionGrant) -> Res<()> {
        if g.token.is_empty() { if let Some(id) = ids::id(&g.session_id) { grants::drop_held(t, m.dev(), &id)?; fx.changed(What::Access); } return Ok(()) }
        let me = self.me()?;
        let c = token::peek(&g.token).map_err(denied)?;
        let wanted: Vec<String> = c.scopes.keys().cloned().collect();
        let tier = |s: &str| grants::scope(t, s).ok().flatten().map_or(3, |s| s.tier);
        let c = Judge { my_sign_pk: &m.from.sign_pk, my_hw_pk: &m.from.hw_pk, peer_pk: &me.sign.verifying_key().to_bytes(), now_s: m.now / 1000, epoch: c.epoch, wanted: &wanted, enabled: &|_| true, tier: &tier, revoked: &|_| false }.check(&g.token).map_err(denied)?;
        grants::hold(t, m.dev(), &c, &g.token)?;
        fx.changed(What::Access);
        Ok(())
    }
}

//! Permissions: what each phone may ask of this one, and what this phone may ask of others.
use crate::{api::*, node::*, recv::Msg, send::Post};
use circle_proto::{ids, pb, token::{self, Claims, Judge, Limits}, Body};
use circle_store::{circle, grants, me, Db};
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

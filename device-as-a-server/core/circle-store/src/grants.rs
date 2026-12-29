//! Permissions. A row says what the owner allowed; the signed token is what the other phone can show.
use crate::{opt, rows, Db, Result};
use circle_proto::{token::{Claims, Limits}, Id};
use rusqlite::params;
use serde_json::{json, Value};
use std::collections::BTreeMap;

#[derive(Clone, Debug)]
pub struct Scope { pub name: String, pub tier: u8, pub enabled: bool, pub max_ttl_ms: u64, pub tap: bool }

const SCOPE: &str = "SELECT scope, tier, enabled, max_ttl_ms, tap_to_start FROM scope_def";
fn scope_row(r: &rusqlite::Row) -> rusqlite::Result<Scope> { Ok(Scope { name: r.get(0)?, tier: r.get(1)?, enabled: r.get(2)?, max_ttl_ms: r.get::<_, i64>(3)? as u64, tap: r.get(4)? }) }
pub fn scopes(c: &Db) -> Result<Vec<Scope>> { rows(c, &format!("{SCOPE} ORDER BY tier, scope"), [], scope_row) }
pub fn scope(c: &Db, name: &str) -> Result<Option<Scope>> { opt(c.prepare_cached(&format!("{SCOPE} WHERE scope = ?"))?.query_row([name], scope_row)) }
/// The owner's switch for a feature. Off means: no token for it works, whatever was granted.
pub fn set_scope(c: &Db, name: &str, on: bool, now: u64) -> Result<()> {
    c.execute("UPDATE scope_def SET enabled = ?, enabled_at = coalesce(enabled_at, ?) WHERE scope = ?", params![on, now as i64, name])?;
    Ok(())
}

#[derive(Clone, Debug)]
pub struct Grant { pub id: Id, pub holder: Id, pub trusted: bool, pub scopes: BTreeMap<String, Limits>, pub token: Vec<u8>, pub not_before: u64, pub expires_at: u64, pub uses_left: Option<u32> }

fn to_json(l: &Limits) -> Option<String> {
    (*l != Limits::default()).then(|| json!({ "folders": l.folders.iter().map(hex::encode).collect::<Vec<_>>(), "lan_only": l.lan_only, "bytes_per_day": l.bytes_per_day, "minutes": l.minutes }).to_string())
}
fn from_json(s: Option<String>) -> Limits {
    let Some(v) = s.and_then(|s| serde_json::from_str::<Value>(&s).ok()) else { return Limits::default() };
    Limits { folders: v["folders"].as_array().into_iter().flatten().filter_map(|f| hex::decode(f.as_str()?).ok()).collect(), lan_only: v["lan_only"].as_bool().unwrap_or(false),
             bytes_per_day: v["bytes_per_day"].as_u64(), minutes: v["minutes"].as_u64().map(|m| m as u32) }
}

/// `uses`: Some(1) for a permission that works once.
pub fn add(c: &Db, k: &Claims, token: &[u8], uses: Option<u32>, now: u64) -> Result<()> {
    c.execute("INSERT INTO capability_grant (grant_id, issuer_dev, holder_dev, target_dev, mode, token, not_before, expires_at, epoch, uses_left, created_at) VALUES (?,?,?,?,?,?,?,?,?,?,?)",
        params![k.grant_id, k.issuer, k.holder, k.issuer, if k.trusted { "trusted" } else { "once" }, token, k.not_before_s as i64 * 1000, k.expires_s as i64 * 1000, k.epoch as i64, uses, now as i64])?;
    for (s, l) in &k.scopes { c.execute("INSERT INTO capability_scope (grant_id, scope, limits) VALUES (?,?,?)", params![k.grant_id, s, to_json(l)])?; }
    Ok(())
}

/// Every grant that works right now, of one phone or of all.
pub fn live(c: &Db, holder: Option<&Id>, now: u64) -> Result<Vec<Grant>> {
    let mut out: Vec<Grant> = vec![];
    let parts = rows(c, "SELECT v.grant_id, v.holder_dev, v.mode = 'trusted', v.scope, v.limits, g.token, v.not_before, v.expires_at, g.uses_left FROM capability_live v JOIN capability_grant g USING (grant_id)
        WHERE ?1 BETWEEN v.not_before - 120000 AND v.expires_at AND (?2 IS NULL OR v.holder_dev = ?2) ORDER BY g.created_at, v.grant_id, v.scope", params![now as i64, holder], |r| Ok((r.get::<_, Id>(0)?, r.get(1)?, r.get(2)?, r.get::<_, String>(3)?, r.get(4)?, r.get(5)?, r.get::<_, i64>(6)?, r.get::<_, i64>(7)?, r.get(8)?)))?;
    for (id, holder, trusted, scope, limits, token, nb, exp, uses_left) in parts {
        if out.last().is_none_or(|g| g.id != id) { out.push(Grant { id, holder, trusted, scopes: BTreeMap::new(), token, not_before: nb as u64, expires_at: exp as u64, uses_left }); }
        out.last_mut().unwrap().scopes.insert(scope, from_json(limits));
    }
    Ok(out)
}
/// The limits under which this phone may use a standing permission, or None.
pub fn allowed(c: &Db, holder: &Id, scope: &str, now: u64) -> Result<Option<Limits>> {
    Ok(opt(c.prepare_cached("SELECT limits FROM capability_live WHERE holder_dev = ? AND scope = ? AND mode = 'trusted' AND ? BETWEEN not_before - 120000 AND expires_at ORDER BY expires_at DESC LIMIT 1")?
        .query_row(params![holder, scope, now as i64], |r| r.get(0)))?.map(from_json))
}
/// Which phones receive something that is sent without being asked for, such as the position.
pub fn holders(c: &Db, scope: &str, now: u64) -> Result<Vec<Id>> {
    rows(c, "SELECT DISTINCT holder_dev FROM capability_live WHERE scope = ? AND mode = 'trusted' AND ? BETWEEN not_before - 120000 AND expires_at ORDER BY holder_dev", params![scope, now as i64], |r| r.get(0))
}
/// A grant this phone has no record of counts as revoked.
pub fn is_revoked(c: &Db, id: &Id) -> Result<bool> { Ok(!c.query_row("SELECT EXISTS (SELECT 1 FROM capability_grant WHERE grant_id = ? AND revoked_at IS NULL)", [id], |r| r.get::<_, bool>(0))?) }
pub fn revoke(c: &Db, id: &Id, now: u64) -> Result<bool> { Ok(c.execute("UPDATE capability_grant SET revoked_at = ? WHERE grant_id = ? AND revoked_at IS NULL", params![now as i64, id])? == 1) }
/// Ends every sensitive permission of a person, for example when their key changed. Returns what was revoked.
pub fn revoke_user(c: &Db, user: &Id, min_tier: u8, now: u64) -> Result<Vec<(Id, Id)>> {
    rows(c, "UPDATE capability_grant SET revoked_at = ?1 WHERE revoked_at IS NULL AND holder_dev IN (SELECT device_id FROM peer_device WHERE user_id = ?2)
             AND grant_id IN (SELECT grant_id FROM capability_scope JOIN scope_def USING (scope) WHERE tier >= ?3) RETURNING grant_id, holder_dev", params![now as i64, user, min_tier], |r| Ok((r.get(0)?, r.get(1)?)))
}
/// Uses a token for one session. The database refuses a repeated nonce and a used-up grant.
pub fn spend(c: &Db, nonce: &Id, grant: &Id, session: &Id, now: u64) -> Result<()> {
    c.execute("INSERT INTO capability_use (nonce, grant_id, session_id, used_at) VALUES (?,?,?,?)", params![nonce, grant, session, now as i64])?;
    Ok(())
}
pub fn tidy(c: &Db, now: u64) -> Result<()> {
    c.execute("DELETE FROM capability_grant WHERE expires_at < ?1 OR revoked_at < ?1 - 2592000000", [now as i64])?;
    c.execute("DELETE FROM held_token WHERE expires_at < ?", [now as i64])?;
    Ok(())
}

// ------------------------------------------------------------------ what others allow this phone
pub fn hold(c: &Db, issuer: &Id, k: &Claims, token: &[u8]) -> Result<()> {
    c.execute("INSERT OR REPLACE INTO held_token (grant_id, issuer_dev, token, expires_at) VALUES (?,?,?,?)", params![k.grant_id, issuer, token, k.expires_s as i64 * 1000])?;
    Ok(())
}
pub fn held(c: &Db, issuer: &Id, now: u64) -> Result<Vec<Vec<u8>>> { rows(c, "SELECT token FROM held_token WHERE issuer_dev = ? AND expires_at > ? ORDER BY expires_at DESC", params![issuer, now as i64], |r| r.get(0)) }
pub fn drop_held(c: &Db, issuer: &Id, grant: &Id) -> Result<()> { c.execute("DELETE FROM held_token WHERE grant_id = ? AND issuer_dev = ?", params![grant, issuer])?; Ok(()) }

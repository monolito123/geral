//! This phone: its identity, its ratchet account and its weekly relay keys.
use crate::{opt, rows, Db, Result, StoreError};
use circle_crypto::{nostr::prelude::{Keys, SecretKey}, ratchet::Account};
use circle_proto::Id;
use rusqlite::params;

/// Secret keys are stored wrapped; the caller asks the phone's hardware to open them.
#[derive(Clone)]
pub struct MeRow {
    pub user_id: Id, pub device_id: Id, pub user_pk: [u8; 32], pub user_sk_box: Option<Vec<u8>>, pub sign_pk: [u8; 32], pub sign_sk_box: Vec<u8>,
    pub hw_pk: Vec<u8>, pub hw_alias: String, pub hw_level: String, pub revoke_epoch: u64,
}

pub fn load(c: &Db) -> Result<Option<MeRow>> {
    opt(c.query_row("SELECT user_id, device_id, user_pk, user_sk_box, sign_pk, sign_sk_box, hw_pk, hw_alias, hw_level, revoke_epoch FROM self_device", [], |r| Ok(MeRow {
        user_id: r.get(0)?, device_id: r.get(1)?, user_pk: r.get(2)?, user_sk_box: r.get(3)?, sign_pk: r.get(4)?, sign_sk_box: r.get(5)?,
        hw_pk: r.get(6)?, hw_alias: r.get(7)?, hw_level: r.get(8)?, revoke_epoch: r.get::<_, i64>(9)? as u64 })))
}
pub fn create(c: &Db, m: &MeRow, account: &Account, now: u64) -> Result<()> {
    c.execute("INSERT INTO self_device (one, user_id, device_id, user_pk, user_sk_box, sign_pk, sign_sk_box, olm_account, hw_pk, hw_alias, hw_level, revoke_epoch, created_at)
               VALUES (1,?,?,?,?,?,?,?,?,?,?,?,?)",
        params![m.user_id, m.device_id, m.user_pk, m.user_sk_box, m.sign_pk, m.sign_sk_box, account.save(), m.hw_pk, m.hw_alias, m.hw_level, m.revoke_epoch as i64, now as i64])?;
    Ok(())
}
/// A further phone of a person learns whose it is when it joins.
pub fn set_user(c: &Db, user_id: &Id, user_pk: &[u8; 32]) -> Result<()> {
    c.execute("UPDATE self_device SET user_id = ?, user_pk = ?, user_sk_box = NULL", params![user_id, user_pk])?;
    Ok(())
}
pub fn account(c: &Db) -> Result<Account> {
    Ok(Account::load(&c.query_row("SELECT olm_account FROM self_device", [], |r| r.get::<_, Vec<u8>>(0))?)?)
}
pub fn save_account(c: &Db, a: &Account) -> Result<()> { c.execute("UPDATE self_device SET olm_account = ?", [a.save()])?; Ok(()) }

/// Voids every permission of this phone at once. Returns the new value.
pub fn raise_revoke_epoch(c: &Db) -> Result<u64> {
    c.execute("UPDATE self_device SET revoke_epoch = revoke_epoch + 1", [])?;
    Ok(c.query_row("SELECT revoke_epoch FROM self_device", [], |r| r.get::<_, i64>(0))? as u64)
}

#[derive(Clone, Copy, PartialEq)]
pub enum Use { Inbox, Seal }
impl Use { fn name(self) -> &'static str { match self { Use::Inbox => "inbox", Use::Seal => "seal" } } }
const WEEK: i64 = 7 * 86_400_000;
/// A retired inbox is read until the last mail to it must have expired.
const LINGER: i64 = 9 * 86_400_000;

fn keys(sk: [u8; 32]) -> Result<Keys> { SecretKey::from_slice(&sk).map(Keys::new).map_err(|_| StoreError::Damaged("relay key")) }
pub fn new_relay_key(c: &Db, u: Use, now: u64) -> Result<Keys> {
    let k = Keys::generate();
    c.execute("UPDATE relay_key SET retired_at = ? WHERE use = ? AND retired_at IS NULL", params![now as i64, u.name()])?;
    c.execute("INSERT INTO relay_key (pk, use, sk, created_at) VALUES (?,?,?,?)", params![k.public_key().to_bytes(), u.name(), k.secret_key().to_secret_bytes(), now as i64])?;
    Ok(k)
}
pub fn relay_key(c: &Db, u: Use, now: u64) -> Result<Keys> {
    match opt(c.query_row("SELECT sk FROM relay_key WHERE use = ? AND retired_at IS NULL", [u.name()], |r| r.get(0)))? { Some(sk) => keys(sk), None => new_relay_key(c, u, now) }
}
/// True when a new inbox key was made, so peers must be told.
pub fn rotate_relay_keys(c: &Db, now: u64) -> Result<bool> {
    let now_i = now as i64;
    c.execute("DELETE FROM relay_key WHERE retired_at < ?", [now_i - LINGER])?;
    let old: Vec<String> = rows(c, "SELECT use FROM relay_key WHERE retired_at IS NULL AND created_at < ?", [now_i - WEEK], |r| r.get(0))?;
    for u in &old { new_relay_key(c, if u == "inbox" { Use::Inbox } else { Use::Seal }, now)?; }
    Ok(old.iter().any(|u| u == "inbox"))
}
pub fn inbox_keys(c: &Db) -> Result<Vec<Keys>> {
    rows(c, "SELECT sk FROM relay_key WHERE use = 'inbox' ORDER BY created_at DESC", [], |r| r.get(0))?.into_iter().map(keys).collect()
}

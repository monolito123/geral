//! The media catalogue, previews and resumable transfers.
use crate::{misc, opt, rows, Db, Result, StoreError};
use circle_proto::{ids, pb, Id};
use rusqlite::params;

// ------------------------------------------------------------------ catalogue
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Item { pub id: i64, pub root: i64, pub os_id: String, pub name: String, pub folder: String, pub mime: String, pub bytes: u64, pub width: Option<u32>, pub height: Option<u32>, pub length_ms: Option<u32>, pub taken_at: Option<u64>, pub modified_at: u64 }
#[derive(Clone, Debug)]
pub struct Root { pub id: i64, pub kind: String, pub os_ref: String, pub label: String, pub change_token: Option<String> }

pub fn add_root(c: &Db, device: &Id, kind: &str, os_ref: &str, label: &str) -> Result<i64> {
    Ok(c.query_row("INSERT INTO media_root (device_id, kind, os_ref, label) VALUES (?,?,?,?) ON CONFLICT DO UPDATE SET label = excluded.label RETURNING root_id", params![device, kind, os_ref, label], |r| r.get(0))?)
}
fn root_row(r: &rusqlite::Row) -> rusqlite::Result<Root> { Ok(Root { id: r.get(0)?, kind: r.get(1)?, os_ref: r.get(2)?, label: r.get(3)?, change_token: r.get(4)? }) }
pub fn roots(c: &Db, device: &Id) -> Result<Vec<Root>> { rows(c, "SELECT root_id, kind, os_ref, label, change_token FROM media_root WHERE device_id = ? ORDER BY root_id", [device], root_row) }
pub fn root(c: &Db, id: i64) -> Result<Option<Root>> { opt(c.query_row("SELECT root_id, kind, os_ref, label, change_token FROM media_root WHERE root_id = ?", [id], root_row)) }
/// How many files, and how large together.
pub fn root_size(c: &Db, id: i64) -> Result<(u32, u64)> { Ok(c.query_row("SELECT count(*), coalesce(sum(bytes), 0) FROM media_item WHERE root_id = ?", [id], |r| Ok((r.get(0)?, r.get::<_, i64>(1)? as u64)))?) }
pub fn remove_root(c: &Db, root: i64) -> Result<()> { c.execute("DELETE FROM media_root WHERE root_id = ?", [root])?; Ok(()) }
pub fn set_change_token(c: &Db, root: i64, t: &str) -> Result<()> { c.execute("UPDATE media_root SET change_token = ? WHERE root_id = ?", params![t, root])?; Ok(()) }

pub fn save_items(c: &Db, root: i64, items: &[Item]) -> Result<()> {
    let mut st = c.prepare_cached("INSERT INTO media_item (root_id, os_id, name, folder, mime, bytes, width, height, length_ms, taken_at, modified_at) VALUES (?,?,?,?,?,?,?,?,?,?,?)
        ON CONFLICT DO UPDATE SET name = excluded.name, folder = excluded.folder, mime = excluded.mime, bytes = excluded.bytes, width = excluded.width, height = excluded.height, length_ms = excluded.length_ms, taken_at = excluded.taken_at, modified_at = excluded.modified_at,
        sha256 = CASE WHEN bytes = excluded.bytes AND modified_at = excluded.modified_at THEN sha256 END")?;
    for i in items { st.execute(params![root, i.os_id, i.name, i.folder, i.mime, i.bytes as i64, i.width, i.height, i.length_ms, i.taken_at.map(|t| t as i64), i.modified_at as i64])?; }
    Ok(())
}
pub fn remove_items(c: &Db, root: i64, os_ids: &[String]) -> Result<()> { for o in os_ids { c.prepare_cached("DELETE FROM media_item WHERE root_id = ? AND os_id = ?")?.execute(params![root, o])?; } Ok(()) }
/// After a full scan: what was not seen again is gone.
pub fn keep_only(c: &Db, root: i64, os_ids: &[String]) -> Result<()> { c.execute("DELETE FROM media_item WHERE root_id = ? AND os_id NOT IN (SELECT value FROM json_each(?))", params![root, serde_json::json!(os_ids).to_string()])?; Ok(()) }

fn item_row(r: &rusqlite::Row) -> rusqlite::Result<Item> {
    Ok(Item { id: r.get(0)?, root: r.get(1)?, os_id: r.get(2)?, name: r.get(3)?, folder: r.get(4)?, mime: r.get(5)?, bytes: r.get::<_, i64>(6)? as u64, width: r.get(7)?, height: r.get(8)?, length_ms: r.get(9)?, taken_at: r.get::<_, Option<i64>>(10)?.map(|t| t as u64), modified_at: r.get::<_, i64>(11)? as u64 })
}
const ITEM: &str = "SELECT i.item_id, i.root_id, i.os_id, i.name, i.folder, i.mime, i.bytes, i.width, i.height, i.length_ms, i.taken_at, i.modified_at FROM media_item i";
pub fn remove_item(c: &Db, id: i64) -> Result<()> { c.execute("DELETE FROM media_item WHERE item_id = ?", [id])?; Ok(()) }
pub fn rename_item(c: &Db, id: i64, name: &str, os_id: &str) -> Result<()> { c.execute("UPDATE OR REPLACE media_item SET name = ?, os_id = ? WHERE item_id = ?", params![name, os_id, id])?; Ok(()) }
pub fn item(c: &Db, id: i64) -> Result<Option<Item>> { opt(c.query_row(&format!("{ITEM} WHERE i.item_id = ?"), [id], item_row)) }

pub struct Query<'a> { pub roots: &'a [i64], pub text: &'a str, pub mime: &'a [String], pub from: u64, pub to: u64, pub after: Option<(i64, i64)>, pub limit: u32 }
/// Newest first. `after` is the time and id of the last item of the previous page.
pub fn query(c: &Db, q: &Query) -> Result<Vec<Item>> {
    let words: Vec<String> = q.text.split_whitespace().map(|w| format!("\"{}\"*", w.replace('"', "\"\""))).collect();
    let (at, id) = q.after.unwrap_or((i64::MAX, i64::MAX));
    let sql = format!("{ITEM} WHERE i.root_id IN (SELECT value FROM json_each(?1)) AND (?2 = '' OR i.item_id IN (SELECT rowid FROM media_fts WHERE media_fts MATCH ?2))
        AND (json_array_length(?3) = 0 OR EXISTS (SELECT 1 FROM json_each(?3) m WHERE substr(i.mime, 1, length(m.value)) = m.value))
        AND coalesce(i.taken_at, i.modified_at) BETWEEN ?4 AND ?5 AND (coalesce(i.taken_at, i.modified_at), i.item_id) < (?6, ?7) ORDER BY coalesce(i.taken_at, i.modified_at) DESC, i.item_id DESC LIMIT ?8");
    rows(c, &sql, params![serde_json::json!(q.roots).to_string(), words.join(" "), serde_json::json!(q.mime).to_string(), q.from as i64, if q.to == 0 { i64::MAX } else { q.to as i64 }, at, id, q.limit.clamp(1, 200)], item_row)
}

/// A file handle works for one phone only, so handles cannot be guessed or passed on.
fn handle_key(c: &Db) -> Result<String> {
    if let Some(k) = misc::get(c, "handle_key")? { return Ok(k) }
    let k = hex::encode(ids::random::<32>());
    misc::set(c, "handle_key", &k)?;
    Ok(k)
}
fn handle_mac(key: &str, peer: &Id, id: i64) -> [u8; 32] { ids::sha256(&[b"circle/1 file\0", key.as_bytes(), peer, &id.to_be_bytes()]) }
pub fn handle(c: &Db, peer: &Id, id: i64) -> Result<Vec<u8>> { Ok([&id.to_be_bytes()[..], &handle_mac(&handle_key(c)?, peer, id)[..16]].concat()) }
fn opened(c: &Db, peer: &Id, h: &[u8]) -> Result<Option<i64>> {
    if h.len() != 24 { return Ok(None) }
    let id = i64::from_be_bytes(h[..8].try_into().unwrap());
    Ok((handle_mac(&handle_key(c)?, peer, id)[..16] == h[8..]).then_some(id))
}
pub fn from_handle(c: &Db, peer: &Id, h: &[u8]) -> Result<Option<Item>> { match opened(c, peer, h)? { Some(i) if i > 0 => item(c, i), _ => Ok(None) } }
/// Shared folders have handles too, with the number below zero.
pub fn root_handle(c: &Db, peer: &Id, root: i64) -> Result<Vec<u8>> { handle(c, peer, -root) }
pub fn from_root_handle(c: &Db, peer: &Id, h: &[u8]) -> Result<Option<Root>> { match opened(c, peer, h)? { Some(i) if i < 0 => root(c, -i), _ => Ok(None) } }

const PREVIEW_BYTES: i64 = 200 * 1024 * 1024;
pub fn thumb(c: &Db, item: i64, edge: u32, now: u64) -> Result<Option<Vec<u8>>> { opt(c.prepare_cached("UPDATE thumb SET used_at = ? WHERE item_id = ? AND edge_px = ? RETURNING img")?.query_row(params![now as i64, item, edge], |r| r.get(0))) }
pub fn save_thumb(c: &Db, item: i64, edge: u32, img: &[u8], now: u64) -> Result<()> {
    c.execute("INSERT OR REPLACE INTO thumb (item_id, edge_px, img, used_at) VALUES (?,?,?,?)", params![item, edge, img, now as i64])?;
    let used: i64 = c.query_row("SELECT coalesce(sum(length(img)), 0) FROM thumb", [], |r| r.get(0))?;
    if used > PREVIEW_BYTES { c.execute("DELETE FROM thumb WHERE (item_id, edge_px) IN (SELECT item_id, edge_px FROM thumb ORDER BY used_at LIMIT 500)", [])?; }
    Ok(())
}

// ------------------------------------------------------------------ transfers
#[derive(Clone, Debug, PartialEq)]
pub struct Transfer { pub id: Id, pub peer: Id, pub sending: bool, pub name: String, pub mime: String, pub bytes: u64, pub block: u32, pub sha256: Option<[u8; 32]>, pub os_ref: String, pub have: Vec<u8>, pub done: u64, pub state: String, pub via: Option<String>, pub created: u64, pub error: Option<String>, pub group: Option<Id>, pub folder: String, pub group_files: u32, /** the other side made it, with a permission */ pub asked: bool }
impl Transfer {
    pub fn blocks(&self) -> u32 { self.bytes.div_ceil(self.block as u64) as u32 }
    pub fn has(&self, i: u32) -> bool { self.have.get(i as usize / 8).is_some_and(|b| b & 1 << (i % 8) != 0) }
    pub fn block_len(&self, i: u32) -> u32 { (self.bytes - i as u64 * self.block as u64).min(self.block as u64) as u32 }
    pub fn missing(&self) -> Vec<u32> { (0..self.blocks()).filter(|i| !self.has(*i)).collect() }
}
/// 1 MiB, doubled until an offer lists at most 4,096 hashes.
pub fn block_size(bytes: u64) -> u32 { let mut b = 1 << 20; while bytes.div_ceil(b) > 4096 { b *= 2 } b as u32 }
/// Rejects paths and hidden names, so a received file cannot land outside its folder.
pub fn safe_name(name: &str) -> Option<String> {
    let n = name.trim();
    let bad = n.is_empty() || n.len() > 200 || n.starts_with('.') || n.chars().any(|c| matches!(c, '/' | '\\' | ':' | '\0') || c.is_control());
    (!bad).then(|| n.to_string())
}

pub fn add_transfer(c: &Db, t: &Transfer, hashes: &[Vec<u8>]) -> Result<()> {
    c.execute("INSERT INTO transfer (transfer_id, peer_dev, dir, name, mime, bytes, block_size, sha256, os_ref, have, bytes_done, state, created_at, group_id, folder, group_files, asked) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
        params![t.id, t.peer, if t.sending { "send" } else { "recv" }, t.name, t.mime, t.bytes as i64, t.block, t.sha256, t.os_ref, t.have, t.done as i64, t.state, t.created as i64, t.group, t.folder, t.group_files, t.asked])?;
    set_blocks(c, &t.id, hashes)
}
/// The expected hash of each block.
pub fn set_blocks(c: &Db, id: &Id, hashes: &[Vec<u8>]) -> Result<()> {
    for (i, h) in hashes.iter().enumerate() { c.prepare_cached("INSERT OR REPLACE INTO transfer_block (transfer_id, idx, sha256) VALUES (?,?,?)")?.execute(params![id, i as i64, h])?; }
    Ok(())
}
pub fn set_sha256(c: &Db, id: &Id, sha256: &[u8; 32]) -> Result<()> { c.execute("UPDATE transfer SET sha256 = ? WHERE transfer_id = ?", params![sha256, id])?; Ok(()) }
/// All block hashes in order, 32 bytes each.
pub fn hash_list(c: &Db, id: &Id) -> Result<Vec<u8>> { Ok(rows(c, "SELECT sha256 FROM transfer_block WHERE transfer_id = ? ORDER BY idx", [id], |r| r.get::<_, [u8; 32]>(0))?.concat()) }
fn transfer_row(r: &rusqlite::Row) -> rusqlite::Result<Transfer> {
    Ok(Transfer { id: r.get(0)?, peer: r.get(1)?, sending: r.get::<_, String>(2)? == "send", name: r.get(3)?, mime: r.get(4)?, bytes: r.get::<_, i64>(5)? as u64, block: r.get(6)?, sha256: r.get(7)?, os_ref: r.get(8)?, have: r.get(9)?, done: r.get::<_, i64>(10)? as u64, state: r.get(11)?, via: r.get(12)?, created: r.get::<_, i64>(13)? as u64, error: r.get(15)?, group: r.get(16)?, folder: r.get(17)?, group_files: r.get(18)?, asked: r.get(19)? })
}
pub fn transfer(c: &Db, id: &Id) -> Result<Option<Transfer>> { opt(c.query_row("SELECT * FROM transfer WHERE transfer_id = ?", [id], transfer_row)) }
pub fn transfers(c: &Db, limit: u32) -> Result<Vec<Transfer>> { rows(c, "SELECT * FROM transfer ORDER BY created_at DESC LIMIT ?", [limit], transfer_row) }
/// Oldest first. Without a peer: all of them.
pub fn running(c: &Db, peer: Option<&Id>, sending: bool) -> Result<Vec<Transfer>> { rows(c, "SELECT * FROM transfer WHERE state IN ('active','verifying') AND dir = ? AND (?2 IS NULL OR peer_dev = ?2) ORDER BY created_at, transfer_id", params![if sending { "send" } else { "recv" }, peer], transfer_row) }
pub fn group(c: &Db, peer: &Id, group: &Id) -> Result<Vec<Transfer>> { rows(c, "SELECT * FROM transfer WHERE group_id = ?1 AND peer_dev = ?2 OR transfer_id = ?1 AND peer_dev = ?2 ORDER BY created_at, transfer_id", params![group, peer], transfer_row) }
pub fn block_hash(c: &Db, id: &Id, idx: u32) -> Result<Option<[u8; 32]>> { opt(c.prepare_cached("SELECT sha256 FROM transfer_block WHERE transfer_id = ? AND idx = ?")?.query_row(params![id, idx], |r| r.get(0))) }
/// Marks a verified block. The bitmap is what survives a restart.
pub fn have_block(c: &Db, id: &Id, idx: u32) -> Result<Transfer> {
    let mut t = transfer(c, id)?.ok_or(StoreError::NotFound("transfer"))?;
    if idx >= t.blocks() { return Err(StoreError::NotFound("block")) }
    if !t.has(idx) {
        t.have[idx as usize / 8] |= 1 << (idx % 8);
        t.done += t.block_len(idx) as u64;
        c.prepare_cached("UPDATE transfer SET have = ?, bytes_done = ? WHERE transfer_id = ?")?.execute(params![t.have, t.done as i64, id])?;
    }
    Ok(t)
}
pub fn transfer_state(c: &Db, id: &Id, state: &str, error: Option<&str>, now: u64) -> Result<()> {
    let end = matches!(state, "done" | "failed" | "cancelled").then_some(now as i64);
    c.execute("UPDATE transfer SET state = ?, error = ?, finished_at = coalesce(?, finished_at) WHERE transfer_id = ?", params![state, error, end, id])?;
    Ok(())
}
pub fn transfer_via(c: &Db, id: &Id, via: &str) -> Result<()> { c.execute("UPDATE transfer SET via = ? WHERE transfer_id = ?", params![via, id])?; Ok(()) }
/// After a hash mismatch of the whole file nothing of it is trusted.
pub fn reset_blocks(c: &Db, id: &Id) -> Result<()> { c.execute("UPDATE transfer SET have = zeroblob(length(have)), bytes_done = 0 WHERE transfer_id = ?", [id])?; Ok(()) }
/// Moves the destination, for example from the temporary file to the final one.
pub fn transfer_ref(c: &Db, id: &Id, os_ref: &str) -> Result<()> { c.execute("UPDATE transfer SET os_ref = ? WHERE transfer_id = ?", params![os_ref, id])?; Ok(()) }

pub fn to_entry(c: &Db, peer: &Id, i: &Item, thumb: Option<Vec<u8>>) -> Result<pb::FileEntry> {
    Ok(pb::FileEntry { handle: handle(c, peer, i.id)?, name: i.name.clone(), folder: i.folder.clone(), mime: i.mime.clone(), bytes: i.bytes, modified_ms: i.modified_at, width: i.width.unwrap_or(0), height: i.height.unwrap_or(0), length_ms: i.length_ms.unwrap_or(0), thumb: thumb.unwrap_or_default() })
}

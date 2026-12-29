//! Files. The owner's phone keeps an index of what it shares, and answers page by page and block by block. In a
//! transfer the receiver asks for every block, so resuming, parallel requests and a change of route need no protocol of their own.
use crate::{api::*, links::Conn, node::*, recv::Msg, send::{Back, Post}};
use circle_crypto::handle::Class;
use circle_proto::{ids, pb, pb::file_op::Op, token::Limits, Body, Id};
use circle_store::{audit, circle, files as db, files::Transfer, grants, misc, Db};
use futures_util::{future::BoxFuture, stream::{self, FuturesUnordered}, FutureExt, StreamExt};
use serde_json::json;
use sha2::{Digest, Sha256};
use std::{collections::{HashMap, HashSet, VecDeque}, fs::File, os::{fd::FromRawFd, unix::fs::FileExt}, sync::Arc, time::{Duration, Instant}};
use tokio::time::sleep;

#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq)]
pub enum FolderKind { Photo, Video, Audio, Download, Document, Folder }
const KINDS: [(FolderKind, &str); 6] = [(FolderKind::Photo, "photo"), (FolderKind::Video, "video"), (FolderKind::Audio, "audio"), (FolderKind::Download, "download"), (FolderKind::Document, "document"), (FolderKind::Folder, "folder")];
fn kind_name(k: FolderKind) -> &'static str { KINDS.iter().find(|x| x.0 == k).map_or("folder", |x| x.1) }
fn kind_of(s: &str) -> FolderKind { KINDS.iter().find(|x| x.1 == s).map_or(FolderKind::Folder, |x| x.0) }

/// A folder of this phone that permissions can name.
#[derive(uniffi::Record, Clone, Debug)]
pub struct SharedFolder { pub id: String, pub kind: FolderKind, pub os_ref: String, pub label: String, /** where the last scan stopped */ pub change_token: String, pub files: i64, pub bytes: i64 }
#[derive(uniffi::Record, Clone, Debug, Default)]
pub struct FileItem { pub os_ref: String, pub name: String, pub folder: String, pub mime: String, pub bytes: i64, pub width: i32, pub height: i32, pub length_ms: i32, pub taken_ms: i64, pub modified_ms: i64 }

/// A file or folder of another phone. The handle works for this phone only.
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct RemoteFile { pub handle: String, pub is_folder: bool, pub name: String, pub folder: String, pub mime: String, pub bytes: i64, pub modified_ms: i64, pub width: i32, pub height: i32, pub length_ms: i32, pub thumb: Vec<u8> }
/// Everything empty: the shared folders. Without a folder: search in all of them.
#[derive(uniffi::Record, Clone, Debug, Default)]
pub struct FileQuery { pub folder: String, pub text: String, /** such as `image/` */ pub types: Vec<String>, pub from_ms: i64, pub to_ms: i64, /** `next` of the page before */ pub page: String }
#[derive(uniffi::Record, Clone, Debug)]
pub struct RemotePage { pub files: Vec<RemoteFile>, /** empty: that was all */ pub next: String }

#[derive(uniffi::Record, Clone, Debug, Default)]
pub struct OutFile { pub os_ref: String, pub name: String, pub mime: String, pub bytes: i64, /** path below the destination, for whole folders */ pub folder: String }
#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq, Eq)]
pub enum TransferState { /** the receiver has not answered */ Waiting, /** no link at the moment */ Connecting, Running, Paused, /** computing checksums */ Checking, Done, Failed, Cancelled }
#[derive(uniffi::Record, Clone, Debug)]
pub struct TransferInfo { pub id: String, pub group: String, pub group_files: i32, pub device: String, pub who: String, pub sending: bool, pub name: String, pub folder: String, pub mime: String, pub bytes: i64, pub done: i64, pub state: TransferState, /** `lan`, `p2p` or empty */ pub via: String, pub created_ms: i64, pub os_ref: String, pub error: String }

/// What a phone has taken lately.
#[derive(Default)]
pub(crate) struct Usage { day: u64, out: u64, saved: u64, hour: u64, hour_bytes: u64, files: HashSet<i64> }

const BLOCK: u64 = 1 << 20;
const PAGE: usize = 200;
const PAGE_BYTES: usize = 200 << 10;
/// Block number that stands for the list of block hashes, and how many hashes still fit in an offer.
const LIST: u32 = u32::MAX;
const INLINE: usize = 64;
const DIRECTORY: &str = "inode/directory";
static WORKERS: tokio::sync::Semaphore = tokio::sync::Semaphore::const_new(4);

fn io(e: std::io::Error) -> Fail { Fail::Storage { why: e.to_string() } }
fn hidden(path: &str) -> bool { path.split('/').any(|p| p.starts_with('.')) }
/// A path that cannot leave its folder.
fn safe_path(p: &str) -> Option<String> { let p = p.trim_matches('/'); if p.is_empty() { return Some(String::new()) } let v: Option<Vec<String>> = p.split('/').map(db::safe_name).collect(); v.filter(|v| v.len() <= 20).map(|v| v.join("/")) }
fn may(l: &Limits, root: i64) -> bool { l.folders.is_empty() || l.folders.iter().any(|f| f[..] == root.to_be_bytes()) }
fn seen_at(i: &db::Item) -> u64 { i.taken_at.unwrap_or(i.modified_at) }
fn full(t: &Transfer) -> Vec<u8> { let n = t.blocks(); (0..n.div_ceil(8)).map(|b| (0..8).filter(|i| b * 8 + i < n).fold(0, |a, i| a | 1 << i)).collect() }
fn remote(e: pb::FileEntry) -> RemoteFile {
    RemoteFile { handle: hex(&e.handle), is_folder: e.mime == DIRECTORY, name: e.name, folder: e.folder, mime: e.mime, bytes: e.bytes as i64, modified_ms: e.modified_ms as i64, width: e.width as i32, height: e.height as i32, length_ms: e.length_ms as i32, thumb: e.thumb }
}
fn bytes_of(h: &str) -> Res<Vec<u8>> { hex::decode(h).ok().filter(|b| !b.is_empty() && b.len() <= 64).ok_or(input("handle")) }

#[uniffi::export]
impl Node {
    // -------------------------------------------------------------- what this phone shares
    /// Adds a folder to the index. Nobody sees it without a permission.
    pub fn add_folder(&self, kind: FolderKind, os_ref: String, label: String) -> Res<String> {
        let me = self.me()?;
        self.write(|t, fx| { fx.changed(What::Files); Ok(hex(&db::add_root(t, &me.device, kind_name(kind), &os_ref, &label)?.to_be_bytes())) })
    }
    pub fn folders(&self) -> Res<Vec<SharedFolder>> {
        let me = self.me()?;
        Ok(self.store.read(|c| db::roots(c, &me.device)?.into_iter().map(|r| { let (n, b) = db::root_size(c, r.id)?; Ok(SharedFolder { id: hex(&r.id.to_be_bytes()), kind: kind_of(&r.kind), os_ref: r.os_ref, label: r.label, change_token: r.change_token.unwrap_or_default(), files: n as i64, bytes: b as i64 }) }).collect())?)
    }
    pub fn remove_folder(&self, folder: String) -> Res<()> { let r = root_id(&folder)?; self.write(|t, fx| { db::remove_root(t, r)?; fx.changed(What::Files); Ok(()) }) }
    /// New or changed files, in portions of a few hundred. Hidden ones are left out.
    pub fn index_files(&self, folder: String, items: Vec<FileItem>) -> Res<()> {
        let r = root_id(&folder)?;
        let some = |v: i32| (v > 0).then_some(v as u32);
        let v: Vec<db::Item> = items.into_iter().filter(|i| !hidden(&i.name) && !hidden(&i.folder)).map(|i| db::Item { id: 0, root: r, os_id: i.os_ref, name: i.name, folder: i.folder, mime: i.mime, bytes: i.bytes.max(0) as u64, width: some(i.width), height: some(i.height), length_ms: some(i.length_ms), taken_at: (i.taken_ms > 0).then_some(i.taken_ms as u64), modified_at: i.modified_ms.max(0) as u64 }).collect();
        self.write(|t, _| Ok(db::save_items(t, r, &v)?))
    }
    pub fn index_gone(&self, folder: String, os_refs: Vec<String>) -> Res<()> { let r = root_id(&folder)?; self.write(|t, _| Ok(db::remove_items(t, r, &os_refs)?)) }
    /// A scan is complete. `all`: every reference it saw, if it looked at the whole folder.
    pub fn index_done(&self, folder: String, change_token: String, all: Option<Vec<String>>) -> Res<()> {
        let r = root_id(&folder)?;
        self.write(|t, fx| { if let Some(a) = &all { db::keep_only(t, r, a)?; } db::set_change_token(t, r, &change_token)?; fx.changed(What::Files); Ok(()) })
    }

    // -------------------------------------------------------------- transfers
    /// Sends files to another phone. Returns the group, which stands for all of them. `into`: the handle of a shared
    /// folder over there, where this phone may write.
    pub fn send_files(&self, device: String, files: Vec<OutFile>, into: String) -> Res<String> {
        let peer = id(&device)?;
        if files.is_empty() || files.len() > 10_000 { return Err(input("files")) }
        let into = if into.is_empty() { vec![] } else { bytes_of(&into)? };
        self.write(|t, fx| { self.shared(t, &peer)?.ok_or(missing("phone"))?; Ok(hex(&self.queue_files(t, fx, &peer, files, into, vec![])?)) })
    }
    /// The owner's answer to an offer. Accepting one file accepts its whole group.
    pub fn answer_offer(&self, group: String, accept: bool) -> Res<()> {
        let g = id(&group)?;
        self.write(|t, fx| {
            let v: Vec<Transfer> = db::transfers(t, 10_000)?.into_iter().filter(|x| !x.sending && x.state == "offered" && (x.id == g || x.group == Some(g))).collect();
            if v.is_empty() { return Err(missing("offer")) }
            for x in &v { if accept { self.accept(t, fx, x)?; } else { db::transfer_state(t, &x.id, "cancelled", None, self.now())?; self.post_reply(t, fx, x, false, vec![])?; } }
            fx.changed(What::Transfers);
            Ok(())
        })
    }
    /// Stops a file or a whole group, on both sides.
    pub fn cancel_transfer(&self, transfer: String) -> Res<()> {
        let k = id(&transfer)?;
        self.write(|t, fx| {
            for x in db::transfers(t, 10_000)?.into_iter().filter(|x| (x.id == k || x.group == Some(k)) && !matches!(x.state.as_str(), "done" | "failed" | "cancelled")) { self.end_transfer(t, fx, &x, "cancelled", None)?; self.post_reply(t, fx, &x, false, vec![])?; }
            Ok(())
        })
    }
    /// Only where files arrive.
    pub fn pause_transfer(&self, transfer: String, on: bool) -> Res<()> {
        let k = id(&transfer)?;
        self.write(|t, fx| {
            for x in db::transfers(t, 10_000)?.into_iter().filter(|x| !x.sending && (x.id == k || x.group == Some(k)) && x.state == if on { "active" } else { "paused" }) { db::transfer_state(t, &x.id, if on { "paused" } else { "active" }, None, self.now())?; let p = x.peer; fx.then(move |n| if !on { n.pull_soon(p) }); }
            fx.changed(What::Transfers);
            Ok(())
        })
    }
    /// Newest first.
    pub fn transfers(&self, limit: i32) -> Res<Vec<TransferInfo>> {
        let (pulling, up) = { let m = self.mem.lock(); (m.pulling.clone(), m.conns.iter().filter(|c| c.1.iter().any(|c| c.is_open())).map(|c| *c.0).collect::<HashSet<Id>>()) };
        Ok(self.store.read(|c| {
            Ok(db::transfers(c, limit.clamp(1, 10_000) as u32)?.into_iter().map(|x| {
                let who = circle::peer(c, &x.peer).ok().flatten().and_then(|p| circle::name_of(c, &p.user_id).ok().flatten()).unwrap_or_default().0;
                let state = match x.state.as_str() {
                    "offered" => TransferState::Waiting, "verifying" => TransferState::Checking, "done" => TransferState::Done, "failed" => TransferState::Failed, "cancelled" => TransferState::Cancelled,
                    "paused" => if x.sending { TransferState::Waiting } else { TransferState::Paused },
                    _ => if up.contains(&x.peer) && (x.sending || pulling.contains(&x.peer)) { TransferState::Running } else { TransferState::Connecting },
                };
                TransferInfo { id: hex(&x.id), group: hex(&x.group.unwrap_or(x.id)), group_files: x.group_files as i32, device: hex(&x.peer), who, sending: x.sending, name: x.name, folder: x.folder, mime: x.mime, bytes: x.bytes as i64, done: x.done as i64, state, via: x.via.unwrap_or_default(), created_ms: x.created as i64, os_ref: x.os_ref, error: x.error.unwrap_or_default() }
            }).collect())
        })?)
    }
}
fn root_id(s: &str) -> Res<i64> { hex::decode(s).ok().and_then(|b| b.try_into().ok()).map(i64::from_be_bytes).ok_or(input("folder")) }

#[uniffi::export(async_runtime = "tokio")]
impl Node {
    // -------------------------------------------------------------- what other phones share
    pub async fn browse(&self, device: String, query: FileQuery) -> Res<RemotePage> {
        let bin = |s: &str| if s.is_empty() { Ok(vec![]) } else { bytes_of(s) };
        let q = pb::CatalogQuery { root: bin(&query.folder)?, text: query.text, mime_prefix: query.types, from_ms: query.from_ms.max(0) as u64, to_ms: query.to_ms.max(0) as u64, page_token: bin(&query.page)?, limit: PAGE as u32 };
        match self.question(&device, Body::CatalogQuery(q), 20).await? { Body::CatalogPage(p) => Ok(RemotePage { files: p.entries.into_iter().map(remote).collect(), next: hex(&p.next_page) }), _ => Err(Fail::Refused { why: "answer".into() }) }
    }
    /// A picture of a file (`edge_px` 160, 320 or 1280), or with `max_kbps` a two-second piece of a video from `from_ms` on.
    pub async fn remote_preview(&self, device: String, handle: String, edge_px: i32, from_ms: i64, max_kbps: i32) -> Res<Vec<u8>> {
        let r = pb::PreviewRequest { handle: bytes_of(&handle)?, edge_px: edge_px.clamp(100, 4000) as u32, from_ms: from_ms.max(0) as u32, max_kbps: max_kbps.max(0) as u32 };
        let Body::FileOpResult(pb::FileOpResult { entry: Some(e), .. }) = self.question(&device, Body::PreviewRequest(r), 30).await? else { return Err(Fail::Refused { why: "answer".into() }) };
        if !e.thumb.is_empty() { return Ok(e.thumb) }
        if e.bytes > 64 << 20 { return Err(input("preview")) }
        let c = self.data_link(&id(&device)?).await.ok_or(Fail::Offline)?;
        let now = self.now();
        let parts: Vec<Res<Vec<u8>>> = stream::iter((0..e.bytes.div_ceil(BLOCK)).map(|i| c.block(pb::BlockRequest { handle: e.handle.clone(), index: i as u32, length: BLOCK as u32, ..Default::default() }, now))).buffered(4).collect().await;
        Ok(parts.into_iter().collect::<Res<Vec<_>>>()?.concat())
    }
    /// Part of a file, for playing it without a download. May return less than asked for.
    pub async fn remote_read(&self, device: String, handle: String, offset: i64, length: i32) -> Res<Vec<u8>> {
        let (h, at) = (bytes_of(&handle)?, offset.max(0) as u64);
        let c = self.data_link(&id(&device)?).await.ok_or(Fail::Offline)?;
        let within = (at % BLOCK) as u32;
        c.block(pb::BlockRequest { handle: h, index: (at / BLOCK) as u32, offset: within, length: (length.max(1) as u32).min(BLOCK as u32 - within), ..Default::default() }, self.now()).await
    }
    /// Renames, deletes, or makes a folder inside a shared folder. The owner may have to confirm it over there.
    pub async fn remote_change(&self, device: String, handle: String, change: FileChange) -> Res<()> {
        let (op, name) = match change { FileChange::Rename { name } => (Op::Rename, name), FileChange::Delete => (Op::Delete, String::new()), FileChange::NewFolder { name } => (Op::Mkdir, name) };
        self.question(&device, Body::FileOp(pb::FileOp { op: op as i32, handle: bytes_of(&handle)?, name }), 130).await.map(|_| ())
    }
    /// Copies a file to this phone. It then appears among the transfers.
    pub async fn download(&self, device: String, handle: String) -> Res<()> {
        let (d, h, now) = (id(&device)?, bytes_of(&handle)?, self.now());
        self.mem.lock().wanted.insert((d, h.clone()), now);
        self.question(&device, Body::FileOp(pb::FileOp { op: Op::Get as i32, handle: h, name: String::new() }), 20).await.map(|_| ())
    }
}

impl Node {
    /// Asks another phone over a direct link and turns a refusal into an error.
    pub(crate) async fn question(&self, device: &str, body: Body, wait_s: u64) -> Res<Body> {
        let d = id(device)?;
        self.data_link(&d).await.ok_or(Fail::Offline)?;
        match self.ask(&d, body, None, Duration::from_secs(wait_s)).await? { Body::FileOpResult(r) if !r.ok => Err(Fail::Refused { why: r.error }), b => Ok(b) }
    }
    fn file(&self, os_ref: &str, write: bool) -> Res<Arc<File>> {
        let now = self.now();
        let key = format!("{}{os_ref}", if write { "w" } else { "r" });
        if let Some(f) = self.mem.lock().files.get_mut(&key) { f.1 = now; return Ok(f.0.clone()) }
        let fd = self.host.open_file(os_ref.into(), write)?;
        // SAFETY: the phone hands over a fresh descriptor and does not use it any more.
        let f = Arc::new(unsafe { File::from_raw_fd(fd) });
        self.mem.lock().files.insert(key, (f.clone(), now));
        self.sooner(Timer::Files, now + 30_000);
        Ok(f)
    }
    pub(crate) fn tidy_files(&self) {
        let now = self.now();
        let mut m = self.mem.lock();
        m.files.retain(|_, f| f.1 + 30_000 > now);
        m.pieces.retain(|_, p| p.2 + MINUTE > now);
        m.wanted.retain(|_, at| *at + HOUR > now);
        let any = !m.files.is_empty() || !m.pieces.is_empty();
        drop(m);
        if any { self.sooner(Timer::Files, now + 30_000); }
    }

    // -------------------------------------------------------------- answering
    pub(crate) fn on_catalog(&self, t: &Db, fx: &mut Fx, m: &Msg, q: &pb::CatalogQuery) -> Res<()> {
        let l = match self.permit(t, m, "file.read") { Ok(l) => l, Err(e) => return self.say_no(t, fx, m, "file.read", e) };
        let mut roots: Vec<db::Root> = db::roots(t, &self.me()?.device)?.into_iter().filter(|r| may(&l, r.id)).collect();
        if !q.root.is_empty() { let r = db::from_root_handle(t, m.dev(), &q.root)?.map(|r| r.id); roots.retain(|x| Some(x.id) == r); if roots.is_empty() { return self.say_no(t, fx, m, "file.read", missing("folder")) } }
        self.used(t, fx, m, "file.read", "file_list", json!({ "folders": roots.iter().map(|r| &r.label).collect::<Vec<_>>() }))?;
        let b = m.back();
        if q.root.is_empty() && q.text.trim().is_empty() && q.mime_prefix.is_empty() {
            let entries = roots.iter().map(|r| Ok(pb::FileEntry { handle: db::root_handle(t, m.dev(), r.id)?, name: r.label.clone(), folder: r.kind.clone(), mime: DIRECTORY.into(), bytes: db::root_size(t, r.id)?.1, ..Default::default() })).collect::<Res<_>>()?;
            fx.then(move |n| n.reply(&b, Body::CatalogPage(pb::CatalogPage { entries, ..Default::default() })));
            return Ok(())
        }
        let num = |i: usize| q.page_token.get(i..i + 8).map(|b| i64::from_be_bytes(b.try_into().unwrap()));
        let limit = (q.limit as usize).clamp(1, PAGE);
        let items = db::query(t, &db::Query { roots: &roots.iter().map(|r| r.id).collect::<Vec<_>>(), text: &q.text, mime: &q.mime_prefix, from: q.from_ms, to: q.to_ms, after: num(0).zip(num(8)), limit: limit as u32 })?;
        let token = roots.first().filter(|_| roots.len() == 1).and_then(|r| r.change_token.clone()).unwrap_or_default();
        fx.then(move |n| { let n = n.arc(); let k = n.clone(); k.go(async move { let p = n.page(&b.to, items, limit, token).await; n.reply(&b, Body::CatalogPage(p)); }); });
        Ok(())
    }
    /// Small previews are made for a second; the viewer asks for the rest one by one.
    async fn page(&self, peer: &Id, items: Vec<db::Item>, limit: usize, change_token: String) -> pb::CatalogPage {
        let (end, all) = (Instant::now() + Duration::from_secs(1), items.len());
        let mut s = stream::iter(items).map(|i| async move { let p = self.picture(&i, 160, Some(end)).await.ok(); (i, p) }).buffered(4);
        let (mut p, mut size, mut last) = (pb::CatalogPage { change_token, ..Default::default() }, 0, None);
        while let Some((i, thumb)) = s.next().await {
            let Ok(e) = self.store.read(|c| db::to_entry(c, peer, &i, thumb)) else { continue };
            size += e.thumb.len() + e.name.len() + e.folder.len() + 80;
            if size > PAGE_BYTES && !p.entries.is_empty() { break }
            last = Some((seen_at(&i) as i64, i.id));
            p.entries.push(e);
        }
        if (p.entries.len() < all || all == limit) && let Some((at, id)) = last { p.next_page = [at.to_be_bytes(), id.to_be_bytes()].concat(); }
        p
    }
    async fn picture(&self, i: &db::Item, edge: u32, until: Option<Instant>) -> Res<Vec<u8>> {
        if !i.mime.starts_with("image/") && !i.mime.starts_with("video/") { return Err(missing("picture")) }
        let (now, item) = (self.now(), i.id);
        if let Some(t) = self.write(|c, _| Ok(db::thumb(c, item, edge, now)?))? { return Ok(t) }
        let _one = WORKERS.acquire().await.map_err(|_| Fail::Offline)?;
        if until.is_some_and(|u| Instant::now() > u) { return Err(Fail::Timeout) }
        let (os, mime) = (i.os_id.clone(), i.mime.clone());
        let img = self.blocking(move |n| Ok(n.host.thumbnail(os, mime, edge as i32)?)).await?;
        self.write(|c, _| Ok(db::save_thumb(c, item, edge, &img, now)?))?;
        Ok(img)
    }
    pub(crate) fn on_preview(&self, t: &Db, fx: &mut Fx, m: &Msg, r: &pb::PreviewRequest) -> Res<()> {
        let item = match self.shared_item(t, m, "file.read", &r.handle) { Ok(i) => i, Err(e) => return self.say_no(t, fx, m, "file.read", e) };
        self.opened(t, fx, m.from, m.conn.as_ref(), &item)?;
        let (b, r) = (m.back(), r.clone());
        fx.then(move |n| { let n = n.arc(); let k = n.clone(); k.go(async move {
            let made = if r.max_kbps > 0 { let os = item.os_id.clone(); n.blocking(move |n| Ok(n.host.preview(os, r.from_ms as i64, r.edge_px as i32, r.max_kbps.min(20_000) as i32)?)).await } else { let e = [160, 320, 1280].into_iter().find(|e| *e >= r.edge_px).unwrap_or(1280); n.picture(&item, e, None).await };
            n.reply(&b, Body::FileOpResult(match made {
                Err(e) => pb::FileOpResult { ok: false, error: e.to_string(), entry: None },
                Ok(d) => {
                    let mut e = pb::FileEntry { bytes: d.len() as u64, ..Default::default() };
                    if d.len() <= PAGE_BYTES { e.thumb = d } else {
                        let key: Id = ids::random();
                        let now = n.now();
                        { let mut m = n.mem.lock(); if m.pieces.len() >= 16 && let Some(old) = m.pieces.iter().min_by_key(|p| p.1.2).map(|p| *p.0) { m.pieces.remove(&old); } m.pieces.insert(key, (b.to, Arc::new(d), now)); }
                        n.sooner(Timer::Files, now + MINUTE);
                        e.handle = key.to_vec();
                    }
                    pb::FileOpResult { ok: true, error: String::new(), entry: Some(e) }
                }
            }));
        }); });
        Ok(())
    }
    fn shared_item(&self, t: &Db, m: &Msg, scope: &str, handle: &[u8]) -> Res<db::Item> {
        let l = self.permit(t, m, scope)?;
        db::from_handle(t, m.dev(), handle)?.filter(|i| may(&l, i.root)).ok_or(missing("file"))
    }
    /// One line in the log for each file, not for each block.
    fn opened(&self, t: &Db, fx: &mut Fx, p: &circle::Peer, conn: Option<&Arc<Conn>>, i: &db::Item) -> Res<()> {
        let now = self.now();
        let new = { let mut m = self.mem.lock(); let u = m.usage.entry(p.device_id).or_default(); if u.hour + HOUR <= now { (u.hour, u.hour_bytes) = (now, 0); u.files.clear(); } u.files.insert(i.id) };
        if new { self.log_use(t, fx, p, conn, "file.read", "file_read", json!({ "name": i.name, "bytes": i.bytes }))?; }
        Ok(())
    }
    /// Counts what leaves, stops at the owner's daily limit, and tells the owner about bulk copying.
    fn count_out(&self, t: &Db, fx: &mut Fx, p: &circle::Peer, l: &Limits, bytes: u64) -> Res<()> {
        let (now, dev) = (self.now(), p.device_id);
        let key = format!("bytes:{}", hex(&dev));
        let known = self.mem.lock().usage.get(&dev).is_some_and(|u| u.day == now / DAY);
        let stored: Option<(u64, u64)> = if known { None } else { misc::get(t, &key)? };
        let (save, bulk) = {
            let mut m = self.mem.lock();
            let u = m.usage.entry(dev).or_default();
            if !known { (u.day, u.out) = (now / DAY, stored.filter(|s| s.0 == now / DAY).map_or(0, |s| s.1)); u.saved = u.out; }
            if l.bytes_per_day.is_some_and(|max| u.out + bytes > max) { return Err(denied("daily limit")) }
            u.out += bytes;
            u.hour_bytes += bytes;
            let bulk = u.files.len() > 50 || u.hour_bytes > 500_000_000;
            let save = (u.out - u.saved > 16 << 20 || !known).then(|| { u.saved = u.out; (u.day, u.out) });
            (save, bulk && m.once(&dev, "bulk", HOUR, now))
        };
        if let Some(s) = save { misc::set(t, &key, &s)?; }
        if bulk { let (who, verified) = circle::name_of(t, &p.user_id)?.unwrap_or_default(); fx.notify(Notice { who, verified, user: hex(&p.user_id), device: hex(&dev), text: p.label.clone(), ..Notice::new(NoticeKind::BulkCopy, Level::Urgent, format!("bulk:{}", hex(&dev)), now) }); }
        Ok(())
    }

    pub(crate) fn on_file_op(&self, t: &Db, fx: &mut Fx, m: &Msg, r: &pb::FileOp) -> Res<()> {
        let op = Op::try_from(r.op).map_err(|_| input("operation"))?;
        let scope = if matches!(op, Op::Stat | Op::Get) { "file.read" } else { "file.write" };
        let no = |fx: &mut Fx, e: Fail| self.say_no(t, fx, m, scope, e);
        let b = m.back();
        if op == Op::Mkdir {
            let l = match self.permit(t, m, scope) { Ok(l) => l, Err(e) => return no(fx, e) };
            let (Some(root), Some(name)) = (db::from_root_handle(t, m.dev(), &r.handle)?.filter(|r| may(&l, r.id)), safe_path(&r.name).filter(|n| !n.is_empty())) else { return no(fx, missing("folder")) };
            self.log_use(t, fx, m.from, m.conn.as_ref(), scope, "file_mkdir", json!({ "folder": root.label, "name": name }))?;
            self.change_file(fx, b, root.os_ref, FileChange::NewFolder { name }, None);
            return Ok(())
        }
        let item = match self.shared_item(t, m, scope, &r.handle) { Ok(i) => i, Err(e) => return no(fx, e) };
        let entry = db::to_entry(t, m.dev(), &item, None)?;
        match op {
            Op::Stat => fx.then(move |n| n.reply(&b, Body::FileOpResult(pb::FileOpResult { ok: true, error: String::new(), entry: Some(entry) }))),
            Op::Get => {
                let l = self.permit(t, m, scope)?;
                if let Err(e) = self.count_out(t, fx, m.from, &l, 0).and_then(|_| if l.bytes_per_day.is_some_and(|d| item.bytes > d) { Err(denied("daily limit")) } else { Ok(()) }) { return no(fx, e) }
                self.opened(t, fx, m.from, m.conn.as_ref(), &item)?;
                self.queue_files(t, fx, m.dev(), vec![OutFile { os_ref: item.os_id, name: item.name, mime: item.mime, bytes: item.bytes as i64, folder: String::new() }], vec![], r.handle.clone())?;
                fx.then(move |n| n.reply(&b, Body::FileOpResult(pb::FileOpResult { ok: true, error: String::new(), entry: Some(entry) })));
            }
            Op::Rename => {
                let Some(name) = db::safe_name(&r.name) else { return no(fx, input("name")) };
                self.log_use(t, fx, m.from, m.conn.as_ref(), scope, "file_rename", json!({ "from": item.name, "to": name }))?;
                self.change_file(fx, b, item.os_id, FileChange::Rename { name }, Some(item.id));
            }
            _ => {
                self.log_use(t, fx, m.from, m.conn.as_ref(), scope, "file_delete", json!({ "name": item.name, "bytes": item.bytes }))?;
                self.change_file(fx, b, item.os_id, FileChange::Delete, Some(item.id));
            }
        }
        Ok(())
    }
    /// The system may ask the owner first, so this can take minutes.
    fn change_file(&self, fx: &mut Fx, b: Back, os_ref: String, change: FileChange, item: Option<i64>) {
        fx.then(move |n| { let n = n.arc(); let k = n.clone(); k.go(async move {
            let c = change.clone();
            let r = n.blocking(move |n| Ok(n.host.change_file(os_ref, c)?)).await;
            if let (Ok(new), Some(i)) = (&r, item) { let _ = n.write(|t, fx| { fx.changed(What::Files); match &change { FileChange::Rename { name } => db::rename_item(t, i, name, new)?, _ => db::remove_item(t, i)? } Ok(()) }); }
            n.reply(&b, Body::FileOpResult(pb::FileOpResult { ok: r.is_ok(), error: r.err().map(|e| e.to_string()).unwrap_or_default(), entry: None }));
        }); });
    }

    /// A piece of a file, of a preview or of a transfer. None refuses.
    pub(crate) async fn serve_block(&self, c: &Arc<Conn>, r: pb::BlockRequest) -> Option<Vec<u8>> {
        let c = c.clone();
        self.blocking(move |n| n.read_block(&c, &r)).await.inspect_err(|e| log::debug!("block refused: {e}")).ok()
    }
    fn read_block(&self, c: &Arc<Conn>, r: &pb::BlockRequest) -> Res<Vec<u8>> {
        let len = r.length.min(16 << 20) as u64;
        let read = |os: &str, at: u64, len: u64| -> Res<Vec<u8>> { let f = self.file(os, false)?; let mut b = vec![0; len as usize]; f.read_exact_at(&mut b, at).map_err(io)?; Ok(b) };
        if let Some(k) = ids::id(&r.transfer_id) {
            let (x, limits, peer) = self.store.read(|d| {
                let x = db::transfer(d, &k)?.filter(|x| x.sending && x.peer == c.peer && matches!(x.state.as_str(), "offered" | "active"));
                let l = match &x { Some(x) if x.asked => Some(self.permit_on(d, &c.peer, Some(c), "file.read", self.now())), _ => None };
                Ok((x, l, circle::peer(d, &c.peer)?))
            })?;
            let (x, peer) = (x.ok_or(missing("transfer"))?, peer.ok_or(missing("phone"))?);
            let limits = limits.transpose()?;
            if r.index == LIST { return Ok(self.store.read(|d| db::hash_list(d, &k))?) }
            if r.index >= x.blocks() { return Err(input("block")) }
            let whole = x.block_len(r.index) as u64;
            let len = len.min(whole.saturating_sub(r.offset as u64));
            let data = read(&x.os_ref, r.index as u64 * x.block as u64 + r.offset as u64, len)?;
            self.write(|t, fx| {
                if let Some(l) = &limits { self.count_out(t, fx, &peer, l, len)?; }
                if x.state == "offered" { db::transfer_state(t, &k, "active", None, self.now())?; }
                if x.via.as_deref() != Some(c.route()) { db::transfer_via(t, &k, c.route())?; }
                if len == whole { db::have_block(t, &k, r.index)?; }
                self.progress(fx);
                Ok(())
            })?;
            return Ok(data)
        }
        let at = r.index as u64 * BLOCK + r.offset as u64;
        if let Some(k) = ids::id(&r.handle) {
            let p = self.mem.lock().pieces.get(&k).filter(|p| p.0 == c.peer).map(|p| p.1.clone()).ok_or(missing("preview"))?;
            let from = (at as usize).min(p.len());
            return Ok(p[from..(from + len as usize).min(p.len())].to_vec())
        }
        let (item, limits, peer) = self.write(|t, fx| {
            let p = circle::peer(t, &c.peer)?.ok_or(missing("phone"))?;
            let l = self.permit_on(t, &c.peer, Some(c), "file.read", self.now())?;
            let i = db::from_handle(t, &c.peer, &r.handle)?.filter(|i| may(&l, i.root)).ok_or(missing("file"))?;
            self.opened(t, fx, &p, Some(c), &i)?;
            Ok((i, l, p))
        })?;
        let len = len.min(item.bytes.saturating_sub(at));
        let data = read(&item.os_id, at, len)?;
        self.write(|t, fx| self.count_out(t, fx, &peer, &limits, len))?;
        Ok(data)
    }
    fn progress(&self, fx: &mut Fx) { let now = self.now(); let mut m = self.mem.lock(); if m.shown + 300 <= now || m.shown > now { m.shown = now; drop(m); fx.changed(What::Transfers); } }

    // -------------------------------------------------------------- sending
    /// `handle`: the other side asked for this file. The offer follows as soon as the checksums are known.
    fn queue_files(&self, t: &Db, fx: &mut Fx, peer: &Id, files: Vec<OutFile>, into: Vec<u8>, handle: Vec<u8>) -> Res<Id> {
        let now = self.now();
        let group: Id = ids::uuid7(now);
        let (n, total) = (files.len() as u32, files.iter().map(|f| f.bytes.max(0) as u64).sum::<u64>());
        for (i, f) in files.into_iter().enumerate() {
            let (name, folder) = (db::safe_name(&f.name).ok_or(input("file name"))?, safe_path(&f.folder).ok_or(input("folder"))?);
            let bytes = f.bytes.max(0) as u64;
            let block = db::block_size(bytes);
            let mime = if f.mime.is_empty() { "application/octet-stream".into() } else { f.mime };
            // Numbers inside a group rise, so the first file stays the first.
            let mut k: Id = ids::uuid7(now + i as u64 / 4096);
            (k[6], k[7]) = (0x70 | (i >> 8 & 15) as u8, i as u8);
            db::add_transfer(t, &Transfer { id: k, peer: *peer, sending: true, name, mime, bytes, block, sha256: None, os_ref: f.os_ref, have: vec![0; bytes.div_ceil(block as u64).div_ceil(8) as usize], done: 0, state: "verifying".into(), via: None, created: now, error: None, group: Some(group), folder, group_files: n, asked: !handle.is_empty() }, &[])?;
        }
        misc::set(t, &format!("offer:{}", hex(&group)), &(hex(&into), hex(&handle), total))?;
        fx.changed(What::Transfers);
        fx.then(|n| n.hash_soon());
        Ok(group)
    }
    fn hash_soon(&self) { if !std::mem::replace(&mut self.mem.lock().hashing, true) { let n = self.arc(); self.go(async move { n.hash_all().await; }); } }
    async fn hash_all(&self) {
        loop {
            let next = self.store.read(|c| Ok(db::running(c, None, true)?.into_iter().find(|x| x.state == "verifying"))).ok().flatten();
            let Some(x) = next else { self.mem.lock().hashing = false; let more = self.store.read(|c| Ok(db::running(c, None, true)?.iter().any(|x| x.state == "verifying"))).unwrap_or(false); if more { self.hash_soon(); } return };
            let (os, block, bytes) = (x.os_ref.clone(), x.block as usize, x.bytes);
            let r = self.blocking(move |n| { let f = n.file(&os, false)?; if f.metadata().map_err(io)?.len() != bytes { return Err(input("file size")) } hashes(&f, bytes, block) }).await;
            let _ = self.write(|t, fx| {
                match r {
                    Err(e) => { log::info!("cannot read {}: {e}", x.name); self.end_transfer(t, fx, &x, "failed", Some("file")) }
                    Ok((sha, blocks)) => {
                        db::set_sha256(t, &x.id, &sha)?;
                        db::set_blocks(t, &x.id, &blocks)?;
                        // The receiver answers for the first file, and the others follow when the answer is yes.
                        let group = db::group(t, &x.peer, &x.group.unwrap_or(x.id))?;
                        let go = group.first().is_some_and(|g| g.id == x.id) || group.iter().any(|g| matches!(g.state.as_str(), "active" | "done"));
                        db::transfer_state(t, &x.id, if go { "offered" } else { "paused" }, None, self.now())?;
                        if go { self.offer(t, fx, &x.id)?; }
                        self.progress(fx);
                        Ok(())
                    }
                }
            });
        }
    }
    fn offer(&self, t: &Db, fx: &mut Fx, k: &Id) -> Res<()> {
        let x = db::transfer(t, k)?.ok_or(missing("transfer"))?;
        let group = x.group.unwrap_or(x.id);
        let (into, handle, total): (String, String, u64) = misc::get(t, &format!("offer:{}", hex(&group)))?.unwrap_or_default();
        let list = db::hash_list(t, k)?;
        let blocks: Vec<Vec<u8>> = if list.len() / 32 <= INLINE { list.chunks(32).map(|b| b.to_vec()).collect() } else { vec![] };
        let first = db::group(t, &x.peer, &group)?.first().is_some_and(|g| g.id == x.id);
        let o = pb::TransferOffer { transfer_id: x.id.to_vec(), handle: hex::decode(handle).unwrap_or_default(), name: x.name, mime: x.mime, bytes: x.bytes, block_size: x.block, sha256: x.sha256.unwrap_or_default().to_vec(), block_sha256: blocks, group: group.to_vec(), folder: x.folder, group_files: x.group_files, into: hex::decode(into).unwrap_or_default(), group_bytes: total };
        self.post(t, fx, &x.peer, self.shared(t, &x.peer)?, Body::TransferOffer(o), if first && !x.asked { Post::alert() } else { Post::normal() })?;
        Ok(())
    }
    fn post_reply(&self, t: &Db, fx: &mut Fx, x: &Transfer, accept: bool, have: Vec<u8>) -> Res<()> {
        self.post(t, fx, &x.peer, self.shared(t, &x.peer)?, Body::TransferReply(pb::TransferReply { transfer_id: x.id.to_vec(), accept, have }), Post::normal().wake(Class::Silent)).map(|_| ())
    }
    /// Notes the end of a transfer that did not succeed, and throws away what had arrived.
    fn end_transfer(&self, t: &Db, fx: &mut Fx, x: &Transfer, state: &'static str, error: Option<&str>) -> Res<()> {
        let now = self.now();
        db::transfer_state(t, &x.id, state, error, now)?;
        fx.changed(What::Transfers);
        if !x.sending && !x.os_ref.is_empty() && !x.os_ref.starts_with(INTO) { let os = x.os_ref.clone(); fx.then(move |n| { n.forget_file(&os); let _ = n.host.finish_file(os, false); }); }
        if state == "failed" { let n = self.transfer_notice(t, x, NoticeKind::FileFailed, Level::Normal)?; fx.notify(Notice { text: error.unwrap_or_default().into(), ..n }); }
        Ok(())
    }
    fn forget_file(&self, os: &str) { let mut m = self.mem.lock(); m.files.remove(&format!("r{os}")); m.files.remove(&format!("w{os}")); }
    /// One notification for a whole group.
    fn transfer_notice(&self, t: &Db, x: &Transfer, kind: NoticeKind, level: Level) -> Res<Notice> {
        let p = circle::peer(t, &x.peer)?;
        let (who, verified) = p.as_ref().and_then(|p| circle::name_of(t, &p.user_id).ok().flatten()).unwrap_or_default();
        let g = hex(&x.group.unwrap_or(x.id));
        Ok(Notice { who, verified, user: p.map(|p| hex(&p.user_id)).unwrap_or_default(), device: hex(&x.peer), what: x.name.clone(), number: x.group_files as i64, reference: g.clone(), ..Notice::new(kind, level, format!("files:{g}"), self.now()) })
    }
    pub(crate) fn on_transfer_reply(&self, t: &Db, fx: &mut Fx, m: &Msg, r: &pb::TransferReply) -> Res<()> {
        let k = ids::id(&r.transfer_id).ok_or(input("transfer"))?;
        let x = db::transfer(t, &k)?.filter(|x| x.peer == *m.dev() && !matches!(x.state.as_str(), "done" | "failed" | "cancelled")).ok_or(missing("transfer"))?;
        fx.changed(What::Transfers);
        let group = db::group(t, m.dev(), &x.group.unwrap_or(k))?;
        if !r.accept {
            // The first answer is for the whole group.
            let all = x.sending && x.state == "offered";
            for y in group.iter().filter(|y| y.id == k || all && !matches!(y.state.as_str(), "done" | "failed" | "cancelled")) { self.end_transfer(t, fx, y, "cancelled", Some(if all { "refused" } else { "cancelled" }))?; }
            if all { let n = self.transfer_notice(t, &x, NoticeKind::FileFailed, Level::Quiet)?; fx.notify(Notice { text: "refused".into(), ..n }); }
            return Ok(())
        }
        if !x.sending { return Ok(()) }
        if r.have == full(&x) && x.sha256.is_some() {
            db::transfer_state(t, &k, "done", None, m.now)?;
            fx.then({ let os = x.os_ref.clone(); move |n| n.forget_file(&os) });
            if group.iter().all(|y| y.id == k || y.state == "done") && !x.asked { fx.notify(self.transfer_notice(t, &x, NoticeKind::FileSent, Level::Quiet)?); }
        } else { db::transfer_state(t, &k, "active", None, m.now)?; }
        for y in group.iter().filter(|y| y.state == "paused") { db::transfer_state(t, &y.id, "offered", None, m.now)?; self.offer(t, fx, &y.id)?; }
        Ok(())
    }

    // -------------------------------------------------------------- receiving
    pub(crate) fn on_offer(&self, t: &Db, fx: &mut Fx, m: &Msg, o: &pb::TransferOffer) -> Res<()> {
        let k = ids::id(&o.transfer_id).ok_or(input("transfer"))?;
        let (name, folder) = (db::safe_name(&o.name).ok_or(input("file name"))?, safe_path(&o.folder).ok_or(input("folder"))?);
        let sha = ids::key32(&o.sha256).ok_or(input("checksum"))?;
        let blocks = if o.block_size >= 1 << 20 && o.block_size <= 16 << 20 { o.bytes.div_ceil(o.block_size as u64) } else { u64::MAX };
        if blocks > 4096 || !o.block_sha256.iter().all(|b| b.len() == 32) || !(o.block_sha256.len() as u64 == blocks || o.block_sha256.is_empty() && blocks > INLINE as u64) { return Err(input("offer")) }
        if db::transfer(t, &k)?.is_some() { return Ok(()) }
        let me = self.me()?;
        let group = ids::id(&o.group).filter(|g| *g != k);
        let before = match group { Some(g) => db::group(t, m.dev(), &g)?, None => vec![] };
        let wanted = !o.handle.is_empty() && self.mem.lock().wanted.remove(&(*m.dev(), o.handle.clone())).is_some();
        let mut x = Transfer { id: k, peer: *m.dev(), sending: false, name, mime: o.mime.chars().take(120).collect(), bytes: o.bytes, block: o.block_size, sha256: Some(sha), os_ref: String::new(), have: vec![0; blocks.div_ceil(8) as usize], done: 0, state: "offered".into(), via: None, created: m.now, error: None, group, folder, group_files: o.group_files.clamp(1, 10_000), asked: false };
        let mut yes = wanted || *m.user() == me.user || before.iter().any(|y| !y.sending && matches!(y.state.as_str(), "active" | "verifying" | "done" | "paused"));
        if !o.into.is_empty() {
            // Written straight into a shared folder: only with that permission.
            let root = match self.permit(t, m, "file.write") {
                Ok(l) => db::from_root_handle(t, m.dev(), &o.into)?.filter(|r| may(&l, r.id) && l.bytes_per_day.is_none_or(|d| o.bytes <= d)).ok_or(missing("folder")),
                Err(e) => Err(e),
            };
            match root {
                Ok(r) => { (x.os_ref, x.asked, yes) = (format!("{INTO}{}", r.os_ref), true, true); self.log_use(t, fx, m.from, m.conn.as_ref(), "file.write", "file_write", json!({ "folder": r.label, "name": x.name, "bytes": x.bytes }))?; }
                Err(e) => { self.post_reply(t, fx, &x, false, vec![])?; return self.say_no(t, fx, m, "file.write", e) }
            }
        }
        // A flood of questions is worse than a lost one.
        if !yes && db::transfers(t, 1000)?.iter().filter(|y| y.peer == x.peer && !y.sending && y.state == "offered").count() >= 20 { return self.post_reply(t, fx, &x, false, vec![]) }
        db::add_transfer(t, &x, &o.block_sha256)?;
        fx.changed(What::Transfers);
        if yes { return self.accept(t, fx, &x) }
        let n = self.transfer_notice(t, &x, NoticeKind::FileOffered, Level::Normal)?;
        fx.notify(n);
        Ok(())
    }
    fn accept(&self, t: &Db, fx: &mut Fx, x: &Transfer) -> Res<()> {
        let free = self.free_space();
        if free > 0 && x.bytes + (100 << 20) > free { self.end_transfer(t, fx, x, "failed", Some("no space"))?; return self.post_reply(t, fx, x, false, vec![]) }
        db::transfer_state(t, &x.id, "active", None, self.now())?;
        self.post_reply(t, fx, x, true, x.have.clone())?;
        let p = x.peer;
        fx.then(move |n| n.pull_soon(p));
        Ok(())
    }
    /// Asked at most every ten seconds, because it is asked for every file.
    fn free_space(&self) -> u64 {
        let now = self.now();
        let known = self.mem.lock().space.filter(|s| s.1 + 10_000 > now);
        if let Some(s) = known { return s.0 }
        let free = self.host.diagnose().disk_free.max(0) as u64;
        self.mem.lock().space = Some((free, now));
        free
    }
    /// After a start: checksums that were not finished, and files that were on their way.
    pub(crate) fn resume_transfers(&self) {
        let Ok(v) = self.store.read(|c| Ok((db::running(c, None, true)?.iter().any(|x| x.state == "verifying"), db::running(c, None, false)?))) else { return };
        if v.0 { self.hash_soon(); }
        for p in v.1.iter().map(|x| x.peer).collect::<HashSet<Id>>() { self.pull_soon(p); }
    }
    pub(crate) fn pull_if_any(&self, peer: &Id) { if self.store.read(|c| Ok(!db::running(c, Some(peer), false)?.is_empty())).unwrap_or(false) { self.pull_soon(*peer); } }
    pub(crate) fn pull_soon(&self, peer: Id) { if self.mem.lock().pulling.insert(peer) { let n = self.arc(); self.go(async move { n.pull(peer).await; }); } }
    async fn pull(&self, peer: Id) {
        let any = || self.store.read(|c| Ok(!db::running(c, Some(&peer), false)?.is_empty())).unwrap_or(false);
        let mut tries = 0;
        while tries < 3 && any() {
            match self.pull_some(&peer).await { Ok(()) => tries = 0, Err(e) => { log::debug!("transfer waits: {e}"); tries += 1; self.host.event(Event::Changed { what: What::Transfers }); sleep(Duration::from_secs(2 * tries)).await; } }
        }
        self.mem.lock().pulling.remove(&peer);
        self.host.event(Event::Changed { what: What::Transfers });
        if tries == 0 { if any() { self.pull_soon(peer); } self.mem.lock().pulls = 0; } else {
            // A new link starts it at once; without one it is tried now and then.
            let n = { let mut m = self.mem.lock(); m.pulls += 1; m.pulls.min(15) as u64 };
            self.sooner(Timer::Transfers, self.now() + n * MINUTE);
        }
    }
    /// Fetches blocks of all files of one phone, several at a time, over whatever link is best at that moment.
    async fn pull_some(&self, peer: &Id) -> Res<()> {
        let mut link = self.data_link(peer).await.ok_or(Fail::Offline)?;
        let (mut jobs, mut files): (Vec<Job>, VecDeque<Transfer>) = (vec![], VecDeque::new());
        let (mut seen, mut busy, mut down) = (HashSet::new(), 0usize, false);
        let mut run: FuturesUnordered<BoxFuture<'static, Step>> = FuturesUnordered::new();
        loop {
            if let Some(c) = self.conn(peer) { (link, down) = (c, false); } else if !link.is_open() { down = true; }
            while !down && busy < if link.route() == "lan" { 8 } else { 4 } {
                if let Some(j) = jobs.iter_mut().find(|j| !j.todo.is_empty()) {
                    let i = j.todo.pop_front().unwrap();
                    j.flying.insert(i, link.route());
                    run.push(self.fetch(&link, j, i));
                    busy += 1;
                    continue
                }
                if files.is_empty() { files = self.store.read(|c| db::running(c, Some(peer), false))?.into_iter().filter(|x| !seen.contains(&x.id)).collect(); }
                let Some(x) = files.pop_front() else {
                    // Nothing new to ask for: what still crawls over the internet is fetched again over the Wi-Fi.
                    let late = if link.route() == "lan" { jobs.iter_mut().find_map(|j| { let i = *j.flying.iter().find(|f| *f.1 != "lan")?.0; j.flying.insert(i, "lan"); Some((j, i)) }) } else { None };
                    let Some((j, i)) = late else { break };
                    run.push(self.fetch(&link, j, i));
                    busy += 1;
                    continue
                };
                match self.open_job(&link, &x).await {
                    Ok(j) => { seen.insert(x.id); if j.left == 0 { run.push(self.check(&j)); } jobs.push(j); }
                    Err(Fail::Offline | Fail::Timeout) => down = true,
                    Err(e) => { seen.insert(x.id); self.give_up(&x, &e); }
                }
            }
            let Some(s) = run.next().await else { return if down { Err(Fail::Offline) } else { Ok(()) } };
            match s {
                Step::Block { id, index, r } => {
                    busy -= 1;
                    let Some(at) = jobs.iter().position(|j| j.t.id == id && (j.flying.contains_key(&index) || j.todo.contains(&index))) else { continue };       // it came another way
                    if r.is_ok() { jobs[at].flying.remove(&index); jobs[at].todo.retain(|i| *i != index); }
                    match r {
                        Ok(via) => {
                            let x = self.write(|t, fx| { let x = db::have_block(t, &id, index)?; if x.via.as_deref() != Some(via) { db::transfer_via(t, &id, via)?; } self.progress(fx); Ok(x) })?;
                            if x.state != "active" { jobs.remove(at); continue }          // paused or cancelled meanwhile
                            jobs[at].left -= 1;
                            if jobs[at].left == 0 { run.push(self.check(&jobs[at])); }
                        }
                        Err(Fail::Offline | Fail::Timeout) => { if jobs[at].flying.remove(&index).is_some() { jobs[at].todo.push_front(index); } if !link.is_open() { down = true; } else { jobs[at].slow += 1; if jobs[at].slow > 20 { return Err(Fail::Offline) } } }
                        Err(Fail::Input { .. }) if jobs[at].bad < 3 => { jobs[at].bad += 1; if jobs[at].flying.remove(&index).is_some() { jobs[at].todo.push_front(index); } }
                        Err(e) => { let j = jobs.remove(at); self.give_up(&j.t, &e); }
                    }
                }
                Step::End { id, r } => { if let Some(at) = jobs.iter().position(|j| j.t.id == id) { let j = jobs.remove(at); if let Err(e) = r { self.give_up(&j.t, &e); } } }
            }
        }
    }
    fn give_up(&self, x: &Transfer, e: &Fail) {
        log::info!("{}: {e}", x.name);
        let _ = self.write(|t, fx| { let Some(x) = db::transfer(t, &x.id)? else { return Ok(()) }; if matches!(x.state.as_str(), "done" | "cancelled" | "failed") { return Ok(()) } self.end_transfer(t, fx, &x, "failed", Some(&e.to_string()))?; self.post_reply(t, fx, &x, false, vec![]) });
    }
    /// Makes the hidden file, or opens the one from before, and gets the hashes of a large file.
    async fn open_job(&self, link: &Arc<Conn>, x: &Transfer) -> Res<Job> {
        let (y, k) = (x.clone(), x.id);
        let (os, file) = self.blocking(move |n| {
            let os = if y.os_ref.is_empty() || y.os_ref.starts_with(INTO) { n.host.new_file(y.name.clone(), y.mime.clone(), y.os_ref.strip_prefix(INTO).unwrap_or_default().into(), y.folder.clone())? } else { y.os_ref.clone() };
            let f = n.file(&os, true)?;
            Ok((os, f))
        }).await?;
        if os != x.os_ref { self.write(|t, _| Ok(db::transfer_ref(t, &k, &os)?))?; }
        let want = x.blocks() as usize * 32;
        let mut hashes = self.store.read(|c| db::hash_list(c, &k))?;
        if hashes.len() != want {
            hashes = link.block(pb::BlockRequest { transfer_id: k.to_vec(), index: LIST, length: want as u32, ..Default::default() }, self.now()).await?;
            if hashes.len() != want { return Err(denied("list of checksums")) }
            self.write(|t, _| Ok(db::set_blocks(t, &k, &hashes.chunks(32).map(|h| h.to_vec()).collect::<Vec<_>>())?))?;
        }
        let todo: VecDeque<u32> = x.missing().into();
        Ok(Job { t: Transfer { os_ref: os, ..x.clone() }, file, hashes: Arc::new(hashes), left: todo.len(), todo, flying: HashMap::new(), bad: 0, slow: 0 })
    }
    fn fetch(&self, link: &Arc<Conn>, j: &Job, index: u32) -> BoxFuture<'static, Step> {
        let (n, c, f, h, id, len, at) = (self.arc(), link.clone(), j.file.clone(), j.hashes.clone(), j.t.id, j.t.block_len(index), index as u64 * j.t.block as u64);
        async move {
            let get = async {
                let d = c.block(pb::BlockRequest { transfer_id: id.to_vec(), index, length: len, ..Default::default() }, n.now()).await?;
                n.blocking(move |_| { let want = &h[index as usize * 32..][..32]; if d.len() != len as usize || Sha256::digest(&d)[..] != *want { return Err(input("damaged block")) } f.write_all_at(&d, at).map_err(io) }).await?;
                Ok(c.route())
            };
            Step::Block { id, index, r: get.await }
        }.boxed()
    }
    /// The whole file once more, then it becomes visible.
    fn check(&self, j: &Job) -> BoxFuture<'static, Step> {
        let (n, x, f) = (self.arc(), j.t.clone(), j.file.clone());
        async move {
            let id = x.id;
            let r = async {
                n.write(|t, fx| { fx.changed(What::Transfers); Ok(db::transfer_state(t, &id, "verifying", None, n.now())?) })?;
                let (bytes, block, want, os) = (x.bytes, x.block as usize, x.sha256, x.os_ref.clone());
                let done = n.blocking(move |n| {
                    f.sync_all().map_err(io)?;
                    if Some(hashes(&f, bytes, block)?.0) != want { return Err(input("damaged file")) }
                    if x.asked && !n.store.read(|c| Ok(grants::allowed(c, &x.peer, "file.write", n.now())?.is_some()))? { return Err(denied("file.write")) }
                    n.forget_file(&os);
                    drop(f);
                    Ok(n.host.finish_file(os, true)?)
                }).await?;
                n.write(|t, fx| {
                    db::transfer_ref(t, &id, &done)?;
                    db::transfer_state(t, &id, "done", None, n.now())?;
                    let x = db::transfer(t, &id)?.ok_or(missing("transfer"))?;
                    n.post_reply(t, fx, &x, true, full(&x))?;
                    fx.changed(What::Transfers);
                    let g = db::group(t, &x.peer, &x.group.unwrap_or(id))?;
                    if g.len() as u32 >= x.group_files && g.iter().all(|y| y.state == "done") { fx.notify(n.transfer_notice(t, &x, NoticeKind::FileArrived, Level::Normal)?); }
                    Ok(())
                })
            }.await;
            Step::End { id, r }
        }.boxed()
    }
    /// STOP ALL: whatever others were fetching or writing here ends.
    pub(crate) fn stop_serving(&self) {
        let _ = self.write(|t, fx| {
            for x in [true, false].into_iter().map(|s| db::running(t, None, s)).collect::<Result<Vec<_>, _>>()?.into_iter().flatten().filter(|x| x.asked) { self.end_transfer(t, fx, &x, "cancelled", Some("stopped"))?; self.post_reply(t, fx, &x, false, vec![])?; }
            Ok(audit::head(t).map(|_| ())?)
        });
        let mut m = self.mem.lock();
        m.files.clear();
        m.pieces.clear();
    }
}
/// Marks a destination folder until the file itself exists.
const INTO: &str = "into:";
struct Job { t: Transfer, file: Arc<File>, hashes: Arc<Vec<u8>>, todo: VecDeque<u32>, /** asked for, over which route */ flying: HashMap<u32, &'static str>, left: usize, bad: u32, slow: u32 }
enum Step { Block { id: Id, index: u32, r: Res<&'static str> }, End { id: Id, r: Res<()> } }

/// The checksum of a file and of each block.
fn hashes(f: &File, bytes: u64, block: usize) -> Res<([u8; 32], Vec<Vec<u8>>)> {
    let (mut all, mut v, mut buf, mut at) = (Sha256::new(), vec![], vec![0; block.min(bytes as usize)], 0u64);
    while at < bytes {
        let n = (bytes - at).min(block as u64) as usize;
        f.read_exact_at(&mut buf[..n], at).map_err(io)?;
        all.update(&buf[..n]);
        v.push(Sha256::digest(&buf[..n]).to_vec());
        at += n as u64;
    }
    Ok((all.finalize().into(), v))
}

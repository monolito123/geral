//! One SQLCipher file holds everything the phone owns. Functions take a connection, so the caller decides
//! what belongs in one transaction. Each phone app process opens its own file.
pub mod audit;
pub mod circle;
pub mod files;
pub mod grants;
pub mod me;
pub mod misc;
pub mod queue;
pub mod ratchets;
pub mod safety;
pub mod track;

use circle_crypto::CryptoError;
use parking_lot::{Mutex, MutexGuard};
use rusqlite::{Connection, Transaction, TransactionBehavior};
use std::{path::Path, sync::atomic::{AtomicUsize, Ordering}};

pub use rusqlite;
pub type Db = Connection;

#[derive(Debug, thiserror::Error)]
pub enum StoreError {
    #[error("database: {0}")] Sql(#[from] rusqlite::Error),
    #[error(transparent)] Crypto(#[from] CryptoError),
    #[error("not found: {0}")] NotFound(&'static str),
    #[error("damaged: {0}")] Damaged(&'static str),
    #[error("wrong key or not a database")] WrongKey,
    #[error("made by a newer version of the app")] TooNew,
}
pub type Result<T> = std::result::Result<T, StoreError>;

const SCHEMA: &str = include_str!("../../../sql/schema.sql");
const VERSION: i64 = 1;
/// Entry n upgrades version n + 1 to n + 2. Each runs in one transaction.
const MIGRATIONS: &[&str] = &[];

pub struct Store { conn: Mutex<Connection>, /** the thread that is using it */ busy: AtomicUsize }

fn this_thread() -> usize { thread_local!(static HERE: u8 = const { 0 }); HERE.with(|h| h as *const u8 as usize) }
struct Held<'a> { conn: MutexGuard<'a, Connection>, busy: &'a AtomicUsize }
impl Drop for Held<'_> { fn drop(&mut self) { self.busy.store(0, Ordering::Release); } }

impl Store {
    /// `salt` is given only for the small files of iPhone extensions: they keep 32 readable header bytes, or iOS
    /// would kill the app for holding a lock on a file it does not recognise.
    pub fn open(path: &Path, key: &[u8; 32], salt: Option<&[u8; 16]>) -> Result<Self> {
        // SQLCipher prepares itself during the first opening in a process, and a second one at that moment would fail.
        static ONE_AT_A_TIME: Mutex<()> = Mutex::new(());
        let _turn = ONE_AT_A_TIME.lock();
        let new = !path.exists();
        let conn = Connection::open(path)?;
        conn.execute_batch(&format!("PRAGMA key = \"x'{}'\";", hex::encode(key)))?;
        if let Some(s) = salt { conn.execute_batch(&format!("PRAGMA cipher_plaintext_header_size = 32; PRAGMA cipher_salt = \"x'{}'\";", hex::encode(s)))?; }
        if new { conn.execute_batch("PRAGMA auto_vacuum = INCREMENTAL;")?; }
        let readable = conn.query_row("SELECT count(*) FROM sqlite_master", [], |r| r.get::<_, i64>(0));
        if readable.is_err() { return Err(StoreError::WrongKey) }
        conn.query_row("PRAGMA journal_mode = WAL", [], |r| r.get::<_, String>(0))?;
        conn.execute_batch("PRAGMA synchronous = NORMAL; PRAGMA foreign_keys = ON; PRAGMA recursive_triggers = ON; PRAGMA temp_store = MEMORY; PRAGMA trusted_schema = OFF;")?;
        conn.query_row("PRAGMA secure_delete = ON", [], |r| r.get::<_, i64>(0))?;
        conn.busy_timeout(std::time::Duration::from_secs(5))?;
        conn.set_prepared_statement_cache_capacity(128);
        let s = Self { conn: Mutex::new(conn), busy: AtomicUsize::new(0) };
        s.migrate()?;
        Ok(s)
    }

    fn migrate(&self) -> Result<()> {
        let v: i64 = self.read(|c| Ok(c.query_row("PRAGMA user_version", [], |r| r.get(0))?))?;
        match v {
            0 => self.write(|t| Ok(t.execute_batch(SCHEMA)?)),
            v if v > VERSION => Err(StoreError::TooNew),
            v => {
                for (i, step) in MIGRATIONS.iter().enumerate().skip(v as usize - 1) {
                    self.write(|t| Ok(t.execute_batch(&format!("{step}\nPRAGMA user_version = {};", i + 2))?))?;
                }
                Ok(())
            }
        }
    }

    /// A call from inside a transaction would wait for itself for ever. A loud mistake is better than a frozen app.
    fn held(&self) -> Held<'_> {
        assert!(self.busy.load(Ordering::Acquire) != this_thread(), "the database was used inside its own transaction");
        let conn = self.conn.lock();
        self.busy.store(this_thread(), Ordering::Release);
        Held { conn, busy: &self.busy }
    }
    pub fn read<T>(&self, f: impl FnOnce(&Connection) -> Result<T>) -> Result<T> { f(&self.held().conn) }

    /// One transaction. `sync` is for ratchet steps: the new key state must be on the disk before the message
    /// leaves the phone.
    pub fn tx<T, E: From<StoreError>>(&self, sync: bool, f: impl FnOnce(&Transaction) -> std::result::Result<T, E>) -> std::result::Result<T, E> {
        let sql = StoreError::Sql;
        let mut held = self.held();
        let c = &mut held.conn;
        if sync { c.execute_batch("PRAGMA synchronous = FULL;").map_err(sql)?; }
        let r = (|| { let t = c.transaction_with_behavior(TransactionBehavior::Immediate).map_err(sql)?; let r = f(&t)?; t.commit().map_err(sql)?; Ok(r) })();
        if sync { c.execute_batch("PRAGMA synchronous = NORMAL;").map_err(sql)?; }
        r
    }
    pub fn write<T>(&self, f: impl FnOnce(&Transaction) -> Result<T>) -> Result<T> { self.tx(false, f) }
    pub fn write_sync<T>(&self, f: impl FnOnce(&Transaction) -> Result<T>) -> Result<T> { self.tx(true, f) }

    /// Replaces the database key, for example after the hardware key changed.
    pub fn rekey(&self, key: &[u8; 32]) -> Result<()> {
        let held = self.held();
        let c = &held.conn;
        c.query_row("PRAGMA wal_checkpoint(TRUNCATE)", [], |_| Ok(()))?;
        Ok(c.execute_batch(&format!("PRAGMA rekey = \"x'{}'\";", hex::encode(key)))?)
    }
}

pub(crate) fn opt<T>(r: rusqlite::Result<T>) -> Result<Option<T>> {
    match r { Ok(v) => Ok(Some(v)), Err(rusqlite::Error::QueryReturnedNoRows) => Ok(None), Err(e) => Err(e.into()) }
}
pub(crate) fn rows<T, P: rusqlite::Params>(c: &Connection, sql: &str, p: P, f: impl FnMut(&rusqlite::Row) -> rusqlite::Result<T>) -> Result<Vec<T>> {
    Ok(c.prepare_cached(sql)?.query_map(p, f)?.collect::<rusqlite::Result<_>>()?)
}

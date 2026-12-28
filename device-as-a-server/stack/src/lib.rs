//! Proves that the chosen crate versions resolve and link together, SQLCipher included.
uniffi::setup_scaffolding!();
#[uniffi::export]
pub fn sqlcipher_version() -> String {
    let c = rusqlite::Connection::open_in_memory().unwrap();
    c.execute_batch("PRAGMA key = \"x'0101010101010101010101010101010101010101010101010101010101010101'\"").unwrap();
    let v: String = c.query_row("PRAGMA cipher_version", [], |r| r.get(0)).unwrap();
    let s: String = c.query_row("SELECT sqlite_version()", [], |r| r.get(0)).unwrap();
    format!("SQLCipher {v}, SQLite {s}")
}
#[test] fn cipher() { let v = sqlcipher_version(); println!("{v}"); assert!(v.starts_with("SQLCipher 4")); }

/// The schema from the specification, in the SQLCipher build the app would ship.
#[test] fn schema_loads_and_holds() {
    let dir = std::env::temp_dir().join(format!("circle-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let c = rusqlite::Connection::open(dir.join("vault.db")).unwrap();
    c.execute_batch("PRAGMA key = \"x'0101010101010101010101010101010101010101010101010101010101010101'\";
        PRAGMA auto_vacuum = INCREMENTAL; PRAGMA journal_mode = WAL; PRAGMA synchronous = NORMAL; PRAGMA foreign_keys = ON;
        PRAGMA recursive_triggers = ON; PRAGMA secure_delete = ON; PRAGMA temp_store = MEMORY; PRAGMA trusted_schema = OFF;").unwrap();
    c.execute_batch(include_str!("../../sql/schema.sql")).unwrap();
    let n: i64 = c.query_row("SELECT count(*) FROM scope_def", [], |r| r.get(0)).unwrap();
    assert_eq!(n, 25);
    let z = vec![0u8; 32];
    c.execute("INSERT INTO audit_log VALUES (1, 1, NULL, NULL, 'test', '{}', ?1, ?2)", (&z, &vec![1u8; 32])).unwrap();
    for sql in ["UPDATE audit_log SET at = 2", "DELETE FROM audit_log",
                "INSERT INTO audit_log VALUES (3, 1, NULL, NULL, 'gap', '{}', zeroblob(32), zeroblob(32))"] {
        let e = c.execute(sql, []).unwrap_err().to_string(); println!("refused: {sql} -> {e}");
    }
    let ok: String = c.query_row("PRAGMA integrity_check", [], |r| r.get(0)).unwrap(); assert_eq!(ok, "ok");
    let bad: i64 = c.prepare("PRAGMA cipher_integrity_check").unwrap().query_map([], |_| Ok(1i64)).unwrap().count() as i64; assert_eq!(bad, 0);
    std::fs::remove_dir_all(&dir).unwrap();
}

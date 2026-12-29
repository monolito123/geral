//! Several files opened at the same moment, as the app and its extensions do, or a test with many phones.
use circle_store::Store;

#[test]
fn many_files_open_at_once() {
    let dir = tempfile::tempdir().unwrap();
    let start = std::sync::Barrier::new(16);
    std::thread::scope(|s| {
        for t in 0..16 {
            let (dir, start) = (dir.path(), &start);
            s.spawn(move || {
                start.wait();
                for i in 0..6 {
                    let p = dir.join(format!("{t}-{i}.db"));
                    if let Err(e) = Store::open(&p, &[t as u8; 32], None) { panic!("thread {t}, file {i}: {e}") }
                    Store::open(&p, &[t as u8; 32], None).unwrap();
                }
            });
        }
    });
}

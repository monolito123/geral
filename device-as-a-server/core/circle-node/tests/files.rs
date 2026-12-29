//! Browsing another phone's files within the limits of a permission, and transfers that survive whatever happens.
mod phones;
use circle_lab::relay::Relay;
use circle_node::*;
use phones::*;
use std::{sync::atomic::Ordering::Relaxed, time::Duration};

async fn pair(relay: &Relay) -> (TestPhone, TestPhone, Wires) {
    let (ana, ben) = (TestPhone::new("Ana", &[&relay.url]), TestPhone::new("Ben", &[&relay.url]));
    ana.node.create_circle("Family".into(), vec![]).unwrap();
    ben.join(&ana, false).await;
    until("basic rights", || then([(&ana, &ben), (&ben, &ana)].iter().all(|(a, b)| a.node.rights_on(b.device()).unwrap().len() == 3))).await;
    let w = wires(&[&ana, &ben]);
    (ana, ben, w)
}
fn shelf(p: &TestPhone, label: &str, files: &[(&str, &str, usize, &str)]) -> String {
    let dir = format!("{}/disk/{label}", p.cfg.dir);
    std::fs::create_dir_all(&dir).unwrap();
    let f = p.node.add_folder(FolderKind::Photo, dir, label.into()).unwrap();
    let items = files.iter().enumerate().map(|(i, (name, folder, bytes, mime))| FileItem { os_ref: p.file(&format!("{label}/{folder}/{name}"), *bytes, (i as u8).wrapping_add(1)), name: name.to_string(), folder: folder.to_string(), mime: mime.to_string(), bytes: *bytes as i64, modified_ms: 1_000 + i as i64, ..Default::default() }).collect();
    p.node.index_files(f.clone(), items).unwrap();
    p.node.index_done(f.clone(), "7".into(), None).unwrap();
    f
}
async fn may(who: &TestPhone, on: &TestPhone, scope: &str) { until(&format!("{scope} arrives"), || then(who.node.rights_on(on.device()).unwrap().iter().any(|r| r.scope == scope))).await; }
fn all(q: &str) -> FileQuery { FileQuery { text: q.into(), ..Default::default() } }
fn info(p: &TestPhone, name: &str) -> Option<TransferInfo> { p.node.transfers(500).unwrap().into_iter().find(|t| t.name == name) }
async fn finished(p: &TestPhone, name: &str, state: TransferState) -> TransferInfo { within(&format!("{name} {state:?}"), 30, || info(p, name).filter(|t| t.state == state)).await }

#[tokio::test(flavor = "multi_thread")]
async fn browsing_within_a_permission() {
    let relay = Relay::start().await;
    let (ana, ben, _w) = pair(&relay).await;
    let many: Vec<(String, String)> = (0..260).map(|i| (format!("IMG_{i:03}.jpg"), if i % 2 == 0 { "Camera".into() } else { "Trip/Day 1".to_string() })).collect();
    let mut v: Vec<(&str, &str, usize, &str)> = many.iter().map(|(a, b)| (a.as_str(), b.as_str(), 3_000, "image/jpeg")).collect();
    v.push(("film.mp4", "Camera", 3_500_000, "video/mp4"));
    v.push((".secret.jpg", "Camera", 10, "image/jpeg"));
    let photos = shelf(&ana, "Photos", &v);
    shelf(&ana, "Papers", &[("taxes.pdf", "", 5_000, "application/pdf")]);

    // Nothing without a permission, and the attempt is in the log.
    let e = ben.node.browse(ana.device(), FileQuery::default()).await.unwrap_err();
    assert!(matches!(e, Fail::Refused { .. }), "{e:?}");
    assert!(ana.node.audit(0, 5).unwrap().iter().any(|a| a.action == "denied" && a.who == "Ben"));
    ana.grant(&ben, vec![Right { folders: vec![photos.clone()], mb_per_day: 12, ..right("file.read") }]);
    may(&ben, &ana, "file.read").await;

    let top = ben.node.browse(ana.device(), FileQuery::default()).await.unwrap().files;
    assert_eq!(top.iter().map(|f| (f.name.as_str(), f.is_folder)).collect::<Vec<_>>(), [("Photos", true)], "the papers stay invisible");
    let (mut seen, mut page, mut pages) = (vec![], String::new(), 0);
    loop {
        let p = ben.node.browse(ana.device(), FileQuery { folder: top[0].handle.clone(), page: page.clone(), ..Default::default() }).await.unwrap();
        assert!(p.files.iter().all(|f| f.thumb == format!("thumb 160 {}", f.name).into_bytes()));
        seen.extend(p.files.into_iter().map(|f| f.name));
        (page, pages) = (p.next, pages + 1);
        if page.is_empty() { break }
    }
    assert_eq!((seen.len(), pages, seen[0].as_str(), seen[260].as_str()), (261, 2, "film.mp4", "IMG_000.jpg"));
    assert!(ben.node.browse(ana.device(), all("taxes")).await.unwrap().files.is_empty());
    assert_eq!(ben.node.browse(ana.device(), all("trip")).await.unwrap().files.len(), 130, "folders are searched too");
    let film = ben.node.browse(ana.device(), FileQuery { types: vec!["video/".into()], ..Default::default() }).await.unwrap().files.remove(0);

    // Bytes from the middle, a picture, and two seconds of the film.
    let whole = content(3_500_000, 5);
    assert_eq!(ben.node.remote_read(ana.device(), film.handle.clone(), 1_048_000, 1_000).await.unwrap(), whole[1_048_000..1_048_576], "up to the end of a block");
    assert_eq!(ben.node.remote_read(ana.device(), film.handle.clone(), 3_499_990, 1_000).await.unwrap(), whole[3_499_990..]);
    assert!(ben.node.remote_preview(ana.device(), film.handle.clone(), 300, 0, 0).await.unwrap().starts_with(b"thumb 320"));
    let piece = ben.node.remote_preview(ana.device(), film.handle.clone(), 720, 4_000, 900).await.unwrap();
    assert!(piece.starts_with(b"4000 720 900 ") && piece.len() > 200_000);
    // A handle is worth nothing to anybody else, and writing was not allowed.
    let e = ben.node.remote_change(ana.device(), film.handle.clone(), FileChange::Delete).await.unwrap_err();
    assert!(matches!(e, Fail::Refused { ref why } if why.contains("file.write")), "{e:?}");
    let mut forged = hex::decode(&film.handle).unwrap();
    forged[7] ^= 3;
    assert!(ben.node.remote_read(ana.device(), hex::encode(forged), 0, 10).await.is_err());

    // Many files in an hour: the owner hears of it. Then the daily limit ends it.
    let pics = ben.node.browse(ana.device(), all("IMG")).await.unwrap().files;
    for p in pics.iter().take(51) { ben.node.remote_read(ana.device(), p.handle.clone(), 0, 4_000).await.unwrap(); }
    assert_eq!(ana.wait_notice(NoticeKind::BulkCopy).await.who, "Ben");
    let mut n = 0;
    while ben.node.remote_read(ana.device(), film.handle.clone(), 0, 1 << 20).await.is_ok() { n += 1; assert!(n < 20); }
    assert!((10..=11).contains(&n), "{n}");
    let log = ana.node.audit(0, 400).unwrap();
    assert_eq!(log.iter().filter(|a| a.action == "file_read").count(), 52, "one line for each file");

    // Taken back: the next question is refused.
    let g = ana.node.grants().unwrap().into_iter().find(|g| !g.basic).unwrap();
    ana.node.revoke(g.id).unwrap();
    assert!(ben.node.browse(ana.device(), FileQuery::default()).await.is_err());
    assert!(ana.node.audit_intact().unwrap());
}

#[tokio::test(flavor = "multi_thread")]
async fn a_large_file_through_every_interruption() {
    let relay = Relay::start().await;
    let (ana, mut ben, w) = pair(&relay).await;
    let big = 70 * 1_048_576 + 12_345;                                                   // more blocks than an offer lists
    let files = vec![
        OutFile { os_ref: ana.file("big.bin", big, 3), name: "big.bin".into(), mime: String::new(), bytes: big as i64, folder: "Trip/raw".into() },
        OutFile { os_ref: ana.file("empty.txt", 0, 0), name: "empty.txt".into(), mime: "text/plain".into(), bytes: 0, folder: "Trip".into() },
        OutFile { os_ref: ana.file("note.txt", 700, 9), name: "note.txt".into(), mime: "text/plain".into(), bytes: 700, folder: "Trip".into() },
    ];
    let group = ana.node.send_files(ben.device(), files, String::new()).unwrap();
    let n = ben.wait_notice(NoticeKind::FileOffered).await;
    assert_eq!((n.who.as_str(), n.what.as_str(), n.number, &n.reference), ("Ana", "big.bin", 3, &group));
    assert_eq!(ben.node.transfers(9).unwrap().len(), 1, "one question for the whole group");
    ben.node.answer_offer(group.clone(), true).unwrap();
    within("a tenth", 20, || info(&ben, "big.bin").filter(|t| t.done > big as i64 / 10)).await;
    // The connection breaks for a while.
    w.cut.store(true, Relaxed);
    for p in [&ana, &ben] { for s in w.made.lock().iter() { let _ = p.node.rtc_state(s.clone(), RtcState::Interrupted); } }
    tokio::time::sleep(Duration::from_millis(300)).await;
    let half = info(&ben, "big.bin").unwrap().done;
    w.cut.store(false, Relaxed);
    // The app is killed and started again.
    ben.restart();
    assert!(info(&ben, "big.bin").unwrap().done >= half);
    within("a third", 40, || info(&ben, "big.bin").filter(|t| t.done > big as i64 / 3)).await;
    w.slow.store(true, Relaxed);
    // Both come home: the rest takes the short way.
    same_wifi(&[&ana, &ben]).await;
    let t = finished(&ben, "big.bin", TransferState::Done).await;
    assert_eq!(t.via, "lan");
    assert!(std::fs::read(&t.os_ref).unwrap() == content(big, 3) && t.os_ref.ends_with("/in/Trip/raw/big.bin"));
    let t = finished(&ben, "note.txt", TransferState::Done).await;
    assert_eq!(std::fs::read(t.os_ref).unwrap(), content(700, 9));
    assert_eq!(std::fs::read(finished(&ben, "empty.txt", TransferState::Done).await.os_ref).unwrap(), b"");
    assert_eq!(ben.wait_notice(NoticeKind::FileArrived).await.number, 3);
    assert_eq!(ana.wait_notice(NoticeKind::FileSent).await.reference, group);
    assert!(ana.node.transfers(9).unwrap().iter().all(|t| t.state == TransferState::Done && t.done == t.bytes));
}

#[tokio::test(flavor = "multi_thread")]
async fn asking_writing_refusing_and_stopping() {
    let relay = Relay::start().await;
    let (ana, ben, _w) = pair(&relay).await;
    let photos = shelf(&ana, "Photos", &[("a.jpg", "Camera", 2_500_000, "image/jpeg"), ("b.jpg", "Camera", 100, "image/jpeg")]);
    ana.grant(&ben, vec![Right { folders: vec![photos], ..right("file.read") }, right("file.write")]);
    may(&ben, &ana, "file.write").await;
    let top = ben.node.browse(ana.device(), FileQuery::default()).await.unwrap().files.remove(0);
    let pics = ben.node.browse(ana.device(), all("jpg")).await.unwrap().files;

    // A download needs no question on either side.
    ben.node.download(ana.device(), pics[1].handle.clone()).await.unwrap();
    let t = finished(&ben, "a.jpg", TransferState::Done).await;
    assert_eq!(std::fs::read(t.os_ref).unwrap(), content(2_500_000, 1));
    assert!(ben.notice(NoticeKind::FileOffered).is_none());
    // Writing into the shared folder, a new folder, another name, and gone.
    ben.node.send_files(ana.device(), vec![OutFile { os_ref: ben.file("gift.jpg", 5_000, 4), name: "gift.jpg".into(), bytes: 5_000, folder: "From Ben".into(), ..Default::default() }], top.handle.clone()).unwrap();
    let t = finished(&ana, "gift.jpg", TransferState::Done).await;
    assert!(t.os_ref.ends_with("/disk/Photos/From Ben/gift.jpg") && std::fs::read(&t.os_ref).unwrap() == content(5_000, 4));
    ben.node.remote_change(ana.device(), top.handle.clone(), FileChange::NewFolder { name: "New".into() }).await.unwrap();
    assert!(ben.node.remote_change(ana.device(), top.handle.clone(), FileChange::NewFolder { name: "../out".into() }).await.is_err());
    ben.node.remote_change(ana.device(), pics[0].handle.clone(), FileChange::Rename { name: "c.jpg".into() }).await.unwrap();
    assert!(ben.node.remote_change(ana.device(), pics[0].handle.clone(), FileChange::Rename { name: "../c.jpg".into() }).await.is_err());
    assert_eq!(ben.node.browse(ana.device(), all("c.jpg")).await.unwrap().files.len(), 1);
    ben.node.remote_change(ana.device(), pics[0].handle.clone(), FileChange::Delete).await.unwrap();
    assert_eq!(ben.node.browse(ana.device(), all("jpg")).await.unwrap().files.len(), 1);
    let log: Vec<String> = ana.node.audit(0, 50).unwrap().into_iter().map(|a| a.action).collect();
    for a in ["file_list", "file_read", "file_write", "file_mkdir", "file_rename", "file_delete"] { assert!(log.iter().any(|l| l == a), "{a} in {log:?}"); }

    // Refused, and cancelled halfway.
    let send = |name: &str, bytes: usize| ana.node.send_files(ben.device(), vec![OutFile { os_ref: ana.file(name, bytes, 5), name: name.into(), bytes: bytes as i64, ..Default::default() }], String::new()).unwrap();
    let g = send("no.bin", 10);
    until("offer", || ben.notices().into_iter().find(|n| n.reference == g)).await;
    ben.node.answer_offer(g.clone(), false).unwrap();
    assert_eq!(finished(&ana, "no.bin", TransferState::Cancelled).await.error, "refused");
    let g = send("half.bin", 60 << 20);
    until("offer", || ben.notices().into_iter().find(|n| n.reference == g)).await;
    ben.node.answer_offer(g.clone(), true).unwrap();
    let t = within("some of it", 20, || info(&ben, "half.bin").filter(|t| t.done > 0)).await;
    ben.node.pause_transfer(t.id.clone(), true).unwrap();
    tokio::time::sleep(Duration::from_millis(300)).await;
    let (a, _) = (info(&ben, "half.bin").unwrap(), tokio::time::sleep(Duration::from_millis(300)).await);
    assert_eq!((a.state, a.done), (TransferState::Paused, info(&ben, "half.bin").unwrap().done));
    ana.node.cancel_transfer(g).unwrap();
    finished(&ben, "half.bin", TransferState::Cancelled).await;
    until("the piece is thrown away", || then(!std::path::Path::new(&a.os_ref).exists())).await;

    // STOP ALL ends what others are fetching.
    let film = shelf(&ana, "Films", &[("film.mp4", "", 60 << 20, "video/mp4")]);
    ana.grant(&ben, vec![Right { folders: vec![film], ..right("file.read") }]);
    until("the film", || async_find(&ben, &ana)).await;
    let film = ben.node.browse(ana.device(), all("film")).await.unwrap().files.remove(0);
    ben.node.download(ana.device(), film.handle).await.unwrap();
    within("some of the film", 20, || info(&ben, "film.mp4").filter(|t| t.done > 0)).await;
    ana.node.stop_all().unwrap();
    let t = within("the end of the film", 20, || info(&ben, "film.mp4").filter(|t| matches!(t.state, TransferState::Failed | TransferState::Cancelled))).await;
    assert!(t.done < t.bytes);
}
fn async_find(ben: &TestPhone, ana: &TestPhone) -> Option<()> { then(ben.node.rights_on(ana.device()).unwrap().iter().filter(|r| r.scope == "file.read").any(|r| r.folders.len() == 1 && !r.folders[0].ends_with('1'))) }

//! Every test runs on real encrypted files, and most of them close and reopen the file in between.
use circle_crypto::ratchet::Account;
use circle_proto::{ids, location::Point, log, log::Entry, pb, pb::log_body as op, pb::log_body::Op, sign, token::{self, Claims, Limits}, Body, Id};
use circle_store::{audit, circle, files, grants, me, misc, queue, ratchets, safety, track, Store, StoreError};
use ed25519_dalek::SigningKey;
use std::collections::BTreeMap;

const NOW: u64 = 1_798_500_000_000;
const DAY: u64 = 86_400_000;

struct Phone { dir: tempfile::TempDir, key: [u8; 32], db: Store, user: SigningKey, sign: SigningKey, id: Id, uid: Id }
impl Phone {
    fn new() -> Self {
        let (dir, key) = (tempfile::tempdir().unwrap(), ids::random());
        let db = Store::open(&dir.path().join("vault.db"), &key, None).unwrap();
        let (user, sign) = (SigningKey::from_bytes(&ids::random()), SigningKey::from_bytes(&ids::random()));
        let (upk, spk) = (user.verifying_key().to_bytes(), sign.verifying_key().to_bytes());
        let row = me::MeRow { user_id: ids::user_id(&upk), device_id: ids::device_id(&spk), user_pk: upk, user_sk_box: Some(vec![1]), sign_pk: spk, sign_sk_box: vec![2], hw_pk: vec![4; 65], hw_alias: "k".into(), hw_level: "tee".into(), revoke_epoch: 1 };
        db.write(|t| me::create(t, &row, &Account::new(), NOW)).unwrap();
        Self { id: row.device_id, uid: row.user_id, dir, key, db, user, sign }
    }
    fn restart(&mut self) {
        let path = self.dir.path().join("vault.db");
        let spare = Store::open(&self.dir.path().join("spare.db"), &self.key, None).unwrap();
        drop(std::mem::replace(&mut self.db, spare));
        self.db = Store::open(&path, &self.key, None).unwrap();
    }
    fn cert(&self) -> pb::SignedCert { sign::make_cert(&self.user, &self.sign, self.db.read(me::account).unwrap().dh_pk(), &[4; 65], "android", "Phone", 0, NOW) }
}

/// Two phones of two people in one circle, as they are after joining.
fn pair() -> (Phone, Phone, Id) {
    let (a, b) = (Phone::new(), Phone::new());
    let fallback = b.db.write(|t| { let mut k = me::account(t)?; let f = k.new_fallback(); me::save_account(t, &k)?; Ok(f) }).unwrap();
    let mut l = vec![Entry::write(&a.sign, None, NOW, Op::Genesis(op::Genesis { salt: vec![9; 16], name: "Home".into(), cert: Some(a.cert()), display_name: "Ana".into(), relays: vec!["wss://one".into(), "wss://two".into()] }))];
    let (e, s) = log::append(&a.sign, &l, NOW, Op::MemberAdd(op::MemberAdd { cert: Some(b.cert()), display_name: "Bruno".into(), role: 2, fallback_key: fallback, inbox_pk: vec![5; 32] })).unwrap();
    l.push(e);
    for p in [&a, &b] {
        let ch = p.db.write(|t| { let ch = circle::save_state(t, &s, (&p.uid, &p.id), NOW)?; for e in &l { circle::add_entry(t, &s.circle_id, e, NOW)?; } Ok(ch) }).unwrap();
        assert_eq!((ch.new_epoch, ch.joined.len(), ch.new_devices.len(), ch.i_am_out), (true, 2, 1, false));
    }
    let fb = a.db.write(|t| { let mut k = me::account(t)?; let f = k.new_fallback(); me::save_account(t, &k)?; Ok(f) }).unwrap();
    b.db.write(|t| circle::set_endpoint(t, &a.id, "fallback_key", &fb, 0, 0, None)).unwrap();
    (a, b, s.circle_id)
}
fn note(text: &str) -> pb::Envelope { pb::Envelope::new(None, NOW, 3600, Body::Url(pb::UrlPush { url: text.into(), note: String::new() })) }
fn text(e: &pb::Envelope) -> &str { match &e.body { Some(Body::Url(u)) => &u.url, _ => "?" } }

#[test]
fn the_file_is_useless_without_its_key() {
    let p = Phone::new();
    let path = p.dir.path().join("vault.db");
    assert!(matches!(Store::open(&path, &[0; 32], None), Err(StoreError::WrongKey)));
    p.db.write(|t| misc::set(t, "hello", &"needle in the vault")).unwrap();
    p.db.rekey(&[7; 32]).unwrap();
    for f in std::fs::read_dir(p.dir.path()).unwrap() { let b = std::fs::read(f.unwrap().path()).unwrap(); assert!(!b.windows(6).any(|w| w == b"needle") && !b.starts_with(b"SQLite")); }
    drop(p.db);
    assert!(Store::open(&path, &p.key, None).is_err());
    let again = Store::open(&path, &[7; 32], None).unwrap();
    assert_eq!(again.read(|c| misc::get::<String>(c, "hello")).unwrap().unwrap(), "needle in the vault");
    // The files of iPhone extensions keep a readable header, so iOS sees that they are databases.
    let ext = p.dir.path().join("ext.db");
    drop(Store::open(&ext, &[8; 32], Some(&[1; 16])).unwrap());
    assert!(std::fs::read(&ext).unwrap().starts_with(b"SQLite format 3"));
    assert!(Store::open(&ext, &[8; 32], Some(&[1; 16])).is_ok());
}

#[test]
fn a_message_is_sealed_once_and_arrives_once() {
    let (mut a, mut b, _) = pair();
    let env = note("https://example.org");
    a.db.write(|t| queue::push(t, &queue::To::Device(b.id), &env, queue::NORMAL, None, 0, NOW)).unwrap();
    let due = a.db.read(|c| queue::due(c, NOW, 10)).unwrap();
    let f1 = a.db.write_sync(|t| queue::seal(t, &a.id, &due[0], NOW)).unwrap();
    a.restart();                                                                 // killed between sealing and sending
    let due = a.db.read(|c| queue::due(c, NOW, 10)).unwrap();
    assert!(due[0].sealed);
    let f2 = a.db.write_sync(|t| queue::seal(t, &a.id, &due[0], NOW)).unwrap();
    assert_eq!(f1, f2, "a retry sends the same bytes");
    let got = b.db.write_sync(|t| { let (from, e) = ratchets::open(t, 0, &f1, NOW)?; Ok((from, queue::first_time(t, &e.id().unwrap(), &from, NOW)?, e)) }).unwrap();
    assert_eq!((got.0, got.1, text(&got.2)), (a.id, true, "https://example.org"));
    assert!(b.db.write(|t| ratchets::open(t, 0, &f2, NOW)).is_err(), "the second copy does not open again");
    b.restart();
    // Answers, in both directions, across restarts.
    for i in 0..5 {
        let (from, to) = if i % 2 == 0 { (&b, &a) } else { (&a, &b) };
        let f = from.db.write_sync(|t| ratchets::seal(t, 0, &from.id, &to.id, 0, &note(&i.to_string()), NOW + i)).unwrap();
        assert_eq!(text(&to.db.write(|t| ratchets::open(t, 0, &f, NOW + i)).unwrap().1), i.to_string());
    }
    // One relay is not enough, two are; a direct link is.
    assert!(!a.db.write(|t| queue::delivered(t, &due[0].msg_id, "wss://one", 2, NOW)).unwrap());
    assert!(!a.db.write(|t| queue::delivered(t, &due[0].msg_id, "wss://one", 2, NOW)).unwrap());
    assert!(a.db.write(|t| queue::delivered(t, &due[0].msg_id, "wss://two", 2, NOW)).unwrap());
    let id = a.db.write(|t| queue::push(t, &queue::To::Device(b.id), &note("x"), queue::NORMAL, None, 0, NOW)).unwrap();
    assert!(a.db.write(|t| queue::delivered(t, &id, "lan", 2, NOW)).unwrap());
    assert_eq!(a.db.read(queue::waiting).unwrap(), 0);
}

#[test]
fn a_push_that_overtakes_the_mail_does_no_harm() {
    let (a, b, _) = pair();
    let f: Vec<_> = (0..60).map(|i| a.db.write(|t| ratchets::seal(t, 0, &a.id, &b.id, 0, &note(&i.to_string()), NOW)).unwrap()).collect();
    // The push brings the newest message first. Opened for good, it would cost the keys of the oldest ones.
    for _ in 0..2 { assert_eq!(text(&b.db.write(|t| ratchets::peek(t, 0, &f[59], NOW)).unwrap().1), "59"); }
    for (i, f) in f.iter().enumerate() { assert_eq!(text(&b.db.write(|t| ratchets::open(t, 0, f, NOW)).unwrap().1), i.to_string()); }
}

#[test]
fn both_sides_may_start_at_the_same_moment() {
    let (a, b, _) = pair();
    let fa = a.db.write(|t| ratchets::seal(t, 0, &a.id, &b.id, 0, &note("from a"), NOW)).unwrap();
    let fb = b.db.write(|t| ratchets::seal(t, 0, &b.id, &a.id, 0, &note("from b"), NOW)).unwrap();
    assert_eq!(text(&b.db.write(|t| ratchets::open(t, 0, &fa, NOW + 1)).unwrap().1), "from a");
    assert_eq!(text(&a.db.write(|t| ratchets::open(t, 0, &fb, NOW + 1)).unwrap().1), "from b");
    for i in 0..6u64 {
        let f = a.db.write(|t| ratchets::seal(t, 0, &a.id, &b.id, 0, &note("again"), NOW + i)).unwrap();
        assert_eq!(text(&b.db.write(|t| ratchets::open(t, 0, &f, NOW + i)).unwrap().1), "again");
        let f = b.db.write(|t| ratchets::seal(t, 0, &b.id, &a.id, 0, &note("back"), NOW + i)).unwrap();
        assert_eq!(text(&a.db.write(|t| ratchets::open(t, 0, &f, NOW + i)).unwrap().1), "back");
    }
    // A stranger's frame, a frame for another process and a lost session are told apart.
    let mut f = a.db.write(|t| ratchets::seal(t, 0, &a.id, &b.id, 0, &note("x"), NOW)).unwrap();
    assert!(b.db.write(|t| ratchets::open(t, 2, &f, NOW)).is_err());
    b.db.write(|t| ratchets::forget_sessions(t, &a.id, 0)).unwrap();
    assert!(matches!(b.db.write(|t| ratchets::open(t, 0, &f, NOW)), Err(StoreError::NotFound("session"))));
    f.from_dev = vec![9; 16];
    assert!(b.db.write(|t| ratchets::open(t, 0, &f, NOW)).is_err());
}

#[test]
fn broadcasts_reach_only_those_who_got_the_key() {
    let (a, b, k) = pair();
    let g = a.db.write(|t| ratchets::group_key(t, &k, &a.id, 2, NOW)).unwrap();
    assert!(g.fresh && !a.db.write(|t| ratchets::group_key(t, &k, &a.id, 2, NOW + 1000)).unwrap().fresh);
    let f = a.db.write(|t| ratchets::seal_group(t, &k, &a.id, &note("slot"))).unwrap();
    assert!(matches!(b.db.write(|t| ratchets::open(t, 0, &f, NOW)), Err(StoreError::NotFound("broadcast key"))));
    b.db.write(|t| ratchets::add_group_key(t, &k, &a.id, &pb::GroupKey { session_id: g.session.clone(), session_key: g.key, epoch: 2 }, NOW)).unwrap();
    for _ in 0..2 { assert_eq!(text(&b.db.write(|t| ratchets::open(t, 0, &f, NOW)).unwrap().1), "slot"); }
    // After a day, a new epoch or a revocation the key is replaced.
    assert!(a.db.write(|t| ratchets::group_key(t, &k, &a.id, 3, NOW + 2000)).unwrap().fresh);
    assert!(a.db.write(|t| ratchets::group_key(t, &k, &a.id, 3, NOW + 2000 + DAY)).unwrap().fresh);
    a.db.write(|t| ratchets::retire_group(t, &k, NOW)).unwrap();
    assert!(a.db.write(|t| ratchets::group_key(t, &k, &a.id, 3, NOW + 2001 + DAY)).unwrap().fresh);
}

#[test]
fn the_queue_merges_backs_off_and_expires() {
    let (a, b, _) = pair();
    let to = queue::To::Device(b.id);
    let ids: Vec<Id> = ["1", "2", "3"].iter().map(|s| a.db.write(|t| queue::push(t, &to, &note(s), queue::NORMAL, Some("pos"), 0, NOW)).unwrap()).collect();
    let sos = a.db.write(|t| queue::push(t, &to, &note("sos"), queue::SOS, None, 0, NOW)).unwrap();
    let due = a.db.read(|c| queue::due(c, NOW, 10)).unwrap();
    assert_eq!(due.iter().map(|o| o.msg_id).collect::<Vec<_>>(), [sos, ids[2]], "emergencies first, then only the newest position");
    for _ in 0..12 { a.db.write(|t| queue::retry(t, &sos, NOW)).unwrap(); }
    let next = |id: Id| a.db.read(|c| Ok(c.query_row("SELECT next_try_at FROM outbox WHERE msg_id = ?", [id], |r| r.get::<_, i64>(0))?)).unwrap() as u64 - NOW;
    assert_eq!(next(sos), 1_800_000);
    a.db.write(|t| queue::try_all_now(t, NOW + 5)).unwrap();
    assert_eq!(next(sos), 5);
    a.db.write(|t| queue::tidy(t, NOW + 3_700_000)).unwrap();
    assert_eq!(a.db.read(queue::waiting).unwrap(), 0);
    // Frames carried for others are bounded.
    let n = (0..80u8).filter(|i| a.db.write(|t| queue::carry(t, &b.id, &[*i; 100], 1, NOW)).unwrap()).count();
    assert_eq!(n, queue::MAX_CARRIED as usize);
    assert!(a.db.read(|c| queue::carried(c, NOW + DAY)).unwrap().is_empty());
}

#[test]
fn a_changed_audit_log_is_noticed() {
    let mut p = Phone::new();
    for i in 0..20u64 { p.db.write(|t| audit::append(t, NOW + i, Some(&[1; 16]), None, "file.read", serde_json::json!({ "n": i }))).unwrap(); }
    let head = p.db.write(|t| audit::checkpoint(t, &p.sign, &p.id, NOW)).unwrap();
    assert!(audit::head_is_genuine(&head, &p.sign.verifying_key().to_bytes()));
    assert!(!audit::head_is_genuine(&pb::AuditHead { seq: 19, ..head.clone() }, &p.sign.verifying_key().to_bytes()));
    p.restart();
    let anchor = [(head.seq as i64, <[u8; 32]>::try_from(head.hash.as_slice()).unwrap())];
    let check = |p: &Phone| p.db.read(|c| audit::verify(c, &anchor)).unwrap();
    assert_eq!(check(&p), None);
    assert!(p.db.write(|t| Ok(t.execute("UPDATE audit_log SET detail = '{}' WHERE seq = 5", [])?)).is_err());
    assert!(p.db.write(|t| Ok(t.execute("DELETE FROM audit_log WHERE seq = 20", [])?)).is_err());
    // Someone with the key removes the triggers and cuts the end off: the checkpoint on the other phones gives it away.
    p.db.write(|t| Ok(t.execute_batch("DROP TRIGGER audit_no_delete; DROP TRIGGER audit_no_update; DELETE FROM audit_log WHERE seq = 20;")?)).unwrap();
    assert_eq!(check(&p), Some(20));
    p.db.write(|t| Ok(t.execute_batch("UPDATE audit_log SET detail = '{\"n\":99}' WHERE seq = 5;")?)).unwrap();
    assert_eq!(check(&p), Some(5));
}

#[test]
fn a_permission_lives_and_dies_with_the_owners_switches() {
    let (a, b, _) = pair();
    let give = |scope: &str, trusted: bool, ttl_s: u64, limits: Limits| {
        let k = Claims { issuer: a.id, holder: b.id, expires_s: NOW / 1000 + ttl_s, not_before_s: NOW / 1000, grant_id: ids::random(), holder_pk: b.sign.verifying_key().to_bytes(), scopes: BTreeMap::from([(scope.to_string(), limits)]), epoch: 1, trusted };
        let tok = token::issue(&a.sign, &k, None).unwrap();
        a.db.write(|t| grants::add(t, &k, &tok, (!trusted).then_some(1), NOW)).map(|_| (k.grant_id, tok))
    };
    let folder = Limits { folders: vec![vec![1, 2]], lan_only: true, bytes_per_day: Some(5), minutes: Some(9) };
    let (g, tok) = give("file.read", true, 86_400, folder.clone()).unwrap();
    let ok = |s: &str, at| a.db.read(|c| grants::allowed(c, &b.id, s, at)).unwrap();
    assert_eq!(ok("file.read", NOW), None, "switched off by default");
    a.db.write(|t| grants::set_scope(t, "file.read", true, NOW)).unwrap();
    assert_eq!((ok("file.read", NOW), ok("file.read", NOW + 2 * DAY), ok("file.write", NOW)), (Some(folder), None, None));
    assert!(give("screen.view", true, 200 * 86_400, Limits::default()).is_err(), "longer than the scope allows");
    let live = a.db.read(|c| grants::live(c, Some(&b.id), NOW)).unwrap();
    assert_eq!((live.len(), &live[0].token, live[0].trusted), (1, &tok, true));
    assert!(a.db.write(|t| grants::revoke(t, &g, NOW)).unwrap() && !a.db.write(|t| grants::revoke(t, &g, NOW)).unwrap());
    assert!(ok("file.read", NOW).is_none() && a.db.read(|c| grants::is_revoked(c, &g)).unwrap());
    assert!(a.db.read(|c| grants::is_revoked(c, &[3; 16])).unwrap(), "unknown means revoked");
    // Once is once, and a nonce works a single time.
    let (once, _) = give("file.read", false, 600, Limits::default()).unwrap();
    a.db.write(|t| grants::spend(t, &[1; 16], &once, &[1; 16], NOW)).unwrap();
    assert!(a.db.write(|t| grants::spend(t, &[2; 16], &once, &[2; 16], NOW)).is_err());
    let (more, _) = give("ring", true, 600, Limits::default()).unwrap();
    assert!(a.db.write(|t| grants::spend(t, &[1; 16], &more, &[3; 16], NOW)).is_err());
    a.db.write(|t| grants::spend(t, &[4; 16], &more, &[4; 16], NOW)).unwrap();
    // A changed key suspends the sensitive ones and keeps the basic ones.
    give("file.read", true, 600, Limits::default()).unwrap();
    let (gone, holders) = (a.db.write(|t| grants::revoke_user(t, &b.uid, 2, NOW)).unwrap(), a.db.read(|c| grants::holders(c, "ring", NOW)).unwrap());
    assert_eq!((gone.len() >= 1, holders), (true, vec![b.id]));
    a.db.write(|t| me::raise_revoke_epoch(t)).unwrap();
    assert!(a.db.read(|c| grants::live(c, None, NOW)).unwrap().is_empty(), "one number voids everything");
    // The other side keeps its tokens to show them.
    b.db.write(|t| grants::hold(t, &a.id, &token::peek(&tok).unwrap(), &tok)).unwrap();
    assert_eq!(b.db.read(|c| grants::held(c, &a.id, NOW)).unwrap(), [tok]);
    b.db.write(|t| grants::drop_held(t, &a.id, &g)).unwrap();
    assert!(b.db.read(|c| grants::held(c, &a.id, NOW)).unwrap().is_empty());
}

#[test]
fn history_shows_what_is_missing_and_hides_quiet_hours() {
    let (a, b, _) = pair();
    let p = |t: u64| Point { t: NOW + t * 60_000, lat_e7: 1 + t as i32, lon_e7: 2, acc_dm: 50, ..Default::default() };
    for t in 0..100 {
        if t == 40 { a.db.write(|c| track::set_quiet(c, &b.uid, true, NOW + 40 * 60_000)).unwrap(); }
        if t == 60 { a.db.write(|c| track::set_quiet(c, &b.uid, false, NOW + 60 * 60_000)).unwrap(); }
        assert_eq!(a.db.write(|c| track::add_own(c, &a.id, &p(t), Some(50), 1, None, NOW)).unwrap(), t + 1);
    }
    let shown = a.db.read(|c| track::points_for(c, &a.id, &b.uid, 1, 1000, 1000)).unwrap();
    assert_eq!((shown.len(), shown.iter().any(|x| (41..=60).contains(&x.seq))), (80, false), "the pause never leaks out later");
    let store = |r: std::ops::Range<usize>| b.db.write(|c| track::add_batch(c, &a.id, &shown[r], 50, 1, 30, NOW + 100 * 60_000)).unwrap();
    assert_eq!((store(0..10), store(30..40), store(35..40)), (10, 10, 0));
    assert_eq!(b.db.read(|c| track::gaps(c, &a.id, "loc")).unwrap(), [(11, 30)]);
    store(10..30);
    assert_eq!(b.db.read(|c| track::ranges(c, &a.id, "loc")).unwrap(), [(1, 40)]);
    // A live position outside the history replaces the last one and never counts as history.
    let live = Point { seq: 0, ..p(200) };
    b.db.write(|c| track::add_batch(c, &a.id, &[live], 50, 1, 30, NOW + 200 * 60_000)).unwrap();
    assert_eq!(b.db.read(|c| track::latest(c, &a.id)).unwrap().unwrap().t, live.t);
    assert_eq!(b.db.read(|c| track::points(c, &a.id, 0, u64::MAX >> 1)).unwrap().len(), 40);
    // The author's shorter retention applies to what is already there, and numbers are never used twice.
    a.db.write(|c| misc::set_keep_days(c, "location", 7, &a.id)).unwrap();
    a.db.write(|c| misc::purge(c, NOW + 8 * DAY)).unwrap();
    assert!(a.db.read(|c| track::latest(c, &a.id)).unwrap().is_none());
    assert_eq!(a.db.write(|c| track::add_own(c, &a.id, &p(9), None, 1, None, NOW)).unwrap(), 101);
    b.db.write(|c| track::purge_author(c, &a.id, 1000)).unwrap();
    assert!(b.db.read(|c| track::latest(c, &a.id)).unwrap().is_none());
}

#[test]
fn places_agree_whatever_order_they_arrive_in() {
    let (a, b, k) = pair();
    let def = |v: u64, name: &str, deleted| pb::PlaceDef { place_id: vec![7; 16], name: name.into(), icon: "home".into(), radius_m: 100, version: v, deleted, bssid_hashes: vec![vec![v as u8; 32]], wifi_salt: vec![1], ..Default::default() };
    let (x, y) = ([1u8; 16], [2u8; 16]);
    let edits = [(def(1, "Home", false), x), (def(2, "Casa", false), x), (def(2, "Lar", false), y)];
    for e in &edits { a.db.write(|t| track::save_place(t, &k, &e.0, &e.1, NOW)).unwrap(); }
    for e in edits.iter().rev() { b.db.write(|t| track::save_place(t, &k, &e.0, &e.1, NOW)).unwrap(); }
    let get = |p: &Phone| p.db.read(track::places).unwrap();
    assert_eq!((get(&a)[0].name.as_str(), get(&a) == get(&b)), ("Lar", true));
    assert_eq!(a.db.read(|c| track::routers(c, &[7; 16])).unwrap(), [[2; 32]]);
    let w = pb::PlaceWatch { place_id: vec![7; 16], subject: a.uid.to_vec(), watcher: b.uid.to_vec(), on_arrive: true, on_leave: false, off: false };
    a.db.write(|t| track::save_watch(t, &w)).unwrap();
    let who = |arrived| a.db.read(|c| track::watchers(c, &[7; 16], &a.uid, arrived)).unwrap();
    assert_eq!((who(true), who(false)), (vec![b.uid], vec![]));
    a.db.write(|t| track::mute_watch(t, &[7; 16], &a.uid, &b.uid, true)).unwrap();
    assert!(who(true).is_empty(), "the watched person can mute any rule");
    let c = track::Crossing { id: [1; 16], place: [7; 16], device: b.id, arrived: true, at: NOW, source: "wifi".into() };
    assert!(a.db.write(|t| track::add_crossing(t, &c)).unwrap() && !a.db.write(|t| track::add_crossing(t, &c)).unwrap());
    assert_eq!(a.db.read(|d| track::at_place(d, &b.id)).unwrap().unwrap().0.name, "Lar");
    a.db.write(|t| track::save_place(t, &k, &def(3, "", true), &x, NOW)).unwrap();
    assert!(get(&a).is_empty() && a.db.read(|d| track::at_place(d, &b.id)).unwrap().is_none());
}

#[test]
fn files_are_found_and_handles_cannot_be_passed_on() {
    let p = Phone::new();
    let it = |n: u64, name: &str, mime: &str| files::Item { os_id: n.to_string(), name: name.into(), folder: "DCIM/Praia".into(), mime: mime.into(), bytes: n, modified_at: NOW + n, ..Default::default() };
    let root = p.db.write(|t| { let r = files::add_root(t, &p.id, "photo", "external", "Photos")?; files::save_items(t, r, &[it(1, "Férias 2025.jpg", "image/jpeg"), it(2, "clip.mp4", "video/mp4"), it(3, "ferias.png", "image/png")])?; Ok(r) }).unwrap();
    let find = |text: &str, mime: &[&str], after, limit| { let m: Vec<String> = mime.iter().map(|s| s.to_string()).collect(); p.db.read(|c| files::query(c, &files::Query { roots: &[root], text, mime: &m, from: 0, to: 0, after, limit })).unwrap() };
    let names = |v: &[files::Item]| v.iter().map(|i| i.name.clone()).collect::<Vec<_>>();
    assert_eq!(names(&find("ferias", &[], None, 10)), ["ferias.png", "Férias 2025.jpg"], "accents do not matter");
    assert_eq!(find("praia", &["video/"], None, 10).len(), 1);
    assert_eq!(find("\" OR 1", &[], None, 10).len(), 0, "a search text is never a query");
    let first = find("", &[], None, 2);
    let last = first.last().unwrap();
    assert_eq!(names(&find("", &[], Some((last.modified_at as i64, last.id)), 2)), ["Férias 2025.jpg"]);
    let h = p.db.write(|t| files::handle(t, &[1; 16], last.id)).unwrap();
    assert_eq!(p.db.read(|c| files::from_handle(c, &[1; 16], &h)).unwrap().unwrap().id, last.id);
    assert!(p.db.read(|c| files::from_handle(c, &[2; 16], &h)).unwrap().is_none());
    p.db.write(|t| files::keep_only(t, root, &["3".into()])).unwrap();
    assert_eq!(names(&find("", &[], None, 10)), ["ferias.png"]);
}

#[test]
fn a_transfer_remembers_its_blocks() {
    let mut p = Phone::new();
    assert_eq!((files::block_size(10), files::block_size(4 << 30), files::block_size((4 << 30) + 1)), (1 << 20, 1 << 20, 2 << 20));
    for bad in ["", ".hidden", "../x", "a/b", "C:\\x", "a\nb"] { assert!(files::safe_name(bad).is_none(), "{bad:?}"); }
    assert_eq!(files::safe_name(" Férias (1).jpg ").unwrap(), "Férias (1).jpg");
    let bytes = 3 * (1 << 20) + 17;
    let t = files::Transfer { id: [1; 16], peer: [2; 16], sending: false, name: "a".into(), mime: "x/y".into(), bytes, block: 1 << 20, sha256: None, os_ref: "tmp".into(), have: vec![0], done: 0, state: "active".into(), via: None, created: NOW, error: None, group: None, folder: String::new(), group_files: 1, asked: false };
    p.db.write(|c| files::add_transfer(c, &t, &vec![vec![3; 32]; 4])).unwrap();
    for i in [0, 3, 3] { p.db.write(|c| files::have_block(c, &t.id, i)).unwrap(); }
    p.restart();
    let t = p.db.read(|c| files::transfer(c, &[1; 16])).unwrap().unwrap();
    assert_eq!((t.missing(), t.done, t.block_len(3)), (vec![1, 2], (1 << 20) + 17, 17));
    assert!(p.db.write(|c| files::have_block(c, &t.id, 4)).is_err());
}

#[test]
fn emergencies_health_and_cards_keep_the_newest() {
    let (a, b, k) = pair();
    let h = |at, pct| a.db.write(|t| safety::save_health(t, &b.id, &pb::DeviceHealth { battery: pct, net: 6, loc_perm: 2, gps_on: true, os_version: "16".into(), ..Default::default() }, at)).unwrap();
    h(NOW + 5, 50); h(NOW, 90);
    let (got, at) = a.db.read(|c| safety::health(c, &b.id)).unwrap().unwrap();
    assert_eq!((got.battery, got.net, got.loc_perm, at), (50, 6, 2, NOW + 5));
    let sos = |id: u8| a.db.write(|t| safety::open_sos(t, &[id; 16], &b.id, "hold", false, Some(NOW), NOW)).unwrap();
    assert!(sos(1) && !sos(1) && sos(2));
    assert_eq!(a.db.read(safety::open_incidents).unwrap().iter().map(|s| s.id[0]).collect::<Vec<_>>(), [2], "one open emergency per phone");
    let d = |state: &str| a.db.write(|t| safety::delivery(t, &[2; 16], "nostr", &b.id, state, NOW, None, None)).unwrap();
    d("sent"); d("answered"); d("sent");
    assert_eq!(a.db.read(|c| safety::deliveries(c, &[2; 16])).unwrap()[0].state, "answered");
    let card = |v, name: &str| a.db.write(|t| safety::save_ice(t, &b.uid, &pb::IceCard { version: v, full_name: name.into(), sig: vec![0; 64], ..Default::default() }, NOW)).unwrap();
    assert!(card(2, "Bruno") && !card(1, "old") && card(3, ""));
    assert_eq!(a.db.read(|c| safety::ice(c, &b.uid)).unwrap().unwrap().full_name, "");
    let e = safety::Escort { id: [5; 16], circle: k, device: b.id, place: None, lat_e7: Some(1), lon_e7: Some(2), started: NOW, due: NOW + 1000, grace_s: 300, state: "running".into() };
    a.db.write(|t| { safety::save_escort(t, &e)?; safety::escort_state(t, &e.id, "arrived") }).unwrap();
    assert!(a.db.read(safety::running_escorts).unwrap().is_empty());
    a.db.write(|t| misc::protect_packages(t, &["com.bank"], NOW)).unwrap();
    assert!(a.db.write(|t| misc::set_notif_rule(t, "com.bank", Some("mirror"), NOW)).is_err() && a.db.write(|t| misc::set_notif_rule(t, "com.bank", None, NOW)).is_err());
}

#[test]
fn leaving_a_circle_erases_its_data() {
    let (a, b, k) = pair();
    let secret = |issuer: u8, s: u8| b.db.write(|t| circle::add_secret(t, &k, &[1; 32], &[issuer; 16], &[s; 32], NOW)).unwrap();
    secret(9, 9); secret(3, 3); secret(5, 5);
    assert!(b.db.write(|t| circle::choose_secret(t, &k, &[1; 32], &[9; 16])).unwrap());
    assert_eq!(b.db.read(|c| circle::circle(c, &k)).unwrap().secret, [9; 32], "the author's secret wins");
    b.db.write(|t| circle::choose_secret(t, &k, &[1; 32], &[8; 16])).unwrap();
    assert_eq!(b.db.read(|c| circle::circle(c, &k)).unwrap().secret, [3; 32], "otherwise the lowest id");
    b.db.write(|t| track::add_batch(t, &a.id, &[Point { seq: 1, t: NOW, ..Default::default() }], 1, 1, 30, NOW)).unwrap();
    assert_eq!(b.db.read(|c| circle::shared_circles(c, &a.id)).unwrap(), [k]);
    let mut l = b.db.read(|c| circle::entries(c, &k)).unwrap();
    let (e, s) = log::append(&b.sign, &l, NOW, Op::MemberRemove(b.uid.to_vec())).unwrap();
    l.push(e);
    let ch = b.db.write(|t| circle::save_state(t, &s, (&b.uid, &b.id), NOW)).unwrap();
    assert!(ch.i_am_out && b.db.read(circle::circles).unwrap().is_empty());
    b.db.write(|t| circle::forget(t, &k)).unwrap();
    for t in ["circle_log", "member", "peer_device", "location_point", "ratchet_session", "relay"] {
        assert_eq!(b.db.read(|c| Ok(c.query_row(&format!("SELECT count(*) FROM {t}"), [], |r| r.get::<_, u32>(0))?)).unwrap(), 0, "{t}");
    }
    // On the other side the phone counts as gone.
    let ch = a.db.write(|t| circle::save_state(t, &s, (&a.uid, &a.id), NOW)).unwrap();
    assert_eq!((ch.gone_devices, ch.left, ch.new_epoch), (vec![b.id], vec![b.uid], true));
    assert!(a.db.read(|c| circle::peer(c, &b.id)).unwrap().is_none());
}

#[test]
fn relay_keys_change_every_week_and_old_mail_still_opens() {
    let p = Phone::new();
    let k1 = p.db.write(|t| me::relay_key(t, me::Use::Inbox, NOW)).unwrap();
    assert!(!p.db.write(|t| me::rotate_relay_keys(t, NOW + 6 * DAY)).unwrap() && p.db.write(|t| me::rotate_relay_keys(t, NOW + 8 * DAY)).unwrap());
    let keys = p.db.read(me::inbox_keys).unwrap();
    assert_eq!((keys.len(), keys[1].public_key() == k1.public_key()), (2, true));
    p.db.write(|t| me::rotate_relay_keys(t, NOW + 8 * DAY + 9 * DAY + 1)).unwrap();
    assert!(!p.db.read(me::inbox_keys).unwrap().iter().any(|k| k.public_key() == k1.public_key()));
}

//! Clipboard, links, mirrored notifications and text messages; ring, lock, wipe, settings and diagnosis.
mod phones;
use circle_lab::relay::Relay;
use circle_node::*;
use phones::*;

async fn pair(relay: &Relay) -> (TestPhone, TestPhone, Wires) {
    let (ana, ben) = (TestPhone::new("Ana", &[&relay.url]), TestPhone::new("Ben", &[&relay.url]));
    ana.node.create_circle("Family".into(), vec![]).unwrap();
    ben.join(&ana, false).await;
    until("basic rights", || then([(&ana, &ben), (&ben, &ana)].iter().all(|(a, b)| a.node.rights_on(b.device()).unwrap().len() == 3))).await;
    let w = wires(&[&ana, &ben]);
    (ana, ben, w)
}
/// Ana allows Ben these things, and Ben knows it.
async fn allow(ana: &TestPhone, ben: &TestPhone, scopes: &[&str]) {
    ana.grant(ben, scopes.iter().map(|s| right(s)).collect());
    until("rights", || then(scopes.iter().all(|s| ben.node.rights_on(ana.device()).unwrap().iter().any(|r| r.scope == *s)))).await;
}
fn refused<T: std::fmt::Debug>(r: Result<T, Fail>) -> bool { matches!(r, Err(Fail::NotAllowed { .. } | Fail::Refused { .. })) }

#[tokio::test(flavor = "multi_thread")]
async fn clips_and_links() {
    let relay = Relay::start().await;
    let (ana, ben, _w) = pair(&relay).await;
    assert!(refused(ben.node.send_clip(ana.device(), ClipKind::Text, "hello".into()).await), "not allowed yet");
    allow(&ana, &ben, &["clip.push", "url.push"]).await;

    ben.node.send_clip(ana.device(), ClipKind::Text, "Milk, bread, eggs".into()).await.unwrap();
    let n = ana.wait_notice(NoticeKind::ClipArrived).await;
    assert_eq!((n.who.as_str(), n.what.as_str(), n.text.as_str()), ("Ben", "text", "Milk, bread, eggs"));
    let c = ana.node.clips().unwrap();
    assert_eq!((c.len(), c[0].id.as_str(), c[0].text.as_str(), c[0].who.as_str()), (1, n.reference.as_str(), "Milk, bread, eggs", "Ben"));

    // A password shows no text and is gone after a minute.
    ana.forget_events();
    ben.node.send_clip(ana.device(), ClipKind::Secret, "correct horse".into()).await.unwrap();
    let n = ana.wait_notice(NoticeKind::ClipArrived).await;
    assert_eq!((n.what.as_str(), n.text.as_str(), n.number), ("secret", "", 13));
    assert_eq!(ana.node.clips().unwrap().len(), 2);
    pass(&[&ana, &ben], 61_000);
    assert_eq!(ana.node.clips().unwrap().iter().map(|c| c.kind).collect::<Vec<_>>(), vec![ClipKind::Text]);
    // A code in an ordinary text does not show either.
    ana.forget_events();
    ben.node.send_clip(ana.device(), ClipKind::Text, "Your login code is 482 913".into()).await.unwrap();
    assert_eq!(ana.wait_notice(NoticeKind::ClipArrived).await.text, "");

    // Longer than a relay takes: over a direct link, and confirmed.
    let long = "All work and no play. ".repeat(2_000);
    ben.node.send_clip(ana.device(), ClipKind::Text, long.clone()).await.unwrap();
    assert!(ana.node.clips().unwrap().iter().any(|c| c.text == long));
    assert!(ben.node.send_clip(ana.device(), ClipKind::Text, "x".repeat(70_000)).await.is_err());

    // Links: only https, and the domain is named.
    for bad in ["http://example.org", "javascript:alert(1)", "https://user@evil.example/x", "https://a b.example"] { assert!(ben.node.send_link(ana.device(), bad.into(), String::new()).is_err(), "{bad}"); }
    ben.node.send_link(ana.device(), "https://Recipes.example.org/soup?id=5".into(), "Tonight?".into()).unwrap();
    let n = ana.wait_notice(NoticeKind::LinkArrived).await;
    assert_eq!((n.what.as_str(), n.text.as_str(), n.reference.as_str()), ("recipes.example.org", "Tonight?", "https://Recipes.example.org/soup?id=5"));
    // What was in it stays out of the log.
    let log = ana.node.audit(0, 100).unwrap();
    assert!(log.iter().any(|l| l.action == "clip") && log.iter().any(|l| l.action == "link"));
    assert!(!format!("{log:?}").contains("Milk") && !format!("{log:?}").contains("soup") && !format!("{log:?}").contains("482"));
}

#[tokio::test(flavor = "multi_thread")]
async fn one_clipboard_for_the_own_phones() {
    let relay = Relay::start().await;
    let ana = TestPhone::new("Ana", &[&relay.url]);
    ana.node.create_circle("Family".into(), vec![]).unwrap();
    let tab = TestPhone::new("Tablet", &[&relay.url]);
    tab.join(&ana, true).await;
    until("one person, two phones", || then(tab.user() == ana.user() && tab.node.rights_on(ana.device()).unwrap().len() == 3)).await;
    let _w = wires(&[&ana, &tab]);
    allow(&ana, &tab, &["clip.sync"]).await;
    allow(&tab, &ana, &["clip.sync"]).await;
    let paste = |p: &TestPhone| p.events(|e| if let Event::Paste { clip } = e { Some(clip.text.clone()) } else { None });
    ana.node.clipboard("from the phone".into(), false).unwrap();
    until("paste", || then(paste(&tab) == ["from the phone"])).await;
    // The tablet's system reports the change, as it does for every copy. It must not travel back.
    tab.node.clipboard("from the phone".into(), false).unwrap();
    tab.node.clipboard("from the tablet".into(), false).unwrap();
    until("paste back", || then(paste(&ana) == ["from the tablet"])).await;
    // With the app in the background, a notice instead: the system would not let it write.
    tab.node.set_mode(Mode::Service);
    ana.node.clipboard("while you were away".into(), false).unwrap();
    assert_eq!(tab.wait_notice(NoticeKind::ClipArrived).await.text, "while you were away");
    assert_eq!(paste(&tab).len(), 1);
}

#[tokio::test(flavor = "multi_thread")]
async fn notifications_and_messages() {
    let relay = Relay::start().await;
    let (ana, ben, _w) = pair(&relay).await;
    let note = |key: &str, package: &str, title: &str, text: &str| PhoneNote { key: key.into(), package: package.into(), app: "Chat".into(), title: title.into(), text: text.into(), at_ms: ana.node.clock_ms(), actions: vec!["Reply".into()], can_reply: true, ..Default::default() };
    allow(&ana, &ben, &["notif.read"]).await;
    assert!(!ana.node.may_mirror("com.examplebank.app".into()));
    assert!(ana.node.set_mirror_rule("com.examplebank.app".into(), MirrorRule::Full).is_err());
    assert!(ana.node.mirror_rules().unwrap().iter().all(|r| r.rule == MirrorRule::Off), "nothing is mirrored at first");
    ana.node.phone_notification(note("k0", "org.chat", "Mia", "never seen")).unwrap();
    ana.node.set_mirror_rule("org.chat".into(), MirrorRule::Full).unwrap();
    ana.node.set_mirror_rule("org.mail".into(), MirrorRule::TitleOnly).unwrap();
    ana.node.phone_notification(note("k1", "org.chat", "Mia", "See you at six")).unwrap();
    ana.node.phone_notification(note("k2", "org.mail", "Invoice", "very private")).unwrap();
    ana.node.phone_notification(note("k3", "org.chat", "Shop", "Your code is 123456")).unwrap();
    ana.node.phone_notification(PhoneNote { ongoing: true, ..note("k4", "org.chat", "Call", "ongoing") }).unwrap();
    let seen = |p: &TestPhone| p.events(|e| if let Event::Mirror { notif } = e { Some(notif.clone()) } else { None });
    until("three notifications", || then(seen(&ben).len() == 3)).await;
    let mut all: Vec<(String, String)> = seen(&ben).into_iter().map(|n| (n.title, n.text)).collect();
    all.sort();
    assert_eq!(all, [("Invoice", ""), ("Mia", "See you at six"), ("Shop", "••••••")].map(|(a, b)| (a.to_string(), b.to_string())));
    let mia = seen(&ben).into_iter().find(|n| n.title == "Mia").unwrap();
    assert_eq!((mia.phone.as_str(), mia.can_reply, mia.device), ("Ana's phone", true, ana.device()));
    assert_ne!(mia.key, "k1", "the phone's own key stays there");

    // Answering needs its own permission.
    assert!(refused(ben.node.act_on_notification(ana.device(), mia.key.clone(), 0, "On my way".into(), false)));
    allow(&ana, &ben, &["notif.reply"]).await;
    ben.node.act_on_notification(ana.device(), mia.key.clone(), 0, "On my way".into(), false).unwrap();
    until("the answer", || then(*ana.os.actions.lock() == [("k1".to_string(), 0, "On my way".to_string(), false)])).await;
    ana.node.phone_notification_gone("k1".into()).unwrap();
    until("it disappears", || seen(&ben).into_iter().find(|n| n.removed && n.key == mia.key)).await;
    assert!(!format!("{:?}", ana.node.audit(0, 100).unwrap()).contains("On my way"));

    // Text messages.
    assert!(refused(ben.node.read_sms(ana.device(), 0).await));
    allow(&ana, &ben, &["sms.read", "sms.send"]).await;
    let page = ben.node.read_sms(ana.device(), 5_000_000).await.unwrap();
    assert_eq!((page.len(), page[0].body.as_str(), page[0].at_ms), (50, "message 1", 4_999_000));
    ben.node.send_sms(ana.device(), "+49 170 1234567".into(), "Late, sorry".into(), 0).await.unwrap();
    assert_eq!(*ana.os.sent_sms.lock(), [("+49 170 1234567".to_string(), "Late, sorry".to_string())]);
    assert!(ben.node.send_sms(ana.device(), "0900 123456".into(), "x".into(), 0).await.is_err(), "premium numbers");
    for _ in 0..19 { ben.node.send_sms(ana.device(), "+49 170 1234567".into(), "again".into(), 0).await.unwrap(); }
    assert!(refused(ben.node.send_sms(ana.device(), "+49 170 1234567".into(), "one too many".into(), 0).await));
    assert_eq!(ana.os.sent_sms.lock().len(), 20);

    // Switched off: silence, at once.
    ana.node.set_scope("notif.read".into(), false).unwrap();
    let n = seen(&ben).len();
    ana.node.phone_notification(note("k9", "org.chat", "Mia", "nobody else reads this")).unwrap();
    tokio::time::sleep(std::time::Duration::from_millis(400)).await;
    assert_eq!(seen(&ben).len(), n);
}

#[tokio::test(flavor = "multi_thread")]
async fn ring_lock_settings_and_condition() {
    let relay = Relay::start().await;
    let (ana, ben, _w) = pair(&relay).await;
    let rings = |on: bool| ana.events(|e| if let Event::Ring { on: o, seconds, by, .. } = e { (*o == on).then(|| (*seconds, by.clone())) } else { None });
    // Ringing is one of the three things everybody in a circle may do.
    ben.node.ring(ana.device(), true, true).unwrap();
    until("ringing", || then(rings(true) == [(300, "Ben".to_string())])).await;
    assert_eq!(ana.wait_notice(NoticeKind::Rang).await.level, Level::Critical);
    ben.node.ring(ana.device(), false, false).unwrap();
    until("silence", || then(rings(false).len() == 1)).await;
    for i in 2..=6 { ben.node.ring(ana.device(), true, false).unwrap(); until("again", || then(rings(true).len() == i)).await; }
    ben.node.ring(ana.device(), true, false).unwrap();
    until("the seventh is refused", || ana.node.audit(0, 50).unwrap().into_iter().find(|l| l.action == "denied")).await;
    assert_eq!(rings(true).len(), 6);

    assert!(refused(ben.node.lock(ana.device(), "x".into())));
    allow(&ana, &ben, &["lock", "settings.assist", "app.list"]).await;
    ben.node.lock(ana.device(), "Please call +49 170 1234567".into()).unwrap();
    let l = ana.wait_event("lock", |e| if let Event::Lock { message, by } = e { Some((message.clone(), by.clone())) } else { None }).await;
    assert_eq!(l, ("Please call +49 170 1234567".to_string(), "Ben".to_string()));

    assert_eq!(ben.node.change_setting(ana.device(), Setting::Volume, 80).await.unwrap(), Outcome::Done);
    assert_eq!(ben.node.change_setting(ana.device(), Setting::Wifi, 0).await.unwrap(), Outcome::PanelShown);
    assert_eq!(*ana.os.settings.lock(), [(Setting::Volume, 80), (Setting::Wifi, 0)]);
    let n = ana.notices().into_iter().find(|n| n.kind == NoticeKind::SettingChanged).unwrap();
    assert_eq!((n.who.as_str(), n.what.as_str(), n.number), ("Ben", "volume", 80));

    assert!(refused(ben.node.diagnose(ana.device()).await));
    allow(&ana, &ben, &["diag.read"]).await;
    let d = ben.node.diagnose(ana.device()).await.unwrap();
    assert_eq!((d.phone.model.as_str(), d.phone.disk_free, d.phone.uptime_h), ("Test", 5 << 30, 7));
    assert_eq!(ben.node.remote_apps(ana.device()).await.unwrap().len(), 300);
}

/// An iPhone tells neither its free storage nor how long it has been running.
#[tokio::test(flavor = "multi_thread")]
async fn an_iphone_tells_less() {
    let relay = Relay::start().await;
    let ana = TestPhone::with("Ana", &[&relay.url], |c| c.platform = "ios".into());
    let ben = TestPhone::new("Ben", &[&relay.url]);
    ana.node.create_circle("Family".into(), vec![]).unwrap();
    ben.join(&ana, false).await;
    until("basic rights", || then(ben.node.rights_on(ana.device()).unwrap().len() == 3)).await;
    allow(&ana, &ben, &["diag.read"]).await;
    let d = ben.node.diagnose(ana.device()).await.unwrap();
    assert_eq!((d.phone.disk_free, d.phone.disk_total, d.phone.uptime_h, d.phone.model.as_str()), (0, 0, 0, "Test"));
}

#[tokio::test(flavor = "multi_thread")]
async fn a_lost_phone_is_wiped() {
    let relay = Relay::start().await;
    let (mut ana, ben, _w) = pair(&relay).await;
    let cleo = TestPhone::new("Cleo", &[&relay.url]);
    cleo.join(&ana, false).await;
    until("all three", || then([&ana, &ben, &cleo].iter().all(|p| p.people().len() == 3))).await;
    assert!(ben.node.prepare_wipe(ana.device()).is_err(), "not allowed yet");
    allow(&ana, &ben, &["vault.wipe"]).await;
    let old = ben.node.prepare_wipe(ana.device()).unwrap();
    assert!(ben.node.wipe(old.clone(), cleo.co_sign(&old.to_sign)).is_err(), "only with this phone's own hardware key");
    // The phone is off when the order goes out, and comes back three days later.
    ana.node.close();
    let sig = ben.co_sign(&old.to_sign);
    ben.node.wipe(old, sig).unwrap();
    pass(&[&ben, &cleo], 3 * 86_400_000);
    ana.node.skip(3 * 86_400_000);
    ana.restart();
    assert_eq!(ana.wait_notice(NoticeKind::WipeAsked).await.who, "Ben");
    ana.wait_event("wipe", |e| matches!(e, Event::Wipe).then_some(())).await;
    until("the circle knows", || then([&ben, &cleo].iter().all(|p| p.people().len() == 2 || p.circle().people.iter().all(|x| x.name != "Ana" || x.phones.is_empty())))).await;
}

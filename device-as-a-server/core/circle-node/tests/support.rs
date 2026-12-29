//! Help from someone who is in no circle: twelve digits or a QR code, once, and nothing stays.
mod phones;
use circle_lab::relay::Relay;
use circle_node::*;
use phones::*;

/// Ana lives in a circle with Ben and needs help. Dan has the app and nothing else.
async fn three(relay: &Relay) -> (TestPhone, TestPhone, TestPhone, Wires) {
    let (ana, ben, dan) = (TestPhone::new("Ana", &[&relay.url]), TestPhone::new("Ben", &[&relay.url]), TestPhone::new("Dan", &[&relay.url]));
    ana.node.create_circle("Family".into(), vec![]).unwrap();
    ben.join(&ana, false).await;
    let w = wires(&[&ana, &ben, &dan]);
    (ana, ben, dan, w)
}
async fn ask(p: &TestPhone, session: &str) -> Ask { p.wait_event("question", |e| if let Event::Ask { ask } = e { (ask.session == session).then(|| ask.clone()) } else { None }).await }
async fn started(p: &TestPhone, id: &str) -> Vec<String> { p.wait_event("start", |e| if let Event::SessionStart { session, scopes, .. } = e { (session == id).then(|| scopes.clone()) } else { None }).await }
async fn stopped(p: &TestPhone, id: &str) -> String { p.wait_event("stop", |e| if let Event::SessionStop { session, reason } = e { (session == id).then(|| reason.clone()) } else { None }).await }
fn wrong(digits: &str) -> String { let d: String = digits.chars().filter(|c| c.is_ascii_digit()).collect(); let last = (d[6..].parse::<u32>().unwrap() + 1) % 1_000_000; format!("{}{last:06}", &d[..6]) }

#[tokio::test(flavor = "multi_thread")]
async fn twelve_digits() {
    let relay = Relay::start().await;
    let (ana, ben, dan, _w) = three(&relay).await;
    let c = ana.node.open_support(false).unwrap();
    assert_eq!((c.digits.len(), c.control, ana.node.support_code()), (14, false, Some(c.clone())));
    // A wrong ending is noticed, and costs one of three tries.
    assert!(matches!(dan.node.help_with_code(wrong(&c.digits), String::new()).await, Err(Fail::Refused { why }) if why == "code"));
    assert!(ana.events(|e| matches!(e, Event::Ask { .. }).then_some(())).is_empty());

    let s = dan.node.help_with_code(c.digits.replace(' ', "-"), "I can fix that".into()).await.unwrap();
    let a = ask(&ana, &s).await;
    assert_eq!((a.who.as_str(), a.verified, a.guest, a.standing, a.reason.as_str()), ("Dan", false, true, false, "I can fix that"));
    assert_eq!(a.scopes, ["annotate", "screen.view", "voice.call"], "touching was not offered");
    assert_eq!(ana.node.support_code(), None, "the code is used up");
    assert!(tokio::time::timeout(std::time::Duration::from_secs(2), ben.node.help_with_code(c.digits.clone(), String::new())).await.is_err(), "nobody else gets in");

    // Although none of this is switched on for the family, the owner's tap is enough. The picture goes through a relay.
    ana.node.answer_session(s.clone(), true, 15).unwrap();
    assert_eq!(started(&ana, &s).await, a.scopes);
    started(&dan, &s).await;
    assert!(dan.events(|e| matches!(e, Event::NeedCode { .. }).then_some(())).is_empty());
    let relayed = |p: &TestPhone| p.events(|e| match e { Event::Rtc { step: Rtc::Offer { relay_only, .. } | Rtc::Answer { relay_only, .. }, .. } => Some(*relay_only), _ => None });
    assert!(relayed(&ana).iter().chain(&relayed(&dan)).all(|r| *r) && !relayed(&ana).is_empty());
    assert!(ana.node.sessions().unwrap()[0].guest);
    dan.node.send_stroke(s.clone(), Stroke { shape: Shape::TapHere, xy: vec![100, 200], color: 0, lives_ms: 3000, frame_id: 1, clear: false }).unwrap();
    ana.wait_event("mark", |e| matches!(e, Event::Draw { .. }).then_some(())).await;
    assert!(dan.node.send_input(s.clone(), Input::Nav { key: 1 }).is_err());

    // It ends, and nothing stays but the entry in the log.
    ana.node.end_session(s.clone()).unwrap();
    assert_eq!(stopped(&dan, &s).await, "owner_stop");
    let again = dan.node.request_session(ana.device(), vec!["screen.view".into()], "once more".into()).unwrap();
    assert_eq!(stopped(&dan, &again).await, "guest");
    pass(&[&ana, &dan], 130_000);
    until("Dan forgets Ana", || dan.node.request_session(ana.device(), vec!["screen.view".into()], String::new()).is_err().then_some(())).await;
    let past = ana.node.past_sessions(10).unwrap();
    assert_eq!((past.len(), past[0].who.as_str(), past[0].reason.as_str()), (1, "Dan", "owner_stop"));
    let log = ana.node.audit(0, 50).unwrap();
    assert!(log.iter().any(|l| l.action == "support_joined" && l.who == "Dan"));
    assert_eq!(ana.people(), ["Ana", "Ben"]);
    assert!(ana.node.audit_intact().unwrap());
}

#[tokio::test(flavor = "multi_thread")]
async fn a_scanned_code_with_control() {
    let relay = Relay::start().await;
    let (ana, _ben, dan, _w) = three(&relay).await;
    let c = ana.node.open_support(true).unwrap();
    let s = dan.node.help_with_code(c.link.clone(), String::new()).await.unwrap();
    assert!(ask(&ana, &s).await.scopes.contains(&"screen.control".to_string()));
    ana.node.answer_session(s.clone(), true, 0).unwrap();
    started(&dan, &s).await;
    dan.node.send_input(s.clone(), Input::Text { text: "wlan0".into() }).unwrap();
    ana.wait_event("typing", |e| matches!(e, Event::Input { input: Input::Text { text }, .. } if text == "wlan0").then_some(())).await;
    // STOP ALL also ends this, and closes a code that is still shown.
    let c2 = ana.node.open_support(false).unwrap();
    ana.node.stop_all().unwrap();
    assert_eq!(stopped(&dan, &s).await, "kill_all");
    assert_eq!(ana.node.support_code(), None);
    pass(&[&ana, &dan], 11 * 60_000);
    assert!(matches!(dan.node.help_with_code(c2.link, String::new()).await, Err(Fail::Refused { why }) if why == "expired"));
    assert!(matches!(dan.node.help_with_code("1234".into(), String::new()).await, Err(Fail::Input { .. })));
}

#[tokio::test(flavor = "multi_thread")]
async fn guessing_closes_the_code() {
    let relay = Relay::start().await;
    let (ana, _ben, dan, _w) = three(&relay).await;
    let c = ana.node.open_support(false).unwrap();
    for _ in 0..3 { assert!(matches!(dan.node.help_with_code(wrong(&c.digits), String::new()).await, Err(Fail::Refused { .. }))); }
    ana.wait_notice(NoticeKind::WrongCode).await;
    assert_eq!(ana.node.support_code(), None);
    // Even the right digits are worth nothing now. (The attempt itself gives up after half a minute.)
    let late = tokio::time::timeout(std::time::Duration::from_secs(3), dan.node.help_with_code(c.digits, String::new())).await;
    assert!(late.is_err());
    assert!(ana.events(|e| matches!(e, Event::Ask { .. }).then_some(())).is_empty());
}

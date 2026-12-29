//! Permissions and sessions: what is off stays off, what is allowed works, and the owner can end everything.
mod phones;
use circle_lab::relay::Relay;
use circle_node::*;
use phones::*;
use std::sync::atomic::Ordering::Relaxed;

async fn pair(relay: &Relay) -> (TestPhone, TestPhone, Wires) {
    let (ana, ben) = (TestPhone::new("Ana", &[&relay.url]), TestPhone::new("Ben", &[&relay.url]));
    ana.node.create_circle("Family".into(), vec![]).unwrap();
    ben.join(&ana, false).await;
    until("basic rights", || then([(&ana, &ben), (&ben, &ana)].iter().all(|(a, b)| a.node.rights_on(b.device()).unwrap().len() == 3))).await;
    let w = wires(&[&ana, &ben]);
    (ana, ben, w)
}
fn s(v: &[&str]) -> Vec<String> { v.iter().map(|x| x.to_string()).collect() }
async fn asked(p: &TestPhone, session: &str) -> Ask { p.wait_event("question", |e| if let Event::Ask { ask } = e { (ask.session == session).then(|| ask.clone()) } else { None }).await }
async fn started(p: &TestPhone, id: &str) -> (bool, Vec<Media>, Vec<String>) { p.wait_event("start", |e| if let Event::SessionStart { session, viewed, media, scopes, .. } = e { (session == id).then(|| (*viewed, media.clone(), scopes.clone())) } else { None }).await }
async fn stopped(p: &TestPhone, id: &str) -> String { p.wait_event("stop", |e| if let Event::SessionStop { session, reason } = e { (session == id).then(|| reason.clone()) } else { None }).await }

#[tokio::test(flavor = "multi_thread")]
async fn help_with_a_code_and_stop_all() {
    let relay = Relay::start().await;
    let (ana, ben, _w) = pair(&relay).await;
    // Switched off: refused without a question.
    let x = ben.node.request_session(ana.device(), s(&["screen.view", "annotate"]), "Let me look".into()).unwrap();
    assert_eq!(stopped(&ben, &x).await, "off");
    assert_eq!(ben.wait_notice(NoticeKind::SessionRefused).await.who, "Ana");
    assert!(ana.events(|e| matches!(e, Event::Ask { .. }).then_some(())).is_empty());
    for x in ["screen.view", "screen.control", "annotate"] { ana.node.set_scope(x.into(), true).unwrap(); }

    let x = ben.node.request_session(ana.device(), s(&["screen.view", "annotate"]), "Let me look".into()).unwrap();
    let ask = asked(&ana, &x).await;
    assert_eq!((ask.who.as_str(), ask.reason.as_str(), ask.standing, ask.guest), ("Ben", "Let me look", false, false));
    ana.node.answer_session(x.clone(), false, 0).unwrap();
    assert_eq!(stopped(&ben, &x).await, "no");

    // Allowed: the owner reads a code. Two wrong ones are forgiven.
    let x = ben.node.request_session(ana.device(), s(&["screen.view", "annotate"]), String::new()).unwrap();
    asked(&ana, &x).await;
    ana.node.answer_session(x.clone(), true, 20).unwrap();
    let code = ana.wait_event("code", |e| if let Event::ShowCode { code, session } = e { (*session == x).then(|| code.clone()) } else { None }).await;
    let asked_for = |n: usize| { let (b, x) = (&ben, x.clone()); async move { until("code wanted", || then(b.events(|e| if let Event::NeedCode { session } = e { (*session == x).then_some(()) } else { None }).len() == n)).await } };
    asked_for(1).await;
    let wrong = if code == "123456" { "654321" } else { "123456" };
    for i in 2..=3 { ben.node.enter_code(x.clone(), wrong.into()).unwrap(); asked_for(i).await; }
    assert!(ana.events(|e| matches!(e, Event::SessionStart { .. }).then_some(())).is_empty());
    ben.node.enter_code(x.clone(), format!("{} {}", &code[..3], &code[3..])).unwrap();
    assert_eq!(started(&ana, &x).await, (true, vec![Media::Screen], s(&["annotate", "screen.view"])));
    assert_eq!(started(&ben, &x).await.0, false);
    assert_eq!(ana.wait_notice(NoticeKind::FirstUse).await.what, "screen.view");

    // Drawing is allowed, touching is not.
    ben.node.send_stroke(x.clone(), Stroke { shape: Shape::Arrow, xy: vec![1, 2, 70_000, 4], color: 0xff0000, lives_ms: 10, frame_id: 3, clear: false }).unwrap();
    let st = ana.wait_event("arrow", |e| if let Event::Draw { stroke, .. } = e { Some(stroke.clone()) } else { None }).await;
    assert_eq!((st.shape, st.xy, st.lives_ms), (Shape::Arrow, vec![1, 2, 65_535, 4], 500));
    assert!(ben.node.send_input(x.clone(), Input::Nav { key: 1 }).is_err());
    assert!(ana.node.send_input(x.clone(), Input::Nav { key: 1 }).is_err(), "only the helper sends input");

    // One tap ends everything, even without a network.
    ana.node.network(Net::Offline, false, None);
    ana.node.stop_all().unwrap();
    assert!(ana.node.sessions().unwrap().is_empty());
    assert_eq!(stopped(&ana, &x).await, "kill_all");
    assert_eq!(stopped(&ben, &x).await, "kill_all");
    ana.node.network(Net::Mobile4g, false, None);
    let p = &ana.node.past_sessions(5).unwrap()[0];
    assert_eq!((p.who.as_str(), p.viewed, p.via.as_str(), p.reason.as_str()), ("Ben", true, "p2p", "kill_all"));
    let log: Vec<String> = ana.node.audit(0, 50).unwrap().into_iter().map(|a| a.action).rev().collect();
    for a in ["scope_on", "session_request", "session_refused", "allowed_once", "wrong_code", "session_open", "session_end", "stop_all"] { assert!(log.iter().any(|l| l == a), "{a} in {log:?}"); }
    assert!(ana.node.audit_intact().unwrap());
    // The basic rights of the circle come back by themselves.
    until("new basic rights", || then(ana.node.grants().unwrap().len() == 1 && ben.node.rights_on(ana.device()).unwrap().len() == 3)).await;
}

#[tokio::test(flavor = "multi_thread")]
async fn three_wrong_codes_and_no_answer() {
    let relay = Relay::start().await;
    let (ana, ben, _w) = pair(&relay).await;
    ana.node.set_scope("file.read".into(), true).unwrap();
    let x = ben.node.request_session(ana.device(), s(&["file.read"]), String::new()).unwrap();
    asked(&ana, &x).await;
    ana.node.answer_session(x.clone(), true, 20).unwrap();
    let code = ana.wait_event("code", |e| if let Event::ShowCode { code, .. } = e { Some(code.clone()) } else { None }).await;
    for i in 1..=3 {
        until("code wanted", || then(ben.events(|e| matches!(e, Event::NeedCode { .. }).then_some(())).len() == i)).await;
        ben.node.enter_code(x.clone(), if code == "000000" { "111111" } else { "000000" }.into()).unwrap();
    }
    assert_eq!(ana.wait_notice(NoticeKind::WrongCode).await.who, "Ben");
    assert_eq!(stopped(&ben, &x).await, "error");
    assert!(ben.node.enter_code(x, code).is_err());
    // Nobody at the other phone.
    let x = ben.node.request_session(ana.device(), s(&["file.read"]), String::new()).unwrap();
    asked(&ana, &x).await;
    assert_eq!(ana.node.pending_asks().len(), 1);
    pass(&[&ana, &ben], 61_000);
    assert_eq!(stopped(&ben, &x).await, "no_answer");
    until("the question is gone", || then(ana.node.pending_asks().is_empty())).await;
}

#[tokio::test(flavor = "multi_thread")]
async fn standing_permission_control_and_revocation() {
    let relay = Relay::start().await;
    let (ana, ben, w) = pair(&relay).await;
    // Sensitive rights need the owner's hardware key.
    for x in ["screen.view", "screen.control"] { ana.node.set_scope(x.into(), true).unwrap(); }
    let rights = vec![right("screen.view"), right("screen.control")];
    assert!(ana.node.prepare_grant(vec![ben.device()], vec![right("cam.view")], 30).is_err(), "switched off");
    let d = ana.node.prepare_grant(vec![ben.device()], rights.clone(), 90).unwrap();
    assert_eq!(d.to_sign.len(), 1);
    assert!(ana.node.finish_grant(d.id, vec![ben.co_sign(&d.to_sign[0])]).is_err(), "signed by another phone");
    ana.grant(&ben, rights);
    assert_eq!(ben.wait_notice(NoticeKind::AccessGranted).await.what, "screen.control screen.view");
    assert_eq!(ben.node.rights_on(ana.device()).unwrap().len(), 5);

    // Every session still needs a tap, but no code.
    let x = ben.node.request_session(ana.device(), s(&["screen.control", "screen.view"]), String::new()).unwrap();
    assert!(asked(&ana, &x).await.standing);
    ana.node.answer_session(x.clone(), true, 0).unwrap();
    assert!(started(&ana, &x).await.0 && !started(&ben, &x).await.0);
    let f = |x, y| vec![Finger { id: 0, x, y }];
    for i in 0..50 { ben.node.send_input(x.clone(), Input::Touch { phase: if i == 0 { Phase::Down } else if i == 49 { Phase::Up } else { Phase::Move }, fingers: f(i, 2 * i), frame_id: 9 }).unwrap(); }
    ben.node.send_input(x.clone(), Input::Text { text: "Grüße".into() }).unwrap();
    let got = until("all input", || { let v = ana.events(|e| if let Event::Input { seq, input, .. } = e { Some((*seq, input.clone())) } else { None }); (v.len() == 51).then_some(v) }).await;
    assert!(got.windows(2).all(|w| w[0].0 < w[1].0) && got[50].1 == Input::Text { text: "Grüße".into() });

    // The link breaks and comes back within half a minute: the session goes on.
    ana.node.rtc_state(x.clone(), RtcState::Interrupted).unwrap();
    ben.node.rtc_state(x.clone(), RtcState::Interrupted).unwrap();
    tokio::time::sleep(std::time::Duration::from_millis(500)).await;
    pass(&[&ana, &ben], 31_000);
    ben.node.send_input(x.clone(), Input::Nav { key: 2 }).unwrap();
    until("input again", || then(ana.events(|e| matches!(e, Event::Input { input: Input::Nav { key: 2 }, .. }).then_some(())).len() == 1)).await;
    // The second time it does not.
    w.cut.store(true, Relaxed);
    ana.node.rtc_state(x.clone(), RtcState::Interrupted).unwrap();
    ben.node.rtc_state(x.clone(), RtcState::Interrupted).unwrap();
    pass(&[&ana, &ben], 31_000);
    assert_eq!((stopped(&ana, &x).await, stopped(&ben, &x).await), ("network".into(), "network".into()));
    w.cut.store(false, Relaxed);

    // The screen locks: nobody keeps looking.
    let x = ben.node.request_session(ana.device(), s(&["screen.view"]), String::new()).unwrap();
    asked(&ana, &x).await;
    ana.node.answer_session(x.clone(), true, 0).unwrap();
    started(&ben, &x).await;
    ana.node.screen_locked();
    assert_eq!(stopped(&ben, &x).await, "screen_locked");

    // Taken back: gone at both ends, and a running session ends with it.
    let x = ben.node.request_session(ana.device(), s(&["screen.view"]), String::new()).unwrap();
    asked(&ana, &x).await;
    ana.node.answer_session(x.clone(), true, 0).unwrap();
    started(&ben, &x).await;
    let g = ana.node.grants().unwrap().into_iter().find(|g| !g.basic).unwrap();
    assert!(g.who == "Ben" && g.last_used_ms > 0 && g.rights.len() == 2);
    ana.node.revoke(g.id).unwrap();
    assert_eq!(stopped(&ben, &x).await, "owner_stop");
    until("Ben has only the basic rights", || then(ben.node.rights_on(ana.device()).unwrap().len() == 3)).await;
    let x = ben.node.request_session(ana.device(), s(&["screen.view"]), String::new()).unwrap();
    assert!(!asked(&ana, &x).await.standing);
}

#[tokio::test(flavor = "multi_thread")]
async fn a_call_a_monitor_and_time_limits() {
    let relay = Relay::start().await;
    let (ana, ben, _w) = pair(&relay).await;
    let all = [&ana, &ben];
    // A call inside the circle rings, and answering it is enough.
    ana.node.set_scope("voice.call".into(), true).unwrap();
    let x = ben.node.request_session(ana.device(), s(&["voice.call"]), String::new()).unwrap();
    asked(&ana, &x).await;
    ana.node.answer_session(x.clone(), true, 0).unwrap();
    assert_eq!((started(&ana, &x).await.1, started(&ben, &x).await.1), (vec![Media::Voice], vec![Media::Voice]));
    ana.node.send_control(x.clone(), MediaWish::Mute, 1).unwrap();
    ben.wait_event("muted", |e| matches!(e, Event::Control { what: MediaWish::Mute, value: 1, .. }).then_some(())).await;
    ben.node.end_session(x.clone()).unwrap();
    assert_eq!(stopped(&ana, &x).await, "peer_left");

    // A baby monitor: armed at the phone itself, then no tap is needed. A restart would end that.
    ana.grant(&ben, vec![right("cam.view"), right("mic.listen")]);
    until("Ben may see", || then(ben.node.rights_on(ana.device()).unwrap().iter().any(|r| r.scope == "cam.view"))).await;
    ana.node.arm_monitor(600).unwrap();
    let x = ben.node.request_session(ana.device(), s(&["cam.view", "mic.listen"]), String::new()).unwrap();
    assert_eq!(started(&ana, &x).await.1, vec![Media::Camera, Media::Listen]);
    started(&ben, &x).await;
    ben.node.send_control(x.clone(), MediaWish::FlipCamera, 0).unwrap();
    ana.wait_event("flip", |e| matches!(e, Event::Control { what: MediaWish::FlipCamera, .. }).then_some(())).await;
    ana.node.disarm_monitor();
    assert_eq!(stopped(&ben, &x).await, "owner_stop");
    let x = ben.node.request_session(ana.device(), s(&["mic.listen"]), String::new()).unwrap();
    asked(&ana, &x).await;
    // An hour of sound at most, and more only on the phone itself.
    ana.node.answer_session(x.clone(), true, 500).unwrap();
    started(&ben, &x).await;
    let left = |p: &TestPhone| p.node.sessions().unwrap()[0].until_ms - p.node.clock_ms();
    assert!((59 * 60_000..=60 * 60_000).contains(&left(&ana)));
    assert!(ben.node.extend_session(x.clone(), 30).is_err());
    ana.node.extend_session(x.clone(), 30).unwrap();
    until("Ben has more time", || then(left(&ben) > 88 * 60_000)).await;
    pass(&all, 90 * 60_000);
    assert_eq!(stopped(&ben, &x).await, "expired");
}

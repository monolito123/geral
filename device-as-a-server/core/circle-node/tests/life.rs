//! Positions, places, sharing and emergencies, with several phones over a real relay protocol.
mod phones;
use circle_lab::relay::Relay;
use circle_node::*;
use phones::*;

async fn family(relay: &Relay) -> (TestPhone, TestPhone) {
    let (ana, ben) = (TestPhone::new("Ana", &[&relay.url]), TestPhone::new("Ben", &[&relay.url]));
    ana.node.create_circle("Family".into(), vec![]).unwrap();
    ben.join(&ana, false).await;
    until("both ready", || then(ana.people().len() == 2 && ben.people().len() == 2 && ana.circle().ready && ben.circle().ready)).await;
    (ana, ben)
}
fn near(s: &Spot, p: (f64, f64), m: f64) -> bool { let (lat, lon) = at(p.0, p.1); s.has_position && ((s.lat - lat) * 111_195.0).hypot((s.lon - lon) * 67_650.0) < m }

#[tokio::test(flavor = "multi_thread")]
async fn places_arrivals_and_how_much_is_shared() {
    let relay = Relay::start().await;
    let (ana, ben) = family(&relay).await;
    let all = [&ana, &ben];
    ana.node.health(ana.healthy(81)).unwrap();
    ana.fix(at(0.0, 0.0), 0.0);
    let s = until("Ben sees Ana", || ben.spot(&ana).filter(|s| near(s, (0.0, 0.0), 20.0) && s.health.is_some())).await;
    assert_eq!((s.health.unwrap().report.battery, s.place.as_str(), s.sharing), (81, "", Sharing::Precise));

    // A place is the circle's; the person a rule is about sees the rule.
    let (lat, lon) = at(0.0, 0.0);
    let info = PlaceInfo { id: String::new(), circle: ana.circle().id, name: "Home".into(), icon: "home".into(), at: Coord { lat, lon, at_ms: 0 }, radius_m: 120, exit_pad_m: 0, enter_dwell_s: 0, exit_dwell_s: 0, routers: 0 };
    let home = ana.node.save_place(info).unwrap();
    until("Ben has the place", || then(ben.node.places().unwrap().iter().any(|p| p.name == "Home" && p.exit_dwell_s == 120))).await;
    ben.node.watch_place(home.clone(), ana.user(), true, true).unwrap();
    assert_eq!(ana.wait_notice(NoticeKind::WatchedByRule).await.who, "Ben");
    until("Ana is at home for Ben", || ben.spot(&ana).filter(|s| s.place == "Home")).await;

    // She walks to the shop and back. One departure, one arrival, no more.
    ana.rest(&all, (0.0, 0.0), 2);
    ana.go(&all, (0.0, 0.0), (900.0, 0.0), 1.4);
    let n = ben.wait_notice(NoticeKind::Departed).await;
    assert_eq!((n.who.as_str(), n.what.as_str(), n.level), ("Ana", "Home", Level::Normal));
    ana.rest(&all, (900.0, 0.0), 8);
    until("Ben sees the shop", || ben.spot(&ana).filter(|s| near(s, (900.0, 0.0), 40.0) && s.place.is_empty())).await;
    ana.go(&all, (900.0, 0.0), (0.0, 0.0), 1.4);
    ana.rest(&all, (0.0, 0.0), 8);
    ben.wait_notice(NoticeKind::Arrived).await;
    assert_eq!(ben.notices().iter().filter(|n| matches!(n.kind, NoticeKind::Arrived | NoticeKind::Departed)).count(), 2);

    // Her own past: two trips with distance and road, and the stops between them.
    let t = ana.node.history(ana.device(), 0, i64::MAX >> 1).unwrap();
    assert_eq!(t.trips.len(), 2, "{:?}", t.trips);
    assert!(t.trips.iter().all(|t| (700..1_100).contains(&t.distance_m) && t.motion == Motion::Walk && t.path.len() >= 2), "{:?}", t.trips);
    assert_eq!((t.trips.iter().filter(|t| t.from_place == "Home").count(), t.trips.iter().filter(|t| t.to_place == "Home").count()), (1, 1));
    assert_eq!(t.stops.len(), 3);
    // Ben may see where she is, but not where she has been.
    assert!(ben.node.history(ana.device(), 0, i64::MAX >> 1).unwrap().trips.is_empty());
    assert!(matches!(ben.node.fetch_history(ana.device(), 0, i64::MAX >> 1).await, Err(Fail::Refused { .. })));

    // City level: a rough position. Paused: none, and the last one stays old.
    ana.node.set_sharing(ana.circle().id, Sharing::City, 0, false).unwrap();
    until("Ben sees the city", || ben.spot(&ana).filter(|s| s.sharing == Sharing::City)).await;
    ana.go(&all, (0.0, 0.0), (0.0, 3_000.0), 12.0);
    let s = until("a rough position", || ben.spot(&ana).filter(|s| s.accuracy_m >= 5_000.0)).await;
    assert!(!near(&s, (0.0, 3_000.0), 30.0) && s.place.is_empty());
    ana.node.set_sharing(ana.circle().id, Sharing::Paused, ana.node.clock_ms() + 3_600_000, false).unwrap();
    let old = until("paused", || ben.spot(&ana).filter(|s| s.sharing == Sharing::Paused)).await;
    ana.go(&all, (0.0, 3_000.0), (0.0, 9_000.0), 15.0);
    tokio::time::sleep(std::time::Duration::from_millis(900)).await;
    assert_eq!(ben.spot(&ana).unwrap().at_ms, old.at_ms);
    // The pause ends by itself, on both phones.
    pass(&all, 3_600_000);
    ana.fix(at(0.0, 9_000.0), 0.0);
    until("exact again", || ben.spot(&ana).filter(|s| s.sharing == Sharing::Precise && near(s, (0.0, 9_000.0), 60.0))).await;
}

#[tokio::test(flavor = "multi_thread")]
async fn watching_live_and_a_phone_that_goes_blind() {
    let relay = Relay::start().await;
    let (ana, ben) = family(&relay).await;
    let all = [&ana, &ben];
    ana.node.health(ana.healthy(50)).unwrap();
    ana.fix(at(0.0, 0.0), 0.0);
    until("Ben sees Ana", || ben.spot(&ana).filter(|s| s.has_position)).await;
    ben.node.watch(ana.device(), true).unwrap();
    // She sees who watches, and the receiver runs faster.
    let seen = |p: &TestPhone, names: &[&str]| p.os.events.lock().iter().rev().find_map(|e| if let Event::Watched { by } = e { Some(by == names) } else { None }).unwrap_or(false);
    until("Ana knows", || then(seen(&ana, &["Ben"]))).await;
    assert!(ana.node.tracking().live && ana.node.tracking().sample_ms == 2_000);
    ana.go(&all, (0.0, 0.0), (160.0, 0.0), 8.0);
    until("live position", || ben.spot(&ana).filter(|s| near(s, (160.0, 0.0), 90.0) && s.at_ms > ana.node.clock_ms() - 11_000)).await;
    ben.node.watch(ana.device(), false).unwrap();
    until("nobody watches", || then(seen(&ana, &[]))).await;
    // Left on by mistake, it ends by itself.
    ben.node.watch(ana.device(), true).unwrap();
    until("Ana knows", || then(seen(&ana, &["Ben"]))).await;
    ben.node.set_mode(Mode::Asleep);
    pass(&all, 61_000);
    until("nobody watches", || then(seen(&ana, &[]))).await;

    // Location switched off: the circle hears of it, but only after ten minutes.
    ben.node.set_mode(Mode::Open);
    ana.node.health(HealthReport { location: LocationAccess::Denied, ..ana.healthy(49) }).unwrap();
    until("Ben has the health", || ben.spot(&ana).filter(|s| s.health.as_ref().is_some_and(|h| h.report.location == LocationAccess::Denied))).await;
    assert!(ben.notice(NoticeKind::LocationOff).is_none());
    pass(&all, 600_500);
    assert_eq!(ben.wait_notice(NoticeKind::LocationOff).await.who, "Ana");
    ana.node.health(ana.healthy(48)).unwrap();
    until("all is well again", || ben.notice(NoticeKind::GpsOff).filter(|n| n.gone)).await;
}

#[tokio::test(flavor = "multi_thread")]
async fn sos_from_the_first_press_to_the_end() {
    let relay = Relay::start().await;
    let (mut ana, ben) = family(&relay).await;
    ana.node.health(ana.healthy(33)).unwrap();
    ana.fix(at(0.0, 0.0), 0.0);
    ana.node.set_ice(IceInfo { full_name: "Ana Example".into(), blood_type: "0+".into(), allergies: vec!["Penicillin".into(), " ".into()], contacts: vec![IceContact { name: "Ben".into(), relation: "brother".into(), phone: "+49 170 1".into() }], ..Default::default() }).unwrap();
    let card = until("Ben has the card", || ben.node.ice(ana.user()).unwrap()).await;
    assert_eq!((card.allergies, card.contacts.len()), (vec!["Penicillin".to_string()], 1));

    // Cancelled within ten seconds: nobody hears of it.
    ana.node.sos_start(Cause::Hold, false).unwrap();
    assert!(ana.node.sos_countdown().is_some());
    ana.node.sos_cancel().unwrap();
    pass(&[&ana, &ben], 11_000);
    tokio::time::sleep(std::time::Duration::from_millis(300)).await;
    assert!(ana.node.emergencies().unwrap().is_empty() && ben.notice(NoticeKind::SosOpen).is_none());

    ana.node.sos_start(Cause::Button, true).unwrap();
    until("alarm clock set", || then(ana.os.events.lock().iter().rev().find_map(|e| if let Event::WakeAt { at_ms } = e { Some(*at_ms > 0) } else { None }).unwrap_or(false))).await;
    pass(&[&ana, &ben], 10_100);
    let n = ben.wait_notice(NoticeKind::SosOpen).await;
    assert_eq!((n.level, n.who.as_str(), n.what.as_str()), (Level::Critical, "Ana", "button"));
    let e = ben.node.emergencies().unwrap().remove(0);
    assert!(!e.me && e.battery == 33 && e.closed_ms == 0 && e.at.is_some());
    assert!(ana.node.tracking().sos);
    // A minute without an answer: louder, and the owner is offered a phone call.
    pass(&[&ana, &ben], 60_500);
    ana.wait_notice(NoticeKind::SosNoAnswer).await;
    until("a second alarm", || then(ben.notices().iter().filter(|n| n.kind == NoticeKind::SosOpen).count() == 2)).await;
    // The position keeps coming.
    ana.go(&[&ana, &ben], (0.0, 0.0), (100.0, 0.0), 2.0);
    pass(&[&ana, &ben], 10_500);
    until("she moved", || then(ben.node.emergencies().unwrap()[0].at.is_some_and(|c| c.lat > at(20.0, 0.0).0))).await;
    // Ben answers, also if her app has died in between.
    ana.restart();
    ben.node.sos_reply(e.id.clone(), Reply::OnMyWay).unwrap();
    assert_eq!(ana.wait_notice(NoticeKind::SosAnswer).await.what, "on_my_way");
    let mine = ana.node.emergencies().unwrap().remove(0);
    assert!(mine.me && mine.answers.iter().any(|a| a.who == "Ben" && a.state == "answered" && a.reply == "on_my_way"), "{:?}", mine.answers);
    ana.node.sos_sound(vec![9; 50_000]).unwrap();
    until("Ben has the sound", || ben.node.emergency_sound(e.id.clone()).ok().filter(|s| s.len() == 50_000)).await;
    // Only she ends it.
    assert!(ben.node.sos_close(CloseReason::Safe).is_err());
    ana.node.sos_close(CloseReason::Safe).unwrap();
    assert_eq!(ben.wait_notice(NoticeKind::SosClosed).await.text, "safe");
    assert!(ben.node.emergencies().unwrap()[0].closed_ms > 0 && !ana.node.tracking().sos);
    // An empty card erases the old one everywhere.
    ana.node.set_ice(IceInfo::default()).unwrap();
    until("the card is gone", || then(ben.node.ice(ana.user()).unwrap().is_none())).await;
}

#[tokio::test(flavor = "multi_thread")]
async fn a_crash_a_check_in_and_two_escorts() {
    let relay = Relay::start().await;
    let (ana, ben) = family(&relay).await;
    let all = [&ana, &ben];
    // Ninety on the road, then a wall.
    ana.node.set_driving(true, true).unwrap();
    ana.go(&all, (0.0, 0.0), (1_500.0, 0.0), 25.0);
    assert!(ana.node.tracking().motion);
    let t0 = ana.node.clock_ms();
    let r = |ms: i64, x: f64| ImuReading { at_ms: t0 + ms, x, y: 0.0, z: 1.0, spin: if x > 1.0 { 300.0 } else { 2.0 }, pressure_pa: None };
    ana.node.imu((0..100).map(|i| r(i * 10, 0.0)).chain((100..110).map(|i| r(i * 10, 12.0))).chain((110..200).map(|i| r(i * 10, 0.0))).collect()).unwrap();
    pass(&all, 4_000);
    ana.fix(at(1_502.0, 0.0), 0.2);
    assert!(ana.wait_notice(NoticeKind::CrashSuspected).await.number >= 70);
    assert_eq!(ana.node.sos_countdown().unwrap().cause, Cause::Crash);
    ana.node.sos_cancel().unwrap();
    pass(&all, 31_000);

    ana.node.check_in(ana.circle().id, " all good ".into()).unwrap();
    assert_eq!(ben.wait_notice(NoticeKind::CheckIn).await.text, "all good");
    let c = ben.node.check_ins(ben.circle().id, 0).unwrap();
    assert!(c.len() == 1 && c[0].who == "Ana" && c[0].at.is_some());
    ben.node.ask_check_in(ben.circle().id, ana.user()).unwrap();
    assert_eq!(ana.wait_notice(NoticeKind::CheckInAsked).await.who, "Ben");

    // She reaches the station in time.
    let (lat, lon) = at(1_900.0, 0.0);
    ana.node.escort_start(ana.circle().id, None, Some(Coord { lat, lon, at_ms: 0 }), 20).unwrap();
    until("Ben sees the escort", || ben.node.escorts().unwrap().into_iter().find(|e| e.who == "Ana")).await;
    ana.go(&all, (1_502.0, 0.0), (1_900.0, 0.0), 2.0);
    ana.rest(&all, (1_900.0, 0.0), 1);
    ben.wait_notice(NoticeKind::EscortArrived).await;
    assert!(ben.node.escorts().unwrap().is_empty() && ana.node.escorts().unwrap().is_empty());

    // The next time she does not answer.
    ben.forget_events();
    ana.node.escort_start(ana.circle().id, None, None, 10).unwrap();
    until("Ben sees the escort", || ben.node.escorts().unwrap().into_iter().find(|e| e.who == "Ana")).await;
    ana.node.escort_extend(5).unwrap();
    until("Ben sees the new time", || ben.node.escorts().unwrap().into_iter().find(|e| e.due_ms - e.started_ms > 14 * 60_000)).await;
    pass(&all, 15 * 60_000 + 500);
    ana.wait_notice(NoticeKind::EscortDue).await;
    assert!(ben.notice(NoticeKind::EscortOverdue).is_none());
    pass(&all, 5 * 60_000);
    ben.wait_notice(NoticeKind::EscortOverdue).await;
    assert_eq!(ben.wait_notice(NoticeKind::SosOpen).await.what, "escort");
    ana.node.sos_close(CloseReason::Safe).unwrap();

    // And once her phone is dead: Ben's own clock raises the alarm.
    until("the old one is over", || then(ben.node.escorts().unwrap().is_empty())).await;
    ben.forget_events();
    ana.node.escort_start(ana.circle().id, None, None, 10).unwrap();
    until("Ben sees the escort", || ben.node.escorts().unwrap().into_iter().find(|e| e.who == "Ana")).await;
    ana.node.close();
    pass(&[&ben], 15 * 60_000 + 30_000);
    tokio::time::sleep(std::time::Duration::from_millis(200)).await;
    assert!(ben.notice(NoticeKind::EscortOverdue).is_none());
    pass(&[&ben], 31_000);
    ben.wait_notice(NoticeKind::EscortOverdue).await;
}

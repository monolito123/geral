//! Circles, joining and keys, with several phones over a real relay protocol.
mod phones;
use circle_lab::relay::Relay;
use circle_node::*;
use phones::*;

#[tokio::test(flavor = "multi_thread")]
async fn three_people_and_a_second_phone() {
    let relay = Relay::start().await;
    let (ana, ben, cleo) = (TestPhone::new("Ana", &[&relay.url]), TestPhone::new("Ben", &[&relay.url]), TestPhone::new("Cleo", &[&relay.url]));
    ana.node.create_circle("Family".into(), vec![]).unwrap();
    assert!(ana.circle().ready);
    ben.join(&ana, false).await;
    cleo.join(&ana, false).await;
    until("everyone knows everyone", || then([&ana, &ben, &cleo].iter().all(|p| p.people() == ["Ana", "Ben", "Cleo"] && p.circle().ready))).await;
    assert_eq!(ana.wait_notice(NoticeKind::Joined).await.what, "Family");
    assert_eq!(ben.node.safety_number(cleo.user()).unwrap(), cleo.node.safety_number(ben.user()).unwrap());
    // In person means verified on both sides; people who only met through the circle are not.
    let verified = |a: &TestPhone, b: &TestPhone| a.circle().people.iter().find(|p| p.user == b.user()).unwrap().verified;
    assert!(verified(&ana, &ben) && verified(&ben, &ana) && !verified(&ben, &cleo));
    assert_eq!(cleo.node.verify_scan(ben.node.verify_code().unwrap()).unwrap(), "Ben");
    assert!(verified(&cleo, &ben));

    // A second phone of Ben belongs to Ben everywhere and gets everything it needs.
    let ben2 = TestPhone::new("x", &[&relay.url]);
    ben2.join(&ben, true).await;
    assert_eq!((ben2.user(), ben2.node.myself().unwrap().name), (ben.user(), "Ben".to_string()));
    until("four phones", || then([&ana, &cleo, &ben, &ben2].iter().all(|p| p.circle().people.iter().map(|x| x.phones.len()).sum::<usize>() == 4 && p.circle().ready))).await;
    assert!(ben.notice(NoticeKind::NewPhone).is_some());
    until("nothing waits", || then([&ana, &ben, &cleo, &ben2].iter().all(|p| p.circle().people.iter().flat_map(|x| &x.phones).all(|x| x.waiting == 0)))).await;

    // Only admins may remove; the removed phone hears of it, and everyone else changes keys.
    assert!(matches!(ben.node.remove_person(ben.circle().id, cleo.user()), Err(Fail::NotAllowed { .. })));
    ana.node.remove_person(ana.circle().id, cleo.user()).unwrap();
    cleo.wait_notice(NoticeKind::YouAreOut).await;
    until("Cleo is gone", || then([&ana, &ben, &ben2].iter().all(|p| p.people() == ["Ana", "Ben"] && p.circle().ready))).await;
    until("nothing waits", || then([&ana, &ben, &ben2].iter().all(|p| p.circle().people.iter().flat_map(|x| &x.phones).all(|x| x.waiting == 0)))).await;

    // She may be invited again later, and an invitation works only once.
    let i = ana.node.invite(ana.circle().id, false, false, Role::Member).unwrap();
    cleo.node.join(i.link.clone()).unwrap();
    until("Cleo is back", || then(cleo.people().len() == 3 && cleo.circle().ready)).await;
    let eve = TestPhone::new("Eve", &[&relay.url]);
    eve.node.join(i.link).unwrap();
    assert!(eve.wait_notice(NoticeKind::JoinFailed).await.text.contains("used"));
    assert!(eve.node.circles().unwrap().is_empty());

    // Ben leaves with both phones.
    ben.node.leave(ben.circle().id).unwrap();
    until("Ben is gone", || then(ana.people() == ["Ana", "Cleo"] && cleo.people() == ["Ana", "Cleo"])).await;
    ben2.wait_notice(NoticeKind::YouAreOut).await;
}

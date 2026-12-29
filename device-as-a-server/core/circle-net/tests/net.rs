//! Relays, direct links, gateway and Telegram, each against a stand-in that can misbehave.
use circle_crypto::{handle::Class, nostr::prelude::*, relaybox};
use circle_lab::{relay::Relay, web::Server};
use circle_net::{ble, dial::{Url, Web}, gateway::{self, Woken}, link::{Lan, LinkIn}, relay::{probe, Incoming, Pool, Sent, Wants}, telegram::{Bot, Update}, NetError};
use circle_proto::pb;
use ed25519_dalek::SigningKey;
use std::{net::SocketAddr, time::{Duration, SystemTime, UNIX_EPOCH}};
use tokio::{sync::mpsc, time::timeout};

const S: Duration = Duration::from_secs(1);
fn now() -> u64 { SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_secs() }
fn frame(n: usize) -> pb::Frame { pb::Frame { version: 1, from_dev: vec![7; 16], ct: vec![9; n], ..Default::default() } }
fn pool() -> (Pool, mpsc::Receiver<Incoming>) { let (tx, rx) = mpsc::channel(256); (Pool::new(Web::new(true), tx), rx) }
async fn next_event(rx: &mut mpsc::Receiver<Incoming>) -> Event { loop { if let Incoming::Event { event, .. } = timeout(10 * S, rx.recv()).await.expect("an event in time").unwrap() { return *event } } }
async fn caught_up(rx: &mut mpsc::Receiver<Incoming>, n: usize) { let mut k = 0; while k < n { if let Incoming::CaughtUp { .. } = timeout(10 * S, rx.recv()).await.expect("caught up in time").unwrap() { k += 1; } } }

#[tokio::test(flavor = "multi_thread")]
async fn mail_waits_live_messages_do_not() {
    let relays = [Relay::start().await, Relay::start().await, Relay::start().await];
    let urls: Vec<String> = relays.iter().map(|r| r.url.clone()).collect();
    let (from, inbox) = (Keys::generate(), Keys::generate());
    let (a, _ra) = pool();
    let mail = relaybox::mail(&from, &inbox.public_key(), &frame(300), now()).unwrap();
    let live = relaybox::live(&from, &inbox.public_key(), &frame(200), now()).unwrap();
    // Nobody is there yet: mail is kept, a live message comes back as mute.
    assert!(a.publish(&urls, &mail).await.iter().all(|r| r.1 == Sent::Ok));
    assert!(a.publish(&urls, &live).await.iter().all(|r| r.1 == Sent::Mute));
    let (b, mut rb) = pool();
    b.set(Wants { online: true, relays: urls.iter().map(|u| (u.clone(), 0)).collect(), inbox: vec![inbox.clone()], slots: vec![] });
    assert_eq!(next_event(&mut rb).await.id, mail.id);
    caught_up(&mut rb, 3).await;
    // Now the live message arrives, once, although three relays forward it.
    let live2 = relaybox::live(&from, &inbox.public_key(), &frame(201), now()).unwrap();
    assert!(a.publish(&urls, &live2).await.iter().any(|r| r.1 == Sent::Ok));
    let e = next_event(&mut rb).await;
    assert_eq!(e.id, live2.id);
    assert_eq!(relaybox::open(&inbox, &e).unwrap().0.ct.len(), 201);
    tokio::time::sleep(S / 4).await;
    while let Ok(i) = rb.try_recv() { assert!(!matches!(i, Incoming::Event { .. }), "a copy got through"); }
    // Read mail is deleted by its owner.
    let del = relaybox::delete(&inbox, &[mail.id], now()).unwrap();
    b.publish(&urls, &del).await;
    assert_eq!(relays.iter().map(|r| r.stored(1059)).sum::<usize>(), 0);
}

#[tokio::test(flavor = "multi_thread")]
async fn another_phone_cannot_read_the_mailbox_and_new_keys_work_at_once() {
    let r = Relay::start().await;
    let (from, inbox, thief, next) = (Keys::generate(), Keys::generate(), Keys::generate(), Keys::generate());
    let (a, _ra) = pool();
    let mail = relaybox::mail(&from, &inbox.public_key(), &frame(10), now()).unwrap();
    a.publish(&[r.url.clone()], &mail).await;
    let (b, mut rb) = pool();
    let wants = |k: &Keys| Wants { online: true, relays: vec![(r.url.clone(), 0)], inbox: vec![k.clone()], slots: vec![] };
    b.set(wants(&thief));
    caught_up(&mut rb, 1).await;
    assert!(rb.try_recv().is_err());
    // The same connection takes another key: a rotated inbox needs no reconnect.
    b.set(Wants { inbox: vec![inbox.clone(), next.clone()], ..wants(&thief) });
    assert_eq!(next_event(&mut rb).await.id, mail.id);
    let to_next = relaybox::mail(&from, &next.public_key(), &frame(11), now()).unwrap();
    a.publish(&[r.url.clone()], &to_next).await;
    assert_eq!(next_event(&mut rb).await.id, to_next.id);
}

#[tokio::test(flavor = "multi_thread")]
async fn a_dead_relay_delays_nobody_and_comes_back() {
    let (good, bad) = (Relay::start().await, Relay::start().await);
    bad.power(false);
    let urls = vec![good.url.clone(), bad.url.clone()];
    let (from, inbox) = (Keys::generate(), Keys::generate());
    let (a, _ra) = pool();
    let mail = relaybox::mail(&from, &inbox.public_key(), &frame(10), now()).unwrap();
    let t = std::time::Instant::now();
    let r = a.publish(&urls, &mail).await;
    assert!(r.contains(&(good.url.clone(), Sent::Ok)) && r.contains(&(bad.url.clone(), Sent::Unreachable)), "{r:?}");
    assert!(t.elapsed() < 5 * S);
    let (b, mut rb) = pool();
    b.set(Wants { online: true, relays: vec![(bad.url.clone(), 0)], inbox: vec![inbox.clone()], slots: vec![] });
    loop { if let Incoming::Down { .. } = timeout(5 * S, rb.recv()).await.unwrap().unwrap() { break } }
    bad.power(true);
    assert_eq!(a.publish(&[bad.url.clone()], &mail).await[0].1, Sent::Ok);
    assert_eq!(next_event(&mut rb).await.id, mail.id);
    // Position slots: the newest one replaces the others.
    let slot = Keys::generate();
    let one = relaybox::slot(&slot, "s", &frame(1), now() - 5).unwrap();
    let two = relaybox::slot(&slot, "s", &frame(2), now()).unwrap();
    a.publish(&urls, &one).await;
    a.publish(&urls, &two).await;
    b.set(Wants { online: true, relays: vec![(good.url.clone(), 0)], inbox: vec![inbox], slots: vec![slot.clone()] });
    assert_eq!(next_event(&mut rb).await.id, two.id);
    assert_eq!(good.stored(30078), 1);
}

#[tokio::test(flavor = "multi_thread")]
async fn a_relay_is_tested_before_use() {
    let web = Web::new(true);
    let r = Relay::start().await;
    probe(&web, &r.url).await.unwrap();
    r.rules(|x| x.open_mail = true);
    assert!(matches!(probe(&web, &r.url).await, Err(NetError::Refused(s)) if s.contains("strangers")));
    r.rules(|x| { x.open_mail = false; x.refuse_old = true });
    assert!(matches!(probe(&web, &r.url).await, Err(NetError::Refused(s)) if s.contains("too old")));
    assert!(matches!(probe(&Web::new(false), &r.url).await, Err(NetError::Address)));      // the real app never speaks unencrypted
}

async fn two(ka: &SigningKey, kb: &SigningKey) -> (Lan, Lan, mpsc::Receiver<(circle_net::link::Link, circle_net::link::Inbox)>) {
    let (a, _) = Lan::start(ka, 0).await.unwrap();
    let (b, rx) = Lan::start(kb, 0).await.unwrap();
    (a, b, rx)
}
fn key(n: u8) -> SigningKey { SigningKey::from_bytes(&[n; 32]) }

#[tokio::test(flavor = "multi_thread")]
async fn direct_links_know_who_is_there() {
    let (ka, kb) = (key(1), key(2));
    let (a, b, mut arrivals) = two(&ka, &kb).await;
    let to: SocketAddr = ([127, 0, 0, 1], b.port).into();
    let (la, mut ia) = a.dial(&[to], kb.verifying_key().as_bytes()).await.unwrap();
    let (lb, mut ib) = timeout(5 * S, arrivals.recv()).await.unwrap().unwrap();
    assert_eq!((la.peer_pk, lb.peer_pk), (kb.verifying_key().to_bytes(), ka.verifying_key().to_bytes()));
    assert!(la.binding == lb.binding && la.binding != [0; 32]);
    assert!(lb.incoming && !la.incoming && la.via() == "quic");
    la.send(&frame(50_000)).await.unwrap();
    lb.send(&frame(3)).await.unwrap();
    assert!(matches!(timeout(5 * S, ib.recv()).await.unwrap(), Some(LinkIn::Frame(f)) if f.ct.len() == 50_000));
    assert!(matches!(timeout(5 * S, ia.recv()).await.unwrap(), Some(LinkIn::Frame(f)) if f.ct.len() == 3));
    la.datagram(b"here").await.unwrap();
    assert!(matches!(timeout(5 * S, ib.recv()).await.unwrap(), Some(LinkIn::Datagram(d)) if d == b"here"));
    // A stranger at the right address is not accepted.
    assert!(matches!(a.dial(&[to], key(3).verifying_key().as_bytes()).await, Err(NetError::WrongPeer)));
    // Public addresses are never dialled.
    assert!(a.dial(&["8.8.8.8:443".parse().unwrap()], kb.verifying_key().as_bytes()).await.is_err());
    lb.close();
    assert!(timeout(5 * S, async { while ia.recv().await.is_some() {} }).await.is_ok());
    assert!(!la.is_open());
}

async fn blocks(to: &circle_net::link::Link, ib: &mut circle_net::link::Inbox, n: u32) -> f64 {
    let t = std::time::Instant::now();
    let serve = async { for _ in 0..n + 1 { if let Some(LinkIn::Block(r, a)) = ib.recv().await { if r.index == 999 { drop(a) } else { a.send(vec![r.index as u8; r.length as usize]) } } } };
    let ask = async {
        for i in (0..n).step_by(8) {
            let jobs = (i..(i + 8).min(n)).map(|i| { let r = pb::BlockRequest { index: i, length: 1 << 20, ..Default::default() }; async move { to.block(&r).await } });
            for (k, b) in futures_util::future::join_all(jobs).await.into_iter().enumerate() { let b = b.unwrap(); assert!(b.len() == 1 << 20 && b[77] == (i as usize + k) as u8); }
        }
        assert!(to.block(&pb::BlockRequest { index: 999, length: 5, ..Default::default() }).await.is_err());
    };
    tokio::join!(serve, ask);
    n as f64 * 8.4 / t.elapsed().as_secs_f64()
}

#[tokio::test(flavor = "multi_thread")]
async fn blocks_flow_over_quic_and_over_websocket_when_udp_is_blocked() {
    let (ka, kb) = (key(1), key(2));
    let (a, b, mut arrivals) = two(&ka, &kb).await;
    let (la, _ia) = a.dial(&[([127, 0, 0, 1], b.port).into()], kb.verifying_key().as_bytes()).await.unwrap();
    let (_lb, mut ib) = arrivals.recv().await.unwrap();
    println!("quic {:.0} Mbit/s", blocks(&la, &mut ib, 64).await);
    // A network that drops UDP: only the TCP port is reachable.
    let hole = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let (addr, to) = (hole.local_addr().unwrap(), b.port);
    tokio::spawn(async move { while let Ok((mut c, _)) = hole.accept().await { tokio::spawn(async move { let mut s = tokio::net::TcpStream::connect(("127.0.0.1", to)).await.unwrap(); let _ = tokio::io::copy_bidirectional(&mut c, &mut s).await; }); } });
    let (lw, _iw) = a.dial(&[addr], kb.verifying_key().as_bytes()).await.unwrap();
    let (lb, mut ib) = timeout(5 * S, arrivals.recv()).await.unwrap().unwrap();
    assert!(lw.via() == "websocket" && lw.binding == lb.binding && lb.peer_pk == ka.verifying_key().to_bytes());
    lw.send(&frame(9)).await.unwrap();
    assert!(matches!(timeout(5 * S, ib.recv()).await.unwrap(), Some(LinkIn::Frame(f)) if f.ct.len() == 9));
    println!("websocket {:.0} Mbit/s", blocks(&lw, &mut ib, 32).await);
}

#[test]
fn bluetooth_pieces() {
    let f: Vec<u8> = (0..1500u32).map(|i| i as u8).collect();
    for mtu in [20, 182, 509, 4000] {
        let p = ble::split(&f, mtu).unwrap();
        assert!(p.iter().all(|p| p.len() <= mtu));
        let mut j = ble::Joiner::default();
        let got: Vec<_> = p.iter().filter_map(|p| j.push(p)).collect();
        assert_eq!(got, vec![f.clone()]);
        // One piece lost: nothing comes out, and the next message is fine again.
        if p.len() > 2 { assert!(p.iter().enumerate().filter(|(i, _)| *i != 1).all(|(_, p)| j.push(p).is_none())); }
        assert!(p.iter().filter_map(|p| j.push(p)).eq([f.clone()]));
    }
    assert!(ble::split(&vec![0; ble::MAX + 1], 100).is_none());
    assert!(ble::Joiner::default().push(&[1]).is_none());
}

#[test]
fn addresses() {
    let u = |s| Url::parse(s).map(|u| (u.secure, u.host, u.port, u.path));
    assert_eq!(u("wss://Relay.Example.org"), Some((true, "relay.example.org".into(), 443, "/".into())));
    assert_eq!(u("https://a.b:8443/x/y"), Some((true, "a.b".into(), 8443, "/x/y".into())));
    assert_eq!(u("ws://[::1]:9/"), Some((false, "::1".into(), 9, "/".into())));
    assert_eq!(u("wss://[2001:db8::1]"), Some((true, "2001:db8::1".into(), 443, "/".into())));
    for bad in ["ftp://a", "wss://", "wss://user@host/", "a.b", "https://a b/", "https://a/\r\nX: y", "https://a:99999"] { assert_eq!(u(bad), None, "{bad}"); }
}

#[tokio::test(flavor = "multi_thread")]
async fn gateway_and_telegram() {
    let web = Web::new(true);
    let s = Server::start(|a| Box::pin(async move {
        match a.path.as_str() {
            "/v1/wake" => (if a.json()["class"] == "critical" { 202 } else { 429 }, String::new()),
            "/botTOKEN/getMe" => (200, r#"{"ok":true,"result":{"id":1,"username":"family_bot"}}"#.into()),
            "/botTOKEN/sendMessage" => (200, r#"{"ok":true,"result":{"message_id":77}}"#.into()),
            "/botTOKEN/editMessageLiveLocation" => (400, r#"{"ok":false,"error_code":400,"description":"Bad Request: message is not modified"}"#.into()),
            "/botTOKEN/getUpdates" => (200, r#"{"ok":true,"result":[{"update_id":9,"message":{"from":{"id":5},"chat":{"id":5},"text":"/where"}},{"update_id":10,"callback_query":{"id":"q1","from":{"id":6},"data":"sos:ab:1"}},{"update_id":11,"message":{"chat":{"id":5}}}]}"#.into()),
            _ => (200, r#"{"ok":false,"error_code":403,"description":"Forbidden"}"#.into()),
        }
    })).await;
    assert_eq!(gateway::wake(&web, &s.url, &[1; 512], Class::Critical, b"frame", None, 60).await.unwrap(), Woken::Sent);
    assert_eq!(gateway::wake(&web, &s.url, &[1; 512], Class::Silent, b"frame", Some("loc"), 60).await.unwrap(), Woken::SlowDown);
    assert!(gateway::turn(&web, &s.url, &[1; 512]).await.is_err());
    let bot = Bot::new(web.clone(), &s.url, "TOKEN");
    assert_eq!(bot.me().await.unwrap(), "family_bot");
    assert_eq!(bot.send(5, "Ana needs help", &[("I'm on it", "sos:ab:1".into())]).await.unwrap(), 77);
    assert_eq!(s.asked().last().unwrap().json()["reply_markup"]["inline_keyboard"][0][0]["callback_data"], "sos:ab:1");
    bot.move_pin(5, 77, 1.0, 2.0, 5000.0).await.unwrap();
    let (u, next) = bot.updates(0, false).await.unwrap();
    assert_eq!(next, 12);
    assert_eq!(u, vec![Update::Command { from: 5, chat: 5, text: "/where".into() }, Update::Button { from: 6, id: "q1".into(), data: "sos:ab:1".into() }]);
    let e = bot.stop_pin(5, 77).await.unwrap_err().to_string();
    assert!(e.contains("Forbidden") && !e.contains("TOKEN"));
    bot.voice(5, b"OggS").await.unwrap();
    assert!(String::from_utf8_lossy(&s.asked().last().unwrap().body).contains("name=\"voice\""));
}

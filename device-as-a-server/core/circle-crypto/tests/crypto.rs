use circle_crypto::{derive::*, handle, handle::*, ratchet::*, relaybox, support::*};
use circle_proto::{ids, pb, pb::Cipher, Body};
use nostr::prelude::Keys;

fn frame(ct: &[u8]) -> pb::Frame { pb::Frame { version: 1, from_dev: vec![7; 16], endpoint: 0, session: vec![1; 8], cipher: Cipher::Olm as i32, ct: ct.to_vec() } }

#[test]
fn two_phones_talk_and_survive_restarts() {
    let (alice, mut bob) = (Account::new(), Account::new());
    let otk = bob.one_time_keys(2);
    assert_eq!(otk.len(), 2);
    let mut a = Pair::start(&alice, &bob.dh_pk(), &otk[0]).unwrap();
    let (kind, first) = a.seal(b"one").unwrap();
    assert_eq!(kind, Cipher::OlmPrekey);
    let mut bob = Account::load(&bob.save()).unwrap();                          // restart between publishing keys and the message
    let (mut b, plain) = Pair::accept(&mut bob, &alice.dh_pk(), &first).unwrap();
    assert_eq!((plain.as_slice(), a.id() == b.id()), (&b"one"[..], true));
    assert!(Pair::accept(&mut bob, &alice.dh_pk(), &first).is_err(), "the one-time key is used up");
    let (k, reply) = b.seal(b"two").unwrap();
    assert_eq!(a.open(k, &reply).unwrap(), b"two");
    // Out of order, across a restart of the receiver.
    let sent: Vec<_> = (0..5u8).map(|i| a.seal(&[i]).unwrap()).collect();
    assert_eq!(sent[0].0, Cipher::Olm);
    assert_eq!(b.open(sent[4].0, &sent[4].1).unwrap(), [4]);
    let mut b = Pair::load(&b.save()).unwrap();
    for i in 0..4 { assert_eq!(b.open(sent[i].0, &sent[i].1).unwrap(), [i as u8]); }
    assert!(b.open(sent[2].0, &sent[2].1).is_err(), "each message opens once");
    let mut bad = a.seal(b"x").unwrap();
    *bad.1.last_mut().unwrap() ^= 1;
    assert!(b.open(bad.0, &bad.1).is_err());
    // From afar: only the fallback key is known.
    let fb = bob.new_fallback();
    let mut c = Pair::start(&alice, &bob.dh_pk(), &fb).unwrap();
    let m = c.seal(b"hi").unwrap().1;
    assert_eq!(Pair::accept(&mut bob, &alice.dh_pk(), &m).unwrap().1, b"hi");
    assert!(Pair::load(b"junk").is_err() && Account::load(b"{}").is_err());
}

#[test]
fn broadcasts_open_from_the_moment_of_the_key() {
    let mut out = GroupOut::new();
    let before = out.seal(b"earlier");
    let mut early = GroupIn::new(&out.key()).unwrap();
    assert_eq!(early.id(), out.id());
    assert!(early.open(&before).is_err());
    let mut out = GroupOut::load(&out.save()).unwrap();
    let m = out.seal(b"now");
    assert_eq!(early.open(&m).unwrap(), b"now");
    assert_eq!(GroupIn::load(&early.save()).unwrap().open(&m).unwrap(), b"now");
    assert_eq!(out.messages(), 2);
}

#[test]
fn relay_events_open_only_for_the_receiver() {
    let (seal_key, inbox, other) = (Keys::generate(), Keys::generate(), Keys::generate());
    let (f, now) = (frame(b"cipher text"), nostr::prelude::Timestamp::now().as_secs());
    let e = relaybox::mail(&seal_key, &inbox.public_key(), &f, now).unwrap();
    assert_eq!((relaybox::open(&inbox, &e).map(|x| x.0), relaybox::open(&other, &e)), (Some(f.clone()), None));
    assert!(e.pubkey != seal_key.public_key() && e.created_at.as_secs() <= now && e.created_at.as_secs() + relaybox::BACKDATE_S > now);
    let expires: u64 = e.tags.iter().find(|t| t.as_slice()[0] == "expiration").unwrap().as_slice()[1].parse().unwrap();
    assert!(expires >= now + 7 * 86_400, "at least seven days remain");
    let l = relaybox::live(&seal_key, &inbox.public_key(), &f, now).unwrap();
    assert_eq!((l.kind.as_u16(), relaybox::open(&inbox, &l).map(|x| x.0)), (21059, Some(f.clone())));
    let keys = EpochKeys::new(&[1; 32], &[2; 16]);
    let k = keys.slot(&[3; 16], day(1_798_500_000_000));
    let s = relaybox::slot(&k, &keys.slot_name(&[3; 16], 20816), &f, now).unwrap();
    assert_eq!((relaybox::open_slot(&k, &s), relaybox::open_slot(&other, &s)), (Some(f), None));
    assert_eq!(relaybox::delete(&inbox, &[e.id], now).unwrap().kind.as_u16(), 5);
}

#[test]
fn derived_keys_differ_by_circle_phone_and_day() {
    let k = EpochKeys::new(&[1; 32], &[2; 16]);
    let pk = |k: &EpochKeys, d: u8, day| k.slot(&[d; 16], day).public_key();
    assert_eq!(pk(&k, 3, 10), pk(&EpochKeys::new(&[1; 32], &[2; 16]), 3, 10));
    let other = [pk(&k, 3, 11), pk(&k, 4, 10), pk(&EpochKeys::new(&[9; 32], &[2; 16]), 3, 10), pk(&EpochKeys::new(&[1; 32], &[9; 16]), 3, 10)];
    assert!(other.iter().all(|o| *o != pk(&k, 3, 10)));
    assert_ne!(k.lan(), k.ble());
    assert_ne!(tag(&k.lan(), &[1; 8], &[3; 16]), tag(&k.lan(), &[2; 8], &[3; 16]));
    assert_eq!(router_hash(b"s", "AA:BB:CC:DD:EE:FF"), router_hash(b"s", "aa:bb:cc:dd:ee:ff"));
}

#[test]
fn only_the_gateway_reads_a_handle() {
    let (gw, old) = (GatewayKey::derive(&[1; 32]), GatewayKey::derive(&[2; 32]));
    let h = Handle { service: Service::Apns, app: "app.example.circle".into(), token: "ab".repeat(80), classes: vec![Class::Alert, Class::Critical], until_s: 1_799_000_000 };
    let (a, b) = (handle::seal(&gw.pk, &h).unwrap(), handle::seal(&gw.pk, &h).unwrap());
    assert_eq!((a.len(), b.len(), a == b), (HANDLE_LEN, HANDLE_LEN, false));
    assert_eq!(gw.open(&a).unwrap(), h);
    assert!(old.open(&a).is_none());
    let mut bad = a.clone();
    bad[300] ^= 1;
    assert!(gw.open(&bad).is_none() && gw.open(&a[1..]).is_none());
    assert!(handle::seal(&gw.pk, &Handle { token: "x".repeat(500), ..h }).is_none(), "an oversized token is refused, not cut");
}

#[test]
fn the_support_code_gives_one_guess() {
    let code = Code::random();
    assert_eq!(Code::parse(&code.show()).unwrap().show(), code.show());
    assert!(Code::parse("12345").is_none() && Code::parse("12345678901a").is_none());
    assert_eq!(code.mailbox(1_000).public_key(), code.mailbox(599_999).public_key());
    assert_ne!(code.mailbox(1_000).public_key(), code.mailbox(600_000).public_key());
    let hello = pb::Envelope::new(None, 1, 60, Body::Ring(Default::default()));
    let (host, helper) = (Run::new(&code, true), Run::new(&code, false));
    let (mh, mg) = (host.message.clone(), helper.message.clone());
    let (h, g) = (host.finish(&mg).unwrap(), helper.finish(&mh).unwrap());
    assert_eq!(h.open(false, &g.seal(ids::random(), false, &hello)).unwrap(), hello);
    // A helper with one wrong digit gets a different key and learns nothing it could test later.
    let mut wrong = code.show().into_bytes();
    let last = wrong.len() - 1;
    wrong[last] = if wrong[last] == b'0' { b'1' } else { b'0' };
    let (host, liar) = (Run::new(&code, true), Run::new(&Code::parse(std::str::from_utf8(&wrong).unwrap()).unwrap(), false));
    let (mh, ml) = (host.message.clone(), liar.message.clone());
    let (h, l) = (host.finish(&ml).unwrap(), liar.finish(&mh).unwrap());
    assert!(h.open(false, &l.seal(ids::random(), false, &hello)).is_none());
}

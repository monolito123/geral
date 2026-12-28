//! Measures what each message really costs on a relay:
//! protobuf Envelope -> ratchet ciphertext -> Frame -> rumor -> seal -> gift wrap -> ["EVENT", …].
use base64::{engine::general_purpose::STANDARD as B64, Engine};
use nostr::nips::nip44;
use nostr::nips::nip59::{GiftWrapBuilder, GiftWrapSealBuilder, UnwrappedGift};
use nostr::prelude::*;
use std::time::Instant;
use vodozemac::{megolm, olm};

fn varint(mut n: usize, out: &mut Vec<u8>) { while n > 127 { out.push((n as u8 & 127) | 128); n >>= 7; } out.push(n as u8) }
fn frame(cipher: u8, session: &[u8], ct: &[u8]) -> Vec<u8> {
    let mut f = vec![0x08, 1, 0x12, 16]; f.extend([7u8; 16]);
    f.extend([0x22, 8]); f.extend(&session[..8]); f.extend([0x28, cipher, 0x32]); varint(ct.len(), &mut f); f.extend(ct); f
}

fn main() {
    let path = std::env::args().nth(1).expect("payloads.json");
    let map: serde_json::Map<String, serde_json::Value> = serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
    let (alice, mut bob) = (olm::Account::new(), olm::Account::new());
    bob.generate_one_time_keys(1);
    let otk = *bob.one_time_keys().values().next().unwrap();
    let cfg = olm::SessionConfig::version_2();
    let mut a = alice.create_outbound_session(cfg, bob.curve25519_key(), otk).unwrap();
    let first = a.encrypt(b"hello").unwrap();
    let olm::OlmMessage::PreKey(pk) = &first else { panic!() };
    let r = bob.create_inbound_session(cfg, alice.curve25519_key(), pk).unwrap();
    assert_eq!(r.plaintext, b"hello");
    let mut b = r.session;
    let reply = b.encrypt(b"hi").unwrap(); a.decrypt(&reply).unwrap();      // both sides now ratchet
    let mut group = megolm::GroupSession::new(megolm::SessionConfig::version_2());
    let mut group_in = megolm::InboundGroupSession::new(&group.session_key(), megolm::SessionConfig::version_2());

    let (me, inbox) = (Keys::generate(), Keys::generate());
    println!("{:<28}{:>9}{:>9}{:>9}{:>11}{:>9}", "message", "protobuf", "ratchet", "frame", "gift wrap", "slot");
    let (mut wrap_us, mut open_us, mut n) = (0u128, 0u128, 0u128);
    for (name, hexed) in &map {
        let plain = hex::decode(hexed.as_str().unwrap()).unwrap();
        let ct = a.encrypt(&plain).unwrap();
        let (_, raw) = ct.to_parts();
        let f = frame(2, &[1; 8], &raw);
        let t = Instant::now();
        let rumor = EventBuilder::new(Kind::from(78u16), B64.encode(&f)).finalize_unsigned(me.public_key());
        let ev = GiftWrapBuilder::new(inbox.public_key(), rumor).finalize(&me).unwrap();
        wrap_us += t.elapsed().as_micros();
        let wire = format!("[\"EVENT\",{}]", ev.as_json());
        let t = Instant::now();
        let un = UnwrappedGift::from_gift_wrap(&inbox, &ev).unwrap();
        open_us += t.elapsed().as_micros(); n += 1;
        let back = B64.decode(un.rumor.content.as_bytes()).unwrap();
        assert_eq!(back, f);
        assert_eq!(b.decrypt(&ct).unwrap(), plain);
        // the "last known" slot: one addressable event, group ratchet, NIP-44 to the shared slot key
        let g = group.encrypt(&plain); assert_eq!(group_in.decrypt(&g).unwrap().plaintext, plain);
        let gf = frame(3, &[1; 8], &g.to_bytes());
        let slot = Keys::generate();
        let sealed = nip44::encrypt(slot.secret_key(), &slot.public_key(), B64.encode(&gf), nip44::Version::V2).unwrap();
        let sev = EventBuilder::new(Kind::from(30078u16), sealed).tag(Tag::identifier("0011223344556677")).finalize(&slot).unwrap();
        let swire = format!("[\"EVENT\",{}]", sev.as_json());
        println!("{:<28}{:>9}{:>9}{:>9}{:>11}{:>9}", name, plain.len(), raw.len(), f.len(), wire.len(), swire.len());
    }
    // kind 21059 by hand, because the crate only knows 1059
    let rumor = EventBuilder::new(Kind::from(78u16), "x").finalize_unsigned(me.public_key());
    let seal = GiftWrapSealBuilder::new(rumor, inbox.public_key()).finalize(&me).unwrap();
    let once = Keys::generate();
    let content = nip44::encrypt(once.secret_key(), &inbox.public_key(), seal.as_json(), nip44::Version::V2).unwrap();
    let e = EventBuilder::new(Kind::from(21059u16), content).tag(Tag::public_key(inbox.public_key())).finalize(&once).unwrap();
    e.verify().unwrap();
    println!("\nkind 21059 built by hand verifies; library refuses to open it: {}", UnwrappedGift::from_gift_wrap(&inbox, &e).is_err());
    let s = nip44::decrypt(inbox.secret_key(), &e.pubkey, &e.content).unwrap();
    let seal2 = Event::from_json(s).unwrap(); seal2.verify().unwrap(); assert_eq!(seal2.id, seal.id);
    println!("average on this server CPU: wrap {} us, open {} us", wrap_us / n, open_us / n);

    // Skipped-message budget: which of a run of lost messages can still be read later?
    let run: Vec<_> = (0..60u32).map(|i| a.encrypt(i.to_be_bytes()).unwrap()).collect();
    b.decrypt(&run[59]).unwrap();
    let late: Vec<usize> = (0..59).filter(|&i| b.decrypt(&run[i]).is_ok()).collect();
    println!("60 sent, last arrives first: {} earlier ones still open (oldest readable index {:?})", late.len(), late.first());
}

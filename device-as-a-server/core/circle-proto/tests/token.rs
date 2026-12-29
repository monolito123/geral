//! The Rust tokens against tokens made by the Python reference, then every way to abuse one.
use circle_proto::{ids, safety, token::*, Id};
use ed25519_dalek::SigningKey;
use p256::ecdsa::{signature::Signer, Signature, SigningKey as Hw};
use std::collections::BTreeMap;

const NOW: u64 = 1_798_500_000;
fn vectors() -> serde_json::Value { serde_json::from_str(include_str!("../../vectors/token.json")).unwrap() }
fn bytes(v: &serde_json::Value, k: &str) -> Vec<u8> { hex::decode(v[k].as_str().unwrap()).unwrap() }
fn pk(k: &SigningKey) -> [u8; 32] { k.verifying_key().to_bytes() }
fn tier(s: &str) -> u8 { match s { "loc.live" => 0, "annotate" => 1, "file.read" => 2, _ => 3 } }

struct Phone { key: SigningKey, hw: Hw, epoch: u64, on: Vec<&'static str>, revoked: Vec<Id> }
impl Phone {
    fn new(seed: u8) -> Self {
        Self { key: SigningKey::from_bytes(&[seed; 32]), hw: Hw::from_slice(&[seed; 32]).unwrap(), epoch: 1, on: vec!["screen.view", "annotate", "file.read"], revoked: vec![] }
    }
    fn hw_pk(&self) -> Vec<u8> { self.hw.verifying_key().to_sec1_point(false).as_bytes().to_vec() }
    fn claims(&self, holder: &SigningKey, scopes: &[&str], trusted: bool) -> Claims {
        Claims {
            issuer: ids::device_id(&pk(&self.key)), holder: ids::device_id(&pk(holder)), expires_s: NOW + 600, not_before_s: NOW, grant_id: ids::random(),
            holder_pk: pk(holder), scopes: scopes.iter().map(|s| (s.to_string(), Limits::default())).collect(), epoch: self.epoch, trusted,
        }
    }
    fn check(&self, token: &[u8], peer: &SigningKey, wanted: &[&str], now: u64) -> Result<Claims, Refused> {
        let wanted: Vec<String> = wanted.iter().map(|s| s.to_string()).collect();
        Judge { my_sign_pk: &pk(&self.key), my_hw_pk: &self.hw_pk(), peer_pk: &pk(peer), now_s: now, epoch: self.epoch, wanted: &wanted,
                enabled: &|s| self.on.contains(&s), tier: &tier, revoked: &|g| self.revoked.contains(g) }.check(token)
    }
}

#[test]
fn reads_the_reference_tokens() {
    let v = vectors();
    let (target, helper) = (SigningKey::from_bytes(&[0x11; 32]), SigningKey::from_bytes(&[0x22; 32]));
    let judge = |token: &[u8], wanted: &[&str]| {
        let wanted: Vec<String> = wanted.iter().map(|s| s.to_string()).collect();
        Judge { my_sign_pk: &pk(&target), my_hw_pk: &bytes(&v, "hw_pk"), peer_pk: &pk(&helper), now_s: NOW + 5, epoch: 1, wanted: &wanted,
                enabled: &|_| true, tier: &tier, revoked: &|_| false }.check(token)
    };
    let once = bytes(&v, "once");
    let c = judge(&once, &["screen.view", "annotate"]).unwrap();
    assert_eq!((c.scopes["screen.view"].minutes, c.trusted, c.expires_s), (Some(30), false, NOW + 600));
    let trusted = bytes(&v, "trusted");
    let t = judge(&trusted, &["file.read"]).unwrap();
    assert_eq!(t.scopes["file.read"], Limits { folders: vec![b"DCIM".to_vec()], lan_only: true, bytes_per_day: Some(2_000_000_000), minutes: None });
    // The same claims give the same bytes, signature included, because Ed25519 is deterministic.
    assert_eq!(issue(&target, &c, None).unwrap(), once);
    let hw_sig = &trusted[trusted.windows(5).position(|w| w == [0x3a, 0, 1, 0, 0]).unwrap() + 7..][..64];
    assert_eq!(issue(&target, &t, Some(hw_sig)).unwrap(), trusted);
    let o = Opening { token: &once, challenge: &bytes(&v, "challenge").try_into().unwrap(), session_id: &bytes(&v, "session_id").try_into().unwrap(), binding: &bytes(&v, "binding").try_into().unwrap() };
    assert_eq!(o.prove(&helper), bytes(&v, "proof"));
    o.check_proof(&pk(&helper), &bytes(&v, "proof")).unwrap();
    assert_eq!(o.code_mac(v["code"].as_str().unwrap()), bytes(&v, "code_mac"));
    assert_eq!(dtls_binding(b"TTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTT", b"HHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHH").to_vec(), bytes(&v, "binding"));
    assert_eq!(safety::safety_number(&pk(&target), &pk(&helper)), v["safety_number"].as_str().unwrap());
    assert_eq!(safety::safety_number(&pk(&helper), &pk(&target)), v["safety_number"].as_str().unwrap());
}

#[test]
fn refuses_every_misuse() {
    let mut t = Phone::new(1);
    let (helper, thief) = (SigningKey::from_bytes(&[2; 32]), SigningKey::from_bytes(&[3; 32]));
    let once = issue(&t.key, &t.claims(&helper, &["screen.view", "annotate"], false), None).unwrap();
    assert!(t.check(&once, &helper, &["screen.view"], NOW + 5).is_ok());
    assert!(t.check(&once, &helper, &["screen.view"], NOW - 119).is_ok(), "a clock two minutes off is fine");
    assert_eq!(t.check(&once, &thief, &["screen.view"], NOW), Err(Refused::Holder));
    assert_eq!(t.check(&once, &helper, &["screen.view"], NOW + 600), Err(Refused::Expired));
    assert_eq!(t.check(&once, &helper, &["screen.view"], NOW - 121), Err(Refused::Expired));
    assert_eq!(t.check(&once, &helper, &["screen.view", "file.read"], NOW), Err(Refused::Scope));
    assert_eq!(t.check(&once, &helper, &[], NOW), Err(Refused::Scope));
    let forged = issue(&thief, &t.claims(&thief, &["screen.view"], false), None).unwrap();
    assert_eq!(t.check(&forged, &thief, &["screen.view"], NOW), Err(Refused::Signature));
    let other = issue(&t.key, &Claims { issuer: [9; 16], ..t.claims(&helper, &["screen.view"], false) }, None).unwrap();
    assert_eq!(t.check(&other, &helper, &["screen.view"], NOW), Err(Refused::Audience));
    for i in 0..once.len() {
        let mut bad = once.clone();
        bad[i] ^= 1;
        assert!(t.check(&bad, &helper, &["screen.view"], NOW).is_err(), "changed byte {i} was accepted");
    }
    let mut long = once.clone();
    long.push(0);
    assert!(t.check(&long, &helper, &["screen.view"], NOW).is_err());
    assert_eq!(t.check(&vec![0; MAX_TOKEN + 1], &helper, &["screen.view"], NOW), Err(Refused::TooLarge));
    t.on.retain(|s| *s != "screen.view");
    assert_eq!(t.check(&once, &helper, &["screen.view"], NOW), Err(Refused::Scope));

    let c = t.claims(&helper, &["file.read"], true);
    let sig: Signature = t.hw.sign(&signing_input(&c));
    for form in [sig.to_bytes().to_vec(), sig.to_der().as_bytes().to_vec()] {
        assert!(t.check(&issue(&t.key, &c, Some(&form)).unwrap(), &helper, &["file.read"], NOW).is_ok());
    }
    assert_eq!(t.check(&issue(&t.key, &c, None).unwrap(), &helper, &["file.read"], NOW), Err(Refused::Hardware));
    let wrong: Signature = Hw::from_slice(&[7; 32]).unwrap().sign(&signing_input(&c));
    assert_eq!(t.check(&issue(&t.key, &c, Some(&wrong.to_bytes())).unwrap(), &helper, &["file.read"], NOW), Err(Refused::Hardware));
    let std = issue(&t.key, &c, Some(&sig.to_bytes())).unwrap();
    t.revoked.push(c.grant_id);
    assert_eq!(t.check(&std, &helper, &["file.read"], NOW), Err(Refused::Revoked));
    t.revoked.clear();
    t.epoch = 2;
    assert_eq!(t.check(&std, &helper, &["file.read"], NOW), Err(Refused::Revoked));
}

#[test]
fn a_proof_fits_one_connection_only() {
    let t = Phone::new(1);
    let helper = SigningKey::from_bytes(&[2; 32]);
    let token = issue(&t.key, &t.claims(&helper, &["screen.view"], false), None).unwrap();
    let o = Opening { token: &token, challenge: &[4; 32], session_id: &[5; 16], binding: &[6; 32] };
    let p = o.prove(&helper);
    assert!(o.check_proof(&pk(&helper), &p).is_ok());
    for other in [Opening { binding: &[7; 32], ..o }, Opening { challenge: &[7; 32], ..o }, Opening { session_id: &[7; 16], ..o }, Opening { token: b"other", ..o }] {
        assert_eq!(other.check_proof(&pk(&helper), &p), Err(Refused::Proof));
        assert_eq!(other.check_code("493027", &o.code_mac("493027")), Err(Refused::Code));
    }
    assert!(o.check_code("493027", &o.code_mac("493027")).is_ok());
    assert_eq!(o.check_code("493028", &o.code_mac("493027")), Err(Refused::Code));
}

#[test]
fn reads_the_fingerprint_from_sdp() {
    let sdp = format!("v=0\r\na=fingerprint:sha-256 {}\r\n", ["AB"; 32].join(":"));
    assert_eq!(fingerprint(&sdp), Some([0xab; 32]));
    assert_eq!(fingerprint("v=0\r\na=fingerprint:sha-1 AB:CD\r\n"), None);
    let _: BTreeMap<String, Limits> = BTreeMap::new();
}

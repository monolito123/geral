use circle_proto::{frame::*, ids, invite, kind, location::*, pb, Body, Message};

#[test]
fn positions_survive_packing() {
    let me = [3; 16];
    let pts: Vec<Point> = (0..128).map(|i| Point {
        seq: 900 + i, t: 1_798_500_000_000 + i * 2000, lat_e7: -235_505_000 + (i as i32 * 137) % 9000 - 4000, lon_e7: -466_333_000 - i as i32 * 911,
        acc_dm: 60 + i as u32, speed_cms: i as u32 * 10, activity: (i % 6) as u32,
    }).collect();
    let b = pack(&me, &pts, 80, 1, 30, false);
    assert_eq!(unpack(&b).unwrap(), (me, pts.clone()));
    assert!(b.encoded_len() < 1500, "{} bytes", b.encoded_len());
    let mut short = b.clone();
    short.acc_dm.pop();
    assert!(unpack(&short).is_none());
    let mut far = b.clone();
    far.dlat_e7[0] = 900_000_001;
    assert!(unpack(&far).is_none());
    assert_eq!(unpack(&pack(&me, &[], 0, 0, 30, false)).unwrap().1, vec![]);
}

#[test]
fn block_pieces_check_their_header() {
    let data = vec![7u8; BULK_DATA];
    let b = Bulk { tag: bulk_tag(&[1; 16]), index: 9, offset: 16_368, last: true, ok: true, data: &data };
    let raw = b.encode();
    assert_eq!(raw.len(), 16_384);
    assert_eq!(Bulk::decode(&raw).unwrap(), b);
    assert!(Bulk::decode(&raw[..raw.len() - 1]).is_none());
    assert!(Bulk::decode(&[0; 15]).is_none());
}

#[test]
fn an_invitation_opens_only_with_its_secret() {
    let i = pb::Invite { circle_id: vec![1; 16], circle_name: "Família".into(), inviter_name: "Ana".into(), user_pk: vec![2; 32], sign_pk: vec![3; 32],
        relays: vec!["wss://relay.example".into()], lan: vec![], secret: ids::random::<32>().to_vec(), until_ms: 5, in_person: true, own_phone: false };
    let link = invite::to_link(&i);
    assert_eq!(invite::from_link(&link).unwrap(), i);
    assert!(link.len() < 300, "{} characters fit a QR code", link.len());
    assert!(invite::from_link("circle1://join#AAAA").is_none() && invite::from_link("https://example.com").is_none());
    let (host, guest) = (invite::Shared::of(&i), invite::Shared::of(&i));
    let e = pb::Envelope::new(None, 1_798_500_000_000, 60, Body::Ring(pb::Ring { on: true, for_s: 1, flash: false }));
    let f = guest.seal([8; 16], false, &e);
    assert_eq!(host.open(false, &f).unwrap(), e);
    assert!(host.open(true, &f).is_none(), "a message cannot be sent back to its author");
    assert!(invite::Shared::new(&[0; 32], &i.circle_id).open(false, &f).is_none());
    let mut other = f.clone();
    other.from_dev = vec![9; 16];
    assert!(host.open(false, &other).is_none(), "the sender's id is covered");
}

#[test]
fn small_things() {
    let sdp = "v=0\r\n".repeat(400);
    assert_eq!(inflate(&deflate(&sdp)).unwrap(), sdp);
    assert!(inflate(&deflate(&"x".repeat(200_000))).is_none(), "a compression bomb is refused");
    let (a, b) = (ids::uuid7(1000), ids::uuid7(1001));
    assert!(a < b && a[6] >> 4 == 7 && a[8] >> 6 == 2);
    let e = pb::Envelope::new(None, 1_000_000, 60, Body::Ring(Default::default()));
    assert!(!e.expired(1_000_000 + 600_000) && e.expired(1_000_000 + 60_000 + 600_001));
    assert_eq!(kind(e.body.as_ref().unwrap()), 70);
    let f = pb::Frame { version: 1, ct: vec![1; 10], ..Default::default() };
    assert_eq!(with_len(&f)[..4], (f.encoded_len() as u32).to_be_bytes());
}

//! The membership log must give every phone the same circle, also when admins act at the same time.
use circle_proto::{ids, log::*, pb, pb::log_body as op, pb::log_body::Op, sign, Id};
use ed25519_dalek::SigningKey;

struct Person { user: SigningKey, phone: SigningKey }
impl Person {
    fn new() -> Self { Self { user: SigningKey::from_bytes(&ids::random()), phone: SigningKey::from_bytes(&ids::random()) } }
    fn cert_for(&self, phone: &SigningKey) -> pb::SignedCert { sign::make_cert(&self.user, phone, [7; 32], &[4; 65], "android", "Phone", 0, 1) }
    fn cert(&self) -> pb::SignedCert { self.cert_for(&self.phone) }
    fn id(&self) -> Id { ids::user_id(&self.user.verifying_key().to_bytes()) }
    fn dev(&self) -> Id { ids::device_id(&self.phone.verifying_key().to_bytes()) }
    fn add(&self, name: &str, role: pb::Role) -> Op {
        Op::MemberAdd(op::MemberAdd { cert: Some(self.cert()), display_name: name.into(), role: role as i32, fallback_key: vec![1; 32], inbox_pk: vec![2; 32] })
    }
}
fn genesis(p: &Person) -> Vec<Entry> {
    vec![Entry::write(&p.phone, None, 1, Op::Genesis(op::Genesis { salt: vec![9; 16], name: "Home".into(), cert: Some(p.cert()), display_name: "Ana".into(), relays: vec!["wss://a".into()] }))]
}
fn put(log: &mut Vec<Entry>, by: &Person, op: Op) -> State {
    let (e, s) = append(&by.phone, log, 5, op).unwrap();
    log.push(e);
    s
}
fn remove(p: &Person) -> Op { Op::MemberRemove(p.id().to_vec()) }

#[test]
fn a_circle_grows_and_shrinks() {
    let (ana, bruno, carla) = (Person::new(), Person::new(), Person::new());
    let mut log = genesis(&ana);
    let s = resolve(&log).unwrap();
    assert_eq!((s.epoch, s.name.as_str(), s.is_admin(&ana.id())), (1, "Home", true));
    assert_eq!(s.circle_id.to_vec(), log[0].hash[..16].to_vec());
    put(&mut log, &ana, bruno.add("Bruno", pb::Role::Member));
    let s = put(&mut log, &ana, carla.add("Carla", pb::Role::Member));
    assert_eq!((s.members.len(), s.devices.len(), s.epoch), (3, 3, 3));
    // A member cannot add, remove or promote, but may leave without asking.
    assert_eq!(append(&bruno.phone, &log, 9, Person::new().add("X", pb::Role::Member)).unwrap_err(), LogError::NotAllowed);
    assert_eq!(append(&bruno.phone, &log, 9, remove(&carla)).unwrap_err(), LogError::NotAllowed);
    let promote = Op::Role(op::RoleSet { user_id: bruno.id().to_vec(), role: pb::Role::Admin as i32 });
    assert_eq!(append(&bruno.phone, &log, 9, promote.clone()).unwrap_err(), LogError::NotAllowed);
    let s = put(&mut log, &bruno, remove(&bruno));
    assert_eq!((s.members.len(), s.epoch), (2, 4));
    assert!(s.gone_devices.contains(&bruno.dev()));
    assert_eq!(append(&bruno.phone, &log, 9, Op::Rename("mine".into())).unwrap_err(), LogError::NotAllowed);
    // The last admin leaves: the longest-standing member takes over.
    let s = put(&mut log, &ana, remove(&ana));
    assert!(s.is_admin(&carla.id()) && s.members.len() == 1);
}

#[test]
fn a_second_phone_needs_the_persons_own_key() {
    let (ana, bruno) = (Person::new(), Person::new());
    let mut log = genesis(&ana);
    put(&mut log, &ana, bruno.add("Bruno", pb::Role::Member));
    let tablet = SigningKey::from_bytes(&[5; 32]);
    let add = |cert| Op::DeviceAdd(op::DeviceAdd { cert: Some(cert), fallback_key: vec![1; 32], inbox_pk: vec![2; 32] });
    let s = put(&mut log, &bruno, add(bruno.cert_for(&tablet)));
    assert_eq!(s.devices.len(), 3);
    // Bruno cannot slip in a phone in Ana's name, because only Ana's key can certify it.
    let mut forged = bruno.cert_for(&SigningKey::from_bytes(&[6; 32]));
    let mut inner = <pb::DeviceCert as circle_proto::Message>::decode(forged.cert.as_slice()).unwrap();
    inner.user_pk = ana.user.verifying_key().to_bytes().to_vec();
    forged.cert = circle_proto::Message::encode_to_vec(&inner);
    assert_eq!(append(&bruno.phone, &log, 9, add(forged)).unwrap_err(), LogError::NotAllowed);
    // A revoked phone is out for good and may not write any more.
    let s = put(&mut log, &bruno, Op::DeviceRevoke(ids::device_id(&tablet.verifying_key().to_bytes()).to_vec()));
    assert_eq!(s.devices.len(), 2);
    assert_eq!(append(&tablet, &log, 9, Op::Rename("x".into())).unwrap_err(), LogError::NotAllowed);
    assert_eq!(append(&bruno.phone, &log, 9, add(bruno.cert_for(&tablet))).unwrap_err(), LogError::NotAllowed);
}

/// Three admins act without hearing from each other; then every phone receives everything in a different order.
#[test]
fn removals_win_and_every_order_agrees() {
    let (ana, bruno, carla, dora, eve) = (Person::new(), Person::new(), Person::new(), Person::new(), Person::new());
    let mut base = genesis(&ana);
    put(&mut base, &ana, bruno.add("Bruno", pb::Role::Admin));
    put(&mut base, &ana, carla.add("Carla", pb::Role::Admin));
    put(&mut base, &ana, dora.add("Dora", pb::Role::Member));
    let branch = |who: &Person, ops: Vec<Op>| { let mut l = base.clone(); for o in ops { put(&mut l, who, o); } l[base.len()..].to_vec() };

    // Ana removes Bruno while Bruno adds Eve and removes Ana. Ana is senior: Bruno goes, and so does what he did meanwhile.
    let a = branch(&ana, vec![Op::Rename("Family".into()), remove(&bruno)]);
    let b = branch(&bruno, vec![eve.add("Eve", pb::Role::Admin), remove(&ana)]);
    // Carla promotes Bruno and Dora at the same time: the promotion of Bruno is lost, Dora's stays.
    let promote = |p: &Person| Op::Role(op::RoleSet { user_id: p.id().to_vec(), role: pb::Role::Admin as i32 });
    let c = branch(&carla, vec![promote(&dora), promote(&bruno)]);
    let all: Vec<Entry> = base.iter().chain(&a).chain(&b).chain(&c).cloned().collect();
    let want = resolve(&all).unwrap();
    assert_eq!(want.members.keys().copied().collect::<std::collections::BTreeSet<_>>(), [ana.id(), carla.id(), dora.id()].into());
    assert!(want.is_admin(&dora.id()) && want.name == "Family");
    assert!(!want.devices.contains_key(&eve.dev()) && !want.devices.contains_key(&bruno.dev()));
    for i in 0..60u64 {
        let mut mixed = all.clone();
        mixed.sort_by_key(|e| ids::sha256(&[&i.to_be_bytes(), &e.hash]));
        assert_eq!(resolve(&mixed).unwrap(), want);
    }
    // The next entry joins all branches again.
    let (e, s) = append(&ana.phone, &all, 9, Op::Rename("One".into())).unwrap();
    assert_eq!((e.body.parents.len(), s.heads.len(), s.name.as_str()), (3, 1, "One"));
}

#[test]
fn a_removed_admin_cannot_write_into_the_past() {
    let (ana, bruno, eve) = (Person::new(), Person::new(), Person::new());
    let mut log = genesis(&ana);
    put(&mut log, &ana, bruno.add("Bruno", pb::Role::Admin));
    let before = log.clone();
    put(&mut log, &ana, remove(&bruno));
    let mut late = before;                                                          // Bruno pretends not to know
    let (e, _) = append(&bruno.phone, &late, 9, eve.add("Eve", pb::Role::Member)).unwrap();
    late.push(e.clone());
    log.push(e);
    let s = resolve(&log).unwrap();
    assert_eq!(s.members.len(), 1);
}

#[test]
fn damaged_entries_change_nothing() {
    let (ana, bruno) = (Person::new(), Person::new());
    let mut log = genesis(&ana);
    put(&mut log, &ana, bruno.add("Bruno", pb::Role::Member));
    let good = resolve(&log).unwrap();
    let mut wrong_sig = Entry::write(&ana.phone, Some(&good), 9, Op::Rename("Evil".into()));
    wrong_sig.sig[0] ^= 1;
    let mut lying_counter = Entry::write(&ana.phone, Some(&State { lamport: 90, ..good.clone() }), 9, Op::Rename("Evil".into()));
    lying_counter.hash = ids::sha256(&[&lying_counter.signed]);
    let orphan = Entry::write(&ana.phone, Some(&State { heads: vec![[1; 32]], ..good.clone() }), 9, Op::Rename("Evil".into()));
    for bad in [wrong_sig, lying_counter, orphan] {
        let mut l = log.clone();
        l.push(bad);
        assert_eq!(resolve(&l).unwrap().name, "Home");
    }
    assert_eq!(resolve(&log[1..]).unwrap_err(), LogError::NoGenesis);
    assert_eq!(Entry::parse(&pb::CircleEntry { signed: vec![1, 2, 3], sig: vec![0; 64], epoch_secret: vec![] }).unwrap_err(), LogError::BadEntry);
    let e = Entry::parse(&log[1].wire()).unwrap();
    assert_eq!((e.hash, e.op_name()), (log[1].hash, "member_add"));
}

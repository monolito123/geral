//! Frames as Nostr events. Relays see single-use keys, a weekly inbox key and padded ciphertext.
use base64::{engine::general_purpose::STANDARD as B64, Engine};
use circle_proto::{ids, pb::Frame, Message};
use nostr::prelude::{nip44, Event, EventBuilder, EventId, FinalizeEvent, FinalizeUnsignedEvent, Keys, Kind, PublicKey, Tag, Timestamp, UnsignedEvent};

pub const MAILBOX: u16 = 1059;
pub const LIVE: u16 = 21059;
pub const SLOT: u16 = 30078;
pub const DELETE: u16 = 5;
const SEAL: u16 = 13;
const RUMOR: u16 = 78;
/// Wraps are dated back by up to two days, so relays cannot tell when a message was written.
pub const BACKDATE_S: u64 = 48 * 3600;
pub const MAIL_KEEP_S: u64 = 9 * 86_400;
pub const SLOT_KEEP_S: u64 = 3 * 86_400;

fn seal(from: &Keys, to: &PublicKey, frame: &Frame) -> Option<Event> {
    let rumor = EventBuilder::new(Kind::from(RUMOR), B64.encode(frame.encode_to_vec())).finalize_unsigned(from.public_key());
    let content = nip44::encrypt(from.secret_key(), to, rumor.as_json(), nip44::Version::V2).ok()?;
    let back = u64::from_be_bytes(ids::random()) % BACKDATE_S;
    EventBuilder::new(Kind::from(SEAL), content).custom_created_at(Timestamp::from(Timestamp::now().as_secs() - back)).finalize(from).ok()
}

fn wrap(kind: u16, from: &Keys, to: &PublicKey, frame: &Frame, now_s: u64) -> Option<Event> {
    let once = Keys::generate();
    let content = nip44::encrypt(once.secret_key(), to, seal(from, to, frame)?.as_json(), nip44::Version::V2).ok()?;
    let mut b = EventBuilder::new(Kind::from(kind), content).tag(Tag::public_key(*to));
    if kind == MAILBOX {
        let at = now_s - u64::from_be_bytes(ids::random()) % BACKDATE_S;
        b = b.custom_created_at(Timestamp::from(at)).tag(Tag::expiration(Timestamp::from(at + MAIL_KEEP_S)));
    } else {
        b = b.custom_created_at(Timestamp::from(now_s));
    }
    b.finalize(&once).ok()
}
/// Waits on relays until the receiver has read it, nine days at most.
pub fn mail(from: &Keys, to: &PublicKey, frame: &Frame, now_s: u64) -> Option<Event> { wrap(MAILBOX, from, to, frame, now_s) }
/// Passed on at once or not at all.
pub fn live(from: &Keys, to: &PublicKey, frame: &Frame, now_s: u64) -> Option<Event> { wrap(LIVE, from, to, frame, now_s) }

/// Opens both kinds and tells when the message was written. The library's own function refuses the live one.
pub fn open(inbox: &Keys, e: &Event) -> Option<(Frame, u64)> {
    if !matches!(e.kind.as_u16(), MAILBOX | LIVE) || e.verify().is_err() { return None }
    let seal = Event::from_json(nip44::decrypt(inbox.secret_key(), &e.pubkey, &e.content).ok()?).ok()?;
    if seal.kind.as_u16() != SEAL || seal.verify().is_err() { return None }
    let rumor = UnsignedEvent::from_json(nip44::decrypt(inbox.secret_key(), &seal.pubkey, &seal.content).ok()?).ok()?;
    if rumor.kind.as_u16() != RUMOR || rumor.pubkey != seal.pubkey { return None }
    Some((Frame::decode(B64.decode(rumor.content.as_bytes()).ok()?.as_slice()).ok()?, rumor.created_at.as_secs()))
}

/// The last known position: one event that replaces itself.
pub fn slot(key: &Keys, name: &str, frame: &Frame, now_s: u64) -> Option<Event> {
    let content = nip44::encrypt(key.secret_key(), &key.public_key(), B64.encode(frame.encode_to_vec()), nip44::Version::V2).ok()?;
    EventBuilder::new(Kind::from(SLOT), content).tag(Tag::identifier(name)).tag(Tag::expiration(Timestamp::from(now_s + SLOT_KEEP_S)))
        .custom_created_at(Timestamp::from(now_s)).finalize(key).ok()
}
pub fn open_slot(key: &Keys, e: &Event) -> Option<Frame> {
    if e.kind.as_u16() != SLOT || e.pubkey != key.public_key() || e.verify().is_err() { return None }
    Frame::decode(B64.decode(nip44::decrypt(key.secret_key(), &key.public_key(), &e.content).ok()?).ok()?.as_slice()).ok()
}

/// Asks relays to forget mail that has been read.
pub fn delete(inbox: &Keys, events: &[EventId], now_s: u64) -> Option<Event> {
    EventBuilder::new(Kind::from(DELETE), "").tags(events.iter().map(|id| Tag::event(*id))).tag(Tag::parse(["k", "1059"]).ok()?)
        .custom_created_at(Timestamp::from(now_s)).finalize(inbox).ok()
}

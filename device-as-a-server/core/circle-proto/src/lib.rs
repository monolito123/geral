//! circle/1 on the wire: messages, identifiers, signatures, capability tokens, the membership log.
//! Nothing here does I/O or keeps state, so every rule can be tested with plain values.
pub mod pb {
    #![allow(clippy::all)]
    include!(concat!(env!("OUT_DIR"), "/circle.v1.rs"));
}
pub mod frame;
pub mod ids;
pub mod invite;
pub mod location;
pub mod log;
pub mod safety;
pub mod sign;
pub mod token;

pub use ids::Id;
pub use pb::envelope::Body;
pub use prost::Message;

/// Protocol version carried in every frame, mDNS record and TLS handshake.
pub const VERSION: u32 = 1;
pub const ALPN: &[u8] = b"circle/1";

impl pb::Envelope {
    pub fn new(circle: Option<Id>, now_ms: u64, ttl_s: u32, body: Body) -> Self {
        Self {
            msg_id: ids::uuid7(now_ms).to_vec(),
            circle_id: circle.map(|c| c.to_vec()).unwrap_or_default(),
            sent_ms: now_ms,
            ttl_s,
            reply_to: vec![],
            body: Some(body),
        }
    }
    pub fn id(&self) -> Option<Id> {
        self.msg_id.as_slice().try_into().ok()
    }
    /// Ten minutes of tolerance, because the two phones' clocks may differ.
    pub fn expired(&self, now_ms: u64) -> bool {
        self.ttl_s > 0 && now_ms > self.sent_ms + self.ttl_s as u64 * 1000 + 600_000
    }
}

/// Field number of the message inside an envelope. Stored in the outbox and used in the audit log.
pub fn kind(body: &Body) -> u32 {
    use Body::*;
    match body {
        CircleEntry(_) => 10, GroupKey(_) => 11, Endpoints(_) => 12, Receipt(_) => 13, AuditHead(_) => 14,
        Telegram(_) => 15, JoinRequest(_) => 16, JoinReply(_) => 17,
        Location(_) => 20, Live(_) => 21, HistoryWant(_) => 22, HistoryHave(_) => 23, Place(_) => 24,
        PlaceEvent(_) => 25, Trip(_) => 26, HistoryPurge(_) => 27, PlaceWatch(_) => 28, Sharing(_) => 29,
        Health(_) => 30, Sos(_) => 31, SosReply(_) => 32, CheckIn(_) => 33, Escort(_) => 34, IceCard(_) => 35, SosClip(_) => 36,
        SessionRequest(_) => 40, SessionGrant(_) => 41, SessionOpen(_) => 42, SessionReady(_) => 43, SessionEnd(_) => 44,
        Signal(_) => 45, SupportHello(_) => 46,
        CatalogQuery(_) => 50, CatalogPage(_) => 51, FileOp(_) => 52, FileOpResult(_) => 53, BlockRequest(_) => 54,
        TransferOffer(_) => 55, TransferReply(_) => 56, PreviewRequest(_) => 57, AppList(_) => 58,
        Clip(_) => 60, Url(_) => 61, Notif(_) => 62, NotifAction(_) => 63, SmsPage(_) => 64, SmsSend(_) => 65,
        Ring(_) => 70, Lock(_) => 71, VaultWipe(_) => 72, Diag(_) => 73, Setting(_) => 74, SettingResult(_) => 75,
        Input(_) => 80, Stroke(_) => 81, MediaControl(_) => 82,
    }
}

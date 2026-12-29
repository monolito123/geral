//! How frames and file blocks are laid out on each route.
use crate::pb;
use prost::Message;

/// Largest frame on a direct link. Longer data travels as file blocks.
pub const MAX_DIRECT: usize = 256 * 1024;
/// Largest protobuf Envelope that still fits a relay event after three layers of wrapping.
pub const MAX_RELAY_BODY: usize = 5_200;
pub const MAX_PUSH: usize = 2_800;

/// Short name of a sealed frame. The same bytes arrive again on every retry, but can be opened only once.
pub fn mark(f: &pb::Frame) -> crate::Id { crate::ids::sha256(&[&f.ct])[..16].try_into().unwrap() }

/// QUIC control stream: 4-byte big-endian length, then the frame.
pub fn with_len(f: &pb::Frame) -> Vec<u8> {
    let mut out = (f.encoded_len() as u32).to_be_bytes().to_vec();
    f.encode(&mut out).expect("a Vec never runs out of room");
    out
}

/// One piece of a file block on a DataChannel: 16-byte header, then up to 16,368 bytes.
#[derive(Clone, Debug, PartialEq)]
pub struct Bulk<'a> { pub tag: u32, pub index: u32, pub offset: u32, pub last: bool, pub ok: bool, pub data: &'a [u8] }
pub const BULK_HEADER: usize = 16;
pub const BULK_DATA: usize = 16_368;

impl<'a> Bulk<'a> {
    pub fn encode(&self) -> Vec<u8> {
        let mut b = Vec::with_capacity(BULK_HEADER + self.data.len());
        b.extend(self.tag.to_be_bytes());
        b.extend(self.index.to_be_bytes());
        b.extend(self.offset.to_be_bytes());
        b.extend((self.data.len() as u16).to_be_bytes());
        b.push(self.last as u8 | (!self.ok as u8) << 1);
        b.push(0);
        b.extend(self.data);
        b
    }
    pub fn decode(b: &'a [u8]) -> Option<Self> {
        if b.len() < BULK_HEADER || b.len() > BULK_HEADER + BULK_DATA || b[15] != 0 || b[14] > 3 { return None }
        let n = |i: usize| u32::from_be_bytes(b[i..i + 4].try_into().unwrap());
        let data = &b[BULK_HEADER..];
        if u16::from_be_bytes([b[12], b[13]]) as usize != data.len() { return None }
        Some(Self { tag: n(0), index: n(4), offset: n(8), last: b[14] & 1 != 0, ok: b[14] & 2 == 0, data })
    }
}
/// Short name of a transfer inside bulk headers.
pub fn bulk_tag(transfer_id: &[u8]) -> u32 {
    u32::from_be_bytes(crate::ids::sha256(&[transfer_id])[..4].try_into().unwrap())
}

/// Offers and answers travel compressed: Chromium's 5 KB of SDP shrinks to about 1.5 KB.
pub fn deflate(s: &str) -> Vec<u8> { miniz_oxide::deflate::compress_to_vec(s.as_bytes(), 9) }
pub fn inflate(b: &[u8]) -> Option<String> {
    String::from_utf8(miniz_oxide::inflate::decompress_to_vec_with_limit(b, 128 * 1024).ok()?).ok()
}

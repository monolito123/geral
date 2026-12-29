//! Cuts sealed frames to the size of one Bluetooth write and puts them together again.
pub const MAX: usize = 4096;
const LAST: u16 = 0x8000;

/// `mtu`: bytes that fit into one write, usually the negotiated MTU minus three.
pub fn split(frame: &[u8], mtu: usize) -> Option<Vec<Vec<u8>>> {
    if frame.is_empty() || frame.len() > MAX || mtu < 20 { return None }
    let n = frame.len().div_ceil(mtu - 2);
    Some(frame.chunks(mtu - 2).enumerate().map(|(i, c)| { let h = i as u16 | if i + 1 == n { LAST } else { 0 }; [&h.to_be_bytes()[..], c].concat() }).collect())
}
/// One per connection. A missing piece throws the message away; the sender repeats it.
#[derive(Default)]
pub struct Joiner { buf: Vec<u8>, next: u16 }
impl Joiner {
    pub fn push(&mut self, piece: &[u8]) -> Option<Vec<u8>> {
        let (h, data) = piece.split_first_chunk::<2>()?;
        let h = u16::from_be_bytes(*h);
        if h & !LAST == 0 { *self = Self::default(); }
        if h & !LAST != self.next || self.buf.len() + data.len() > MAX { *self = Self { buf: vec![], next: u16::MAX }; return None }
        self.buf.extend(data);
        self.next += 1;
        (h & LAST != 0).then(|| std::mem::take(self).buf)
    }
}

use crate::{api::*, links::Conn, node::*, recv::Via};
use circle_crypto::nostr::prelude::Keys;
use circle_proto::{pb, Id};
use std::sync::Arc;
impl Node {
    pub(crate) async fn serve_block(&self, _c: &Arc<Conn>, _r: pb::BlockRequest) -> Option<Vec<u8>> { None }
    pub(crate) fn conn_up(&self, _c: &Arc<Conn>) {}
    pub(crate) fn conn_down(&self, _c: &Arc<Conn>) {}
    pub(crate) fn supporting(&self) -> bool { false }
    pub(crate) fn take_support(&self, _f: &pb::Frame, _v: &Via) -> Res<()> { Err(denied("unknown key")) }
    pub(crate) fn support_wants(&self, _r: &mut Vec<(String, u64)>, _k: &mut Vec<Keys>) {}
    pub(crate) fn end_sessions_with(&self, _d: &Id, _r: &str) {}
    pub(crate) fn telegram_sos(&self, _k: Id, _open: bool) {}
    pub(crate) fn telegram_move(&self, _k: Id) {}
    pub(crate) fn telegram_sound(&self, _k: Id, _opus: Vec<u8>) {}
    pub(crate) fn beacon_sos(&self) {}
}

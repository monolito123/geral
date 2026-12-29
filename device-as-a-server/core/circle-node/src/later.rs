use crate::{api::*, links::Conn, node::*, recv::{Msg, Via}, people::*};
use circle_crypto::nostr::prelude::Keys;
use circle_proto::{pb, Id};
use circle_store::Db;
use std::sync::Arc;
impl Node {
    pub(crate) async fn serve_block(&self, _c: &Arc<Conn>, _r: pb::BlockRequest) -> Option<Vec<u8>> { None }
    pub(crate) fn conn_up(&self, _c: &Arc<Conn>) {}
    pub(crate) fn conn_down(&self, _c: &Arc<Conn>) {}
    pub(crate) fn supporting(&self) -> bool { false }
    pub(crate) fn take_support(&self, _f: &pb::Frame, _v: &Via) -> Res<()> { Err(denied("unknown key")) }
    pub(crate) fn support_wants(&self, _r: &mut Vec<(String, u64)>, _k: &mut Vec<Keys>) {}
    pub(crate) fn greet(&self, _t: &Db, _fx: &mut Fx, _c: &Id, _d: &Id) -> Res<()> { Ok(()) }
    pub(crate) fn announce_sharing(&self, _t: &Db, _fx: &mut Fx, _u: Option<&Id>, _b: bool) -> Res<()> { Ok(()) }
    pub(crate) fn publish_slots(&self, _now: bool) {}
    pub(crate) fn end_sessions_with(&self, _d: &Id, _r: &str) {}
    pub(crate) fn _unused(&self, _m: &Msg, _s: Sharing) {}
}

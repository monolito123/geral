use crate::{links::Conn, node::*};
use circle_proto::Id;
use std::sync::Arc;
impl Node {
    pub(crate) fn conn_up(&self, _c: &Arc<Conn>) {}
    pub(crate) fn telegram_sos(&self, _k: Id, _open: bool) {}
    pub(crate) fn telegram_move(&self, _k: Id) {}
    pub(crate) fn telegram_sound(&self, _k: Id, _opus: Vec<u8>) {}
    pub(crate) fn beacon_sos(&self) {}
}

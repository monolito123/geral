//! Client of the push gateway. The gateway learns a sealed handle and a sealed frame, nothing else.
use crate::{dial::Web, http, NetError, Result};
use base64::{engine::general_purpose::STANDARD as B64, Engine};
use circle_crypto::handle::{Class, KeysReply, TurnReply, TurnRequest, WakeRequest};
use std::time::Duration;

const LIMIT: Duration = Duration::from_secs(10);

#[derive(Debug, PartialEq, Eq, Clone, Copy)]
pub enum Woken { Sent, HandleDead, SlowDown }

pub async fn wake(web: &Web, base: &str, handle: &[u8], class: Class, frame: &[u8], collapse: Option<&str>, ttl_s: u32) -> Result<Woken> {
    let r = WakeRequest { handle: B64.encode(handle), class, frame: B64.encode(frame), collapse: collapse.map(Into::into), ttl_s };
    match http::post_json(web, &format!("{base}/v1/wake"), &r, LIMIT).await?.status {
        202 => Ok(Woken::Sent), 410 | 403 => Ok(Woken::HandleDead), 429 => Ok(Woken::SlowDown), n => Err(NetError::Refused(n.to_string())),
    }
}
pub async fn turn(web: &Web, base: &str, handle: &[u8]) -> Result<TurnReply> {
    let r = http::post_json(web, &format!("{base}/v1/turn"), &TurnRequest { handle: B64.encode(handle) }, LIMIT).await?;
    if r.status != 200 { return Err(NetError::Refused(r.status.to_string())) }
    serde_json::from_slice(&r.body).map_err(|e| NetError::Refused(e.to_string()))
}
/// Current public key of the gateway, and the one that follows it.
pub async fn keys(web: &Web, base: &str) -> Result<([u8; 32], KeysReply)> {
    let r = http::send(web, "GET", &format!("{base}/v1/keys"), &[], vec![], LIMIT).await?;
    let k: KeysReply = serde_json::from_slice(&r.body).map_err(|e| NetError::Refused(e.to_string()))?;
    let pk = B64.decode(&k.current).ok().and_then(|b| b.try_into().ok()).ok_or(NetError::Refused("key".into()))?;
    Ok((pk, k))
}

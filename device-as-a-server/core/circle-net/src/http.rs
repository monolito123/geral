//! Just enough HTTP for the push gateway and Telegram: one request, one bounded answer.
use crate::{dial::{Url, Web}, NetError, Result};
use http_body_util::{BodyExt, Full, Limited};
use hyper::{body::Bytes, Request};
use hyper_util::rt::TokioIo;
use std::time::Duration;

const MAX_REPLY: usize = 4 << 20;

#[derive(Debug, Clone)]
pub struct Reply { pub status: u16, pub retry_after: Option<u64>, pub body: Vec<u8> }

pub async fn send(web: &Web, method: &str, url: &str, headers: &[(&str, &str)], body: Vec<u8>, limit: Duration) -> Result<Reply> {
    let u = Url::parse(url).ok_or(NetError::Address)?;
    let go = async {
        let io = TokioIo::new(web.open(&u).await?);
        let fail = |e: hyper::Error| NetError::Io(std::io::Error::other(e));
        let (mut tx, conn) = hyper::client::conn::http1::handshake(io).await.map_err(fail)?;
        let conn = tokio::spawn(conn);
        let mut r = Request::builder().method(method).uri(&u.path).header("host", if u.port == 443 { u.host.clone() } else { format!("{}:{}", u.host, u.port) }).header("connection", "close");
        for (k, v) in headers { r = r.header(*k, *v); }
        let answer = tx.send_request(r.body(Full::new(Bytes::from(body))).map_err(|_| NetError::Address)?).await.map_err(fail)?;
        let status = answer.status().as_u16();
        let retry_after = answer.headers().get("retry-after").and_then(|v| v.to_str().ok()?.parse().ok());
        let body = Limited::new(answer.into_body(), MAX_REPLY).collect().await.map_err(|_| NetError::TooLarge)?.to_bytes().to_vec();
        conn.abort();
        Ok(Reply { status, retry_after, body })
    };
    tokio::time::timeout(limit, go).await.map_err(|_| NetError::Unreachable(u.host.clone()))?
}
pub async fn post_json(web: &Web, url: &str, body: &impl serde::Serialize, limit: Duration) -> Result<Reply> {
    send(web, "POST", url, &[("content-type", "application/json")], serde_json::to_vec(body).expect("plain data"), limit).await
}

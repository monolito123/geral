//! A web server that records what it was asked and answers from a script. Plays Apple, Google, Telegram and the gateway.
use http_body_util::{BodyExt, Full};
use hyper::{body::{Bytes, Incoming}, service::service_fn, Request, Response};
use hyper_util::rt::TokioIo;
use parking_lot::Mutex;
use std::{convert::Infallible, future::Future, pin::Pin, sync::Arc};
use tokio::net::TcpListener;

#[derive(Clone, Debug)]
pub struct Asked { pub method: String, pub path: String, pub headers: Vec<(String, String)>, pub body: Vec<u8> }
impl Asked {
    pub fn json(&self) -> serde_json::Value { serde_json::from_slice(&self.body).unwrap_or_default() }
    pub fn header(&self, k: &str) -> Option<&str> { self.headers.iter().find(|h| h.0 == k).map(|h| h.1.as_str()) }
}
pub type Reply = Pin<Box<dyn Future<Output = (u16, String)> + Send>>;
#[derive(Clone)]
pub struct Server { pub url: String, log: Arc<Mutex<Vec<Asked>>> }

impl Server {
    pub async fn start(f: impl Fn(Asked) -> Reply + Send + Sync + 'static) -> Self {
        let l = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let s = Self { url: format!("http://{}", l.local_addr().unwrap()), log: Arc::default() };
        let (log, f) = (s.log.clone(), Arc::new(f));
        tokio::spawn(async move {
            while let Ok((c, _)) = l.accept().await {
                let (log, f) = (log.clone(), f.clone());
                tokio::spawn(hyper::server::conn::http1::Builder::new().serve_connection(TokioIo::new(c), service_fn(move |r: Request<Incoming>| {
                    let (log, f) = (log.clone(), f.clone());
                    async move {
                        let (p, b) = r.into_parts();
                        let a = Asked { method: p.method.to_string(), path: p.uri.path().to_string(), headers: p.headers.iter().map(|(k, v)| (k.to_string(), v.to_str().unwrap_or("").to_string())).collect(), body: b.collect().await.map(|b| b.to_bytes().to_vec()).unwrap_or_default() };
                        log.lock().push(a.clone());
                        let (status, body) = f(a).await;
                        Ok::<_, Infallible>(Response::builder().status(status).body(Full::new(Bytes::from(body))).unwrap())
                    }
                })));
            }
        });
        s
    }
    pub fn asked(&self) -> Vec<Asked> { self.log.lock().clone() }
}

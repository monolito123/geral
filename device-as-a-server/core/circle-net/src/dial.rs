//! Outgoing connections. All addresses of a host are tried with a short head start each, so a broken IPv6 path costs
//! a quarter of a second and not a minute.
use crate::{NetError, Result};
use rustls::{pki_types::ServerName, ClientConfig, RootCertStore};
use std::{net::SocketAddr, sync::Arc, time::Duration};
use tokio::{io::{AsyncRead, AsyncWrite}, net::TcpStream, task::JoinSet, time::{sleep, timeout}};

pub trait Io: AsyncRead + AsyncWrite + Unpin + Send {}
impl<T: AsyncRead + AsyncWrite + Unpin + Send> Io for T {}
pub type Stream = Box<dyn Io>;

const HEAD_START: Duration = Duration::from_millis(250);
const LIMIT: Duration = Duration::from_secs(10);

/// How this phone reaches public servers. `plain` allows unencrypted addresses and exists for tests only.
#[derive(Clone)]
pub struct Web { tls: Arc<ClientConfig>, plain: bool }
impl Web {
    pub fn new(plain: bool) -> Self {
        let roots = RootCertStore { roots: webpki_roots::TLS_SERVER_ROOTS.to_vec() };
        let provider = Arc::new(rustls::crypto::aws_lc_rs::default_provider());
        let mut tls = ClientConfig::builder_with_provider(provider).with_safe_default_protocol_versions().expect("the provider knows TLS 1.3").with_root_certificates(roots).with_no_client_auth();
        tls.alpn_protocols = vec![b"http/1.1".to_vec()];
        Self { tls: Arc::new(tls), plain }
    }
    pub async fn open(&self, url: &Url) -> Result<Stream> {
        if !url.secure && !self.plain { return Err(NetError::Address) }
        let tcp = tcp(&url.host, url.port).await?;
        if !url.secure { return Ok(Box::new(tcp)) }
        let name = ServerName::try_from(url.host.clone()).map_err(|_| NetError::Address)?;
        let tls = timeout(LIMIT, tokio_rustls::TlsConnector::from(self.tls.clone()).connect(name, tcp)).await.map_err(|_| NetError::Unreachable(url.host.clone()))??;
        Ok(Box::new(tls))
    }
}

pub async fn tcp(host: &str, port: u16) -> Result<TcpStream> {
    let gone = || NetError::Unreachable(host.to_string());
    let mut addrs: Vec<SocketAddr> = timeout(LIMIT, tokio::net::lookup_host((host, port))).await.map_err(|_| gone())?.map_err(|_| gone())?.collect();
    let (v6, v4): (Vec<_>, Vec<_>) = addrs.drain(..).partition(|a| a.is_ipv6());
    let (mut v6, mut v4) = (v6.into_iter(), v4.into_iter());
    let mut set = JoinSet::new();
    for i in 0..8 {
        let Some(a) = (if i % 2 == 0 { v6.next().or_else(|| v4.next()) } else { v4.next().or_else(|| v6.next()) }) else { break };
        set.spawn(async move { sleep(HEAD_START * i).await; timeout(LIMIT, TcpStream::connect(a)).await });
    }
    while let Some(r) = set.join_next().await { if let Ok(Ok(Ok(s))) = r { let _ = s.set_nodelay(true); return Ok(s) } }
    Err(gone())
}

#[derive(Clone, Debug, PartialEq)]
pub struct Url { pub secure: bool, pub host: String, pub port: u16, pub path: String }
impl Url {
    pub fn parse(s: &str) -> Option<Self> {
        let (scheme, rest) = s.trim().split_once("://")?;
        let secure = match scheme.to_ascii_lowercase().as_str() { "https" | "wss" => true, "http" | "ws" => false, _ => return None };
        let (auth, path) = rest.find('/').map_or((rest, "/"), |i| rest.split_at(i));
        if auth.contains(['@', '?', '#', ' ']) || path.contains([' ', '\r', '\n']) { return None }
        let (host, port) = match auth.rsplit_once(':') { Some((h, p)) if !h.ends_with(':') && !p.ends_with(']') => (h, p.parse().ok()?), _ => (auth, if secure { 443 } else { 80 }) };
        let host = host.trim_matches(['[', ']']).to_ascii_lowercase();
        (!host.is_empty()).then(|| Self { secure, host, port, path: path.to_string() })
    }
}

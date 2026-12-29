//! Direct links between two phones in the same network: QUIC, or WebSocket over TLS where UDP is blocked.
//! Both sides show their device key itself instead of a certificate (RFC 7250), so there is nothing to parse and
//! nothing to trust but the key. The caller compares it with the circle before it reads a single message.
use crate::{NetError, Result};
use circle_proto::{pb, Message as _, ALPN};
use ed25519_dalek::SigningKey;
use futures_util::{stream::SplitSink, SinkExt, StreamExt};
use quinn::{Connection, Endpoint, RecvStream, SendStream, VarInt};
use rustls::{client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier}, crypto::{aws_lc_rs, verify_tls13_signature_with_raw_key, WebPkiSupportedAlgorithms}, pki_types::{CertificateDer, PrivateKeyDer, PrivatePkcs8KeyDer, ServerName, SubjectPublicKeyInfoDer, UnixTime}, server::danger::{ClientCertVerified, ClientCertVerifier}, sign::CertifiedKey, ClientConfig, DigitallySignedStruct, DistinguishedName, ServerConfig, SignatureScheme};
use std::{collections::HashMap, net::{IpAddr, Ipv4Addr, SocketAddr, UdpSocket}, sync::{atomic::{AtomicU32, Ordering}, Arc}, time::Duration};
use tokio::{net::{TcpListener, TcpStream}, sync::{mpsc, oneshot, Mutex}, time::timeout};
use tokio_tungstenite::{tungstenite::{protocol::WebSocketConfig, Message}, WebSocketStream};

pub const LABEL: &[u8] = b"EXPORTER-circle1-open";
const HELLO: Duration = Duration::from_secs(5);
/// One file block at most, plus its header.
const MAX_BLOCK: usize = 64 << 20;
const SPKI: [u8; 12] = [0x30, 0x2a, 0x30, 0x05, 0x06, 0x03, 0x2b, 0x65, 0x70, 0x03, 0x21, 0x00];
const PKCS8: [u8; 16] = [0x30, 0x2e, 0x02, 0x01, 0x00, 0x30, 0x05, 0x06, 0x03, 0x2b, 0x65, 0x70, 0x04, 0x22, 0x04, 0x20];

fn key_of(der: &[u8]) -> Option<[u8; 32]> { der.strip_prefix(&SPKI)?.try_into().ok() }

/// Accepts any phone that proves its key. Who may do what is decided by the key, after the handshake.
#[derive(Debug)]
struct AnyPhone(WebPkiSupportedAlgorithms);
impl AnyPhone {
    fn sig(&self, m: &[u8], c: &CertificateDer, d: &DigitallySignedStruct) -> std::result::Result<HandshakeSignatureValid, rustls::Error> { verify_tls13_signature_with_raw_key(m, &SubjectPublicKeyInfoDer::from(c.as_ref()), d, &self.0) }
}
const NO_TLS12: rustls::Error = rustls::Error::PeerIncompatible(rustls::PeerIncompatible::Tls13RequiredForQuic);
const BAD_KEY: rustls::Error = rustls::Error::InvalidCertificate(rustls::CertificateError::BadEncoding);
impl ServerCertVerifier for AnyPhone {
    fn verify_server_cert(&self, c: &CertificateDer, _: &[CertificateDer], _: &ServerName, _: &[u8], _: UnixTime) -> std::result::Result<ServerCertVerified, rustls::Error> { key_of(c).map(|_| ServerCertVerified::assertion()).ok_or(BAD_KEY) }
    fn verify_tls12_signature(&self, _: &[u8], _: &CertificateDer, _: &DigitallySignedStruct) -> std::result::Result<HandshakeSignatureValid, rustls::Error> { Err(NO_TLS12) }
    fn verify_tls13_signature(&self, m: &[u8], c: &CertificateDer, d: &DigitallySignedStruct) -> std::result::Result<HandshakeSignatureValid, rustls::Error> { self.sig(m, c, d) }
    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> { vec![SignatureScheme::ED25519] }
    fn requires_raw_public_keys(&self) -> bool { true }
}
impl ClientCertVerifier for AnyPhone {
    fn root_hint_subjects(&self) -> &[DistinguishedName] { &[] }
    fn verify_client_cert(&self, c: &CertificateDer, _: &[CertificateDer], _: UnixTime) -> std::result::Result<ClientCertVerified, rustls::Error> { key_of(c).map(|_| ClientCertVerified::assertion()).ok_or(BAD_KEY) }
    fn verify_tls12_signature(&self, _: &[u8], _: &CertificateDer, _: &DigitallySignedStruct) -> std::result::Result<HandshakeSignatureValid, rustls::Error> { Err(NO_TLS12) }
    fn verify_tls13_signature(&self, m: &[u8], c: &CertificateDer, d: &DigitallySignedStruct) -> std::result::Result<HandshakeSignatureValid, rustls::Error> { self.sig(m, c, d) }
    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> { vec![SignatureScheme::ED25519] }
    fn requires_raw_public_keys(&self) -> bool { true }
}

fn configs(key: &SigningKey) -> Result<(ServerConfig, ClientConfig)> {
    let bad = |e: rustls::Error| NetError::Refused(e.to_string());
    let p = Arc::new(aws_lc_rs::default_provider());
    let der = PrivateKeyDer::Pkcs8(PrivatePkcs8KeyDer::from([&PKCS8[..], &key.to_bytes()].concat()));
    let spki = [&SPKI[..], key.verifying_key().as_bytes()].concat();
    let ck = Arc::new(CertifiedKey::new(vec![CertificateDer::from(spki)], p.key_provider.load_private_key(der).map_err(bad)?));
    let any = Arc::new(AnyPhone(p.signature_verification_algorithms));
    let mut s = ServerConfig::builder_with_provider(p.clone()).with_protocol_versions(&[&rustls::version::TLS13]).map_err(bad)?.with_client_cert_verifier(any.clone())
        .with_cert_resolver(Arc::new(rustls::server::AlwaysResolvesServerRawPublicKeys::new(ck.clone())));
    let mut c = ClientConfig::builder_with_provider(p).with_protocol_versions(&[&rustls::version::TLS13]).map_err(bad)?.dangerous().with_custom_certificate_verifier(any)
        .with_client_cert_resolver(Arc::new(rustls::client::AlwaysResolvesClientRawPublicKeys::new(ck)));
    (s.alpn_protocols, c.alpn_protocols) = (vec![ALPN.to_vec()], vec![ALPN.to_vec()]);
    // Every connection proves both keys afresh: no tickets, no early data.
    s.send_tls13_tickets = 0;
    s.session_storage = Arc::new(rustls::server::NoServerSessionStorage {});
    c.resumption = rustls::client::Resumption::disabled();
    Ok((s, c))
}

/// Something the other phone sent.
pub enum LinkIn {
    Frame(pb::Frame),
    /// A small message that may get lost, such as a live position.
    Datagram(Vec<u8>),
    /// It wants bytes. Dropping the answerer refuses the request.
    Block(pb::BlockRequest, Answer),
}
pub struct Answer(oneshot::Sender<Vec<u8>>);
impl Answer { pub fn send(self, data: Vec<u8>) { let _ = self.0.send(data); } }

type WsTx = SplitSink<WebSocketStream<crate::dial::Stream>, Message>;
type Asked = Arc<parking_lot::Mutex<HashMap<u32, oneshot::Sender<Vec<u8>>>>>;
enum Kind { Quic { conn: Connection, ctl: Mutex<SendStream> }, Ws { tx: Arc<Mutex<WsTx>>, asked: Asked, next: AtomicU32, stop: tokio::task::AbortHandle } }

pub struct Link { pub peer_pk: [u8; 32], pub binding: [u8; 32], pub incoming: bool, kind: Kind }

/// The receiving half. Ends when the link is gone.
pub type Inbox = mpsc::Receiver<LinkIn>;

pub struct Lan { endpoint: Endpoint, client: Arc<ClientConfig>, pub port: u16, tcp: Option<tokio::task::AbortHandle> }

impl Lan {
    /// Listens on one port, UDP and TCP. New links arrive on the returned channel.
    pub async fn start(key: &SigningKey, port: u16) -> Result<(Self, mpsc::Receiver<(Link, Inbox)>)> {
        let (server, client) = configs(key)?;
        let q = |e: String| NetError::Refused(e);
        let mut t = quinn::TransportConfig::default();
        t.max_idle_timeout(Some(Duration::from_secs(30).try_into().unwrap())).keep_alive_interval(Some(Duration::from_secs(10)))
            .max_concurrent_bidi_streams(VarInt::from_u32(32)).max_concurrent_uni_streams(VarInt::from_u32(0))
            .stream_receive_window(VarInt::from_u32(4 << 20)).receive_window(VarInt::from_u32(24 << 20)).send_window(24 << 20).datagram_receive_buffer_size(Some(256 * 1024));
        let t = Arc::new(t);
        let mut sc = quinn::ServerConfig::with_crypto(Arc::new(quinn::crypto::rustls::QuicServerConfig::try_from(server.clone()).map_err(|e| q(e.to_string()))?));
        sc.transport_config(t.clone()).max_incoming(64);
        let mut cc = quinn::ClientConfig::new(Arc::new(quinn::crypto::rustls::QuicClientConfig::try_from(client.clone()).map_err(|e| q(e.to_string()))?));
        cc.transport_config(t);
        let sock = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, port))?;
        let mut endpoint = Endpoint::new(quinn::EndpointConfig::default(), Some(sc), sock, Arc::new(quinn::TokioRuntime))?;
        endpoint.set_default_client_config(cc);
        let port = endpoint.local_addr()?.port();
        let (tx, rx) = mpsc::channel(8);
        let (e, tx2) = (endpoint.clone(), tx.clone());
        tokio::spawn(async move {
            while let Some(inc) = e.accept().await {
                let tx = tx2.clone();
                tokio::spawn(async move { if let Ok(Ok(l)) = timeout(HELLO, async { quic(inc.await.map_err(|_| NetError::Closed)?, true).await }).await { let _ = tx.send(l).await; } });
            }
        });
        // The same port over TCP, for networks that drop UDP.
        let tcp = match TcpListener::bind((Ipv4Addr::UNSPECIFIED, port)).await {
            Ok(l) => { let tls = tokio_rustls::TlsAcceptor::from(Arc::new(server)); Some(tokio::spawn(async move {
                while let Ok((s, _)) = l.accept().await {
                    let (tls, tx) = (tls.clone(), tx.clone());
                    tokio::spawn(async move { if let Ok(Ok(l)) = timeout(HELLO, ws_in(tls, s)).await { let _ = tx.send(l).await; } });
                }
            }).abort_handle()) }
            Err(_) => None,
        };
        Ok((Self { endpoint, client: Arc::new(client), port, tcp }, rx))
    }

    /// Tries all addresses at once, QUIC first. Only the phone with `expect` as its key is accepted.
    pub async fn dial(&self, addrs: &[SocketAddr], expect: &[u8; 32]) -> Result<(Link, Inbox)> {
        let mut set = tokio::task::JoinSet::new();
        for a in addrs.iter().filter(|a| is_local(a.ip())).take(8).copied() {
            let (e, c) = (self.endpoint.clone(), self.client.clone());
            set.spawn(async move { quic(e.connect(a, "circle").map_err(|_| NetError::Address)?.await.map_err(|_| NetError::Closed)?, false).await });
            set.spawn(async move { tokio::time::sleep(Duration::from_millis(700)).await; ws_out(c, a).await });
        }
        let all = async {
            let mut wrong = false;
            while let Some(r) = set.join_next().await { match r { Ok(Ok(l)) if l.0.peer_pk == *expect => return Ok(l), Ok(Ok(_)) => wrong = true, _ => {} } }
            Err(if wrong { NetError::WrongPeer } else { NetError::Closed })
        };
        timeout(HELLO, all).await.map_err(|_| NetError::Closed)?
    }
    pub fn stop(&self) { self.endpoint.close(VarInt::from_u32(0), b"bye"); if let Some(t) = &self.tcp { t.abort(); } }
}
impl Drop for Lan { fn drop(&mut self) { self.stop(); } }

async fn quic(conn: Connection, incoming: bool) -> Result<(Link, Inbox)> {
    let id = conn.peer_identity().and_then(|i| i.downcast::<Vec<CertificateDer<'static>>>().ok()).ok_or(NetError::WrongPeer)?;
    let peer_pk = id.first().and_then(|c| key_of(c)).ok_or(NetError::WrongPeer)?;
    let mut binding = [0u8; 32];
    conn.export_keying_material(&mut binding, LABEL, b"").map_err(|_| NetError::WrongPeer)?;
    // The caller opens the control stream; an empty frame makes it visible to the other side.
    let (tx, mut rx) = if incoming { conn.accept_bi().await } else { conn.open_bi().await }.map_err(|_| NetError::Closed)?;
    let mut ctl = tx;
    ctl.write_all(&[0; 4]).await.map_err(|_| NetError::Closed)?;
    let _ = ctl.set_priority(10);
    let (out, inbox) = mpsc::channel(64);
    let (c, o) = (conn.clone(), out.clone());
    tokio::spawn(async move { while let Ok(Some(b)) = read_frame(&mut rx).await { if let Ok(f) = pb::Frame::decode(b.as_slice()) && o.send(LinkIn::Frame(f)).await.is_err() { break } } c.close(VarInt::from_u32(1), b""); });
    let (c, o) = (conn.clone(), out.clone());
    tokio::spawn(async move { while let Ok((tx, rx)) = c.accept_bi().await { tokio::spawn(serve(tx, rx, o.clone())); } });
    let c = conn.clone();
    tokio::spawn(async move { while let Ok(d) = c.read_datagram().await { if out.send(LinkIn::Datagram(d.to_vec())).await.is_err() { break } } });
    Ok((Link { peer_pk, binding, incoming, kind: Kind::Quic { conn, ctl: Mutex::new(ctl) } }, inbox))
}
/// None: an empty frame.
async fn read_frame(rx: &mut RecvStream) -> Result<Option<Vec<u8>>> {
    loop {
        let mut n = [0u8; 4];
        rx.read_exact(&mut n).await.map_err(|_| NetError::Closed)?;
        let n = u32::from_be_bytes(n) as usize;
        if n == 0 { continue }
        if n > circle_proto::frame::MAX_DIRECT { return Err(NetError::TooLarge) }
        let mut b = vec![0; n];
        rx.read_exact(&mut b).await.map_err(|_| NetError::Closed)?;
        return Ok(Some(b))
    }
}
async fn serve(mut tx: SendStream, mut rx: RecvStream, out: mpsc::Sender<LinkIn>) -> Option<()> {
    let req = pb::BlockRequest::decode(timeout(HELLO, rx.read_to_end(256)).await.ok()?.ok()?.as_slice()).ok()?;
    let (a, wait) = oneshot::channel();
    out.send(LinkIn::Block(req, Answer(a))).await.ok()?;
    match wait.await {
        Ok(data) => { tx.write_all(&[&[0u8][..], &(data.len() as u32).to_be_bytes()].concat()).await.ok()?; tx.write_all(&data).await.ok()?; }
        Err(_) => tx.write_all(&[1, 0, 0, 0, 0]).await.ok()?,
    }
    tx.finish().ok()
}

impl Link {
    pub async fn send(&self, f: &pb::Frame) -> Result<()> {
        match &self.kind {
            Kind::Quic { ctl, .. } => { let b = circle_proto::frame::with_len(f); if b.len() > circle_proto::frame::MAX_DIRECT { return Err(NetError::TooLarge) } ctl.lock().await.write_all(&b).await.map_err(|_| NetError::Closed) }
            Kind::Ws { tx, .. } => ws_send(tx, 0, &f.encode_to_vec()).await,
        }
    }
    /// May get lost. Falls back to the reliable way where there are no datagrams.
    pub async fn datagram(&self, b: &[u8]) -> Result<()> {
        match &self.kind { Kind::Quic { conn, .. } => conn.send_datagram(b.to_vec().into()).map_err(|_| NetError::Closed), Kind::Ws { tx, .. } => ws_send(tx, 3, b).await }
    }
    /// Asks for bytes. Several requests may run at the same time.
    pub async fn block(&self, r: &pb::BlockRequest) -> Result<Vec<u8>> {
        match &self.kind {
            Kind::Quic { conn, .. } => {
                let (mut tx, mut rx) = conn.open_bi().await.map_err(|_| NetError::Closed)?;
                let _ = tx.set_priority(-1);
                tx.write_all(&r.encode_to_vec()).await.map_err(|_| NetError::Closed)?;
                let _ = tx.finish();
                let mut h = [0u8; 5];
                rx.read_exact(&mut h).await.map_err(|_| NetError::Closed)?;
                if h[0] != 0 { return Err(NetError::Refused("block".into())) }
                let n = u32::from_be_bytes(h[1..].try_into().unwrap()) as usize;
                if n > MAX_BLOCK || n > r.length as usize { return Err(NetError::TooLarge) }
                let mut b = vec![0; n];
                rx.read_exact(&mut b).await.map_err(|_| NetError::Closed)?;
                Ok(b)
            }
            Kind::Ws { tx, asked, next, .. } => {
                let id = next.fetch_add(1, Ordering::Relaxed);
                let (done, wait) = oneshot::channel();
                asked.lock().insert(id, done);
                ws_send(tx, 1, &[&id.to_be_bytes()[..], &r.encode_to_vec()].concat()).await?;
                let b = wait.await.map_err(|_| NetError::Closed)?;
                match b.split_first() { Some((0, d)) if d.len() <= r.length as usize => Ok(d.to_vec()), _ => Err(NetError::Refused("block".into())) }
            }
        }
    }
    pub fn is_open(&self) -> bool { match &self.kind { Kind::Quic { conn, .. } => conn.close_reason().is_none(), Kind::Ws { stop, .. } => !stop.is_finished() } }
    pub fn close(&self) { match &self.kind { Kind::Quic { conn, .. } => conn.close(VarInt::from_u32(0), b""), Kind::Ws { stop, .. } => stop.abort() } }
    pub fn via(&self) -> &'static str { match &self.kind { Kind::Quic { .. } => "quic", Kind::Ws { .. } => "websocket" } }
}
impl Drop for Link { fn drop(&mut self) { self.close(); } }

// ------------------------------------------------------------------ WebSocket over TLS
fn ws_config() -> WebSocketConfig { WebSocketConfig::default().max_message_size(Some(MAX_BLOCK + 64)).max_frame_size(Some(MAX_BLOCK + 64)) }
async fn ws_in(tls: tokio_rustls::TlsAcceptor, s: TcpStream) -> Result<(Link, Inbox)> {
    let _ = s.set_nodelay(true);
    let t = tls.accept(s).await?;
    let (pk, bind) = { let c = t.get_ref().1; (c.peer_certificates().and_then(|c| key_of(c.first()?)), c.export_keying_material([0u8; 32], LABEL, Some(b""))) };
    let s: crate::dial::Stream = Box::new(t);
    let ws = tokio_tungstenite::accept_async_with_config(s, Some(ws_config())).await.map_err(|_| NetError::Closed)?;
    ws_link(ws, pk.ok_or(NetError::WrongPeer)?, bind.map_err(|_| NetError::WrongPeer)?, true)
}
async fn ws_out(c: Arc<ClientConfig>, a: SocketAddr) -> Result<(Link, Inbox)> {
    let s = TcpStream::connect(a).await?;
    let _ = s.set_nodelay(true);
    let t = tokio_rustls::TlsConnector::from(c).connect(ServerName::try_from("circle").unwrap(), s).await?;
    let (pk, bind) = { let c = t.get_ref().1; (c.peer_certificates().and_then(|c| key_of(c.first()?)), c.export_keying_material([0u8; 32], LABEL, Some(b""))) };
    let s: crate::dial::Stream = Box::new(t);
    let (ws, _) = tokio_tungstenite::client_async_with_config("ws://circle/", s, Some(ws_config())).await.map_err(|_| NetError::Closed)?;
    ws_link(ws, pk.ok_or(NetError::WrongPeer)?, bind.map_err(|_| NetError::WrongPeer)?, false)
}
/// First byte: 0 frame, 1 block request, 2 block answer, 3 datagram.
async fn ws_send(tx: &Mutex<WsTx>, kind: u8, b: &[u8]) -> Result<()> { tx.lock().await.send(Message::Binary([&[kind][..], b].concat().into())).await.map_err(|_| NetError::Closed) }
fn ws_link(ws: WebSocketStream<crate::dial::Stream>, peer_pk: [u8; 32], binding: [u8; 32], incoming: bool) -> Result<(Link, Inbox)> {
    let (tx, mut rx) = ws.split();
    let (tx, asked, (out, inbox)): (_, Asked, _) = (Arc::new(Mutex::new(tx)), Asked::default(), mpsc::channel(64));
    let (tx2, asked2) = (tx.clone(), asked.clone());
    let task = tokio::spawn(async move {
        while let Ok(Some(Ok(m))) = timeout(Duration::from_secs(40), rx.next()).await {
            let Message::Binary(b) = m else { continue };
            let id = |b: &[u8]| Some(u32::from_be_bytes(b.get(..4)?.try_into().ok()?));
            let ok = match b.split_first() {
                Some((0, d)) => match pb::Frame::decode(d) { Ok(f) => out.send(LinkIn::Frame(f)).await.is_ok(), _ => true },
                Some((1, d)) if let (Some(id), Ok(r)) = (id(d), pb::BlockRequest::decode(d.get(4..).unwrap_or_default())) => {
                    let (a, wait) = oneshot::channel();
                    let tx = tx2.clone();
                    tokio::spawn(async move { let (s, d) = match wait.await { Ok(d) => (0u8, d), Err(_) => (1, vec![]) }; let _ = ws_send(&tx, 2, &[&id.to_be_bytes()[..], &[s], &d].concat()).await; });
                    out.send(LinkIn::Block(r, Answer(a))).await.is_ok()
                }
                Some((2, d)) => { if let Some(done) = id(d).and_then(|i| asked2.lock().remove(&i)) { let _ = done.send(d[4..].to_vec()); } true }
                Some((3, d)) => out.send(LinkIn::Datagram(d.to_vec())).await.is_ok(),
                _ => true,
            };
            if !ok { break }
        }
        asked2.lock().clear();
    });
    let (tx2, stop) = (tx.clone(), task.abort_handle());
    let s2 = stop.clone();
    tokio::spawn(async move { while !s2.is_finished() { tokio::time::sleep(Duration::from_secs(10)).await; if tx2.lock().await.send(Message::Ping(Default::default())).await.is_err() { break } } });
    Ok((Link { peer_pk, binding, incoming, kind: Kind::Ws { tx, asked, next: AtomicU32::new(0), stop } }, inbox))
}

// ------------------------------------------------------------------ addresses
/// Only addresses of the own network are dialled, so nobody can make a phone call out to a stranger.
pub fn is_local(ip: IpAddr) -> bool {
    match ip { IpAddr::V4(a) => a.is_private() || a.is_link_local() || a.is_loopback() || (a.octets()[0] == 100 && a.octets()[1] & 0xc0 == 64), IpAddr::V6(a) => a.is_loopback() || a.is_unique_local() || a.is_unicast_link_local() }
}
/// The address other phones on this Wi-Fi can reach. Asks the routing table; no packet leaves the phone.
pub fn local_ip() -> Option<IpAddr> {
    let s = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0)).ok()?;
    s.connect((Ipv4Addr::new(192, 0, 2, 1), 9)).ok()?;
    s.local_addr().ok().map(|a| a.ip()).filter(|a| is_local(*a) && !a.is_loopback())
}

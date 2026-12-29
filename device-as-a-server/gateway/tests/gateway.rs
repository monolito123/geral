//! The real gateway against stand-ins for Apple and Google.
use aws_lc_rs::{encoding::AsDer, rsa::{KeyPair, KeySize}, signature::{EcdsaKeyPair, KeyPair as _, UnparsedPublicKey, ECDSA_P256_SHA256_FIXED, ECDSA_P256_SHA256_FIXED_SIGNING, RSA_PKCS1_2048_8192_SHA256}};
use base64::{engine::general_purpose::{STANDARD as B64, URL_SAFE_NO_PAD as URL64}, Engine};
use circle_crypto::handle::{self, Class, Handle, KeysReply, Service, TurnReply};
use circle_gateway::{Apple, Config, Gateway, Google};
use circle_lab::web::Server;
use serde_json::{json, Value};
use std::time::{SystemTime, UNIX_EPOCH};

fn now() -> u64 { SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_secs() }
fn pem(b: &[u8]) -> String { format!("-----BEGIN PRIVATE KEY-----\n{}\n-----END PRIVATE KEY-----\n", B64.encode(b)) }
/// Splits a JSON web token into claims, signed part and signature.
fn open_jwt(t: &str) -> (Value, String, Vec<u8>) { let (m, s) = t.rsplit_once('.').unwrap(); let c = m.split_once('.').unwrap().1; (serde_json::from_slice(&URL64.decode(c).unwrap()).unwrap(), m.to_string(), URL64.decode(s).unwrap()) }

struct Setup { url: String, http: reqwest::Client, google: Server, apple: Server, rsa: Vec<u8>, ec: Vec<u8> }
async fn setup() -> Setup {
    let google = Server::start(|a| Box::pin(async move {
        if a.path == "/token" { return (200, r#"{"access_token":"ya29","expires_in":3599}"#.into()) }
        match a.json()["message"]["token"].as_str() { Some("gone") => (404, "{}".into()), _ => (200, "{}".into()) }
    })).await;
    let apple = Server::start(|a| Box::pin(async move { if a.path.ends_with("dead") { (410, r#"{"reason":"Unregistered"}"#.into()) } else if a.path.ends_with("odd") { (400, r#"{"reason":"BadDeviceToken"}"#.into()) } else { (200, String::new()) } })).await;
    let rsa = KeyPair::generate(KeySize::Rsa2048).unwrap();
    let ec = EcdsaKeyPair::generate(&ECDSA_P256_SHA256_FIXED_SIGNING).unwrap();
    let cfg = Config {
        secret: [7; 32], turn_urls: vec!["turn:turn.example.org:3478".into()], turn_secret: "north".into(),
        google: Some(Google { project: "p1".into(), email: "gw@p1.iam".into(), key_pem: pem(AsDer::<aws_lc_rs::encoding::Pkcs8V1Der>::as_der(&rsa).unwrap().as_ref()), token_url: format!("{}/token", google.url), api: google.url.clone() }),
        apple: Some(Apple { key_pem: pem(ec.to_pkcs8v1().unwrap().as_ref()), key_id: "KID".into(), team_id: "TEAM".into(), api: apple.url.clone(), sandbox_api: format!("{}/sandbox", apple.url) }),
    };
    let l = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let url = format!("http://{}", l.local_addr().unwrap());
    let app = Gateway::new(cfg).router();
    tokio::spawn(async move { axum::serve(l, app).await.unwrap() });
    Setup { url, http: reqwest::Client::new(), google, apple, rsa: rsa.public_key().as_ref().to_vec(), ec: ec.public_key().as_ref().to_vec() }
}
impl Setup {
    async fn handle(&self, service: Service, token: &str, classes: &[Class], until_s: u64) -> String {
        let k: KeysReply = self.http.get(format!("{}/v1/keys", self.url)).send().await.unwrap().json().await.unwrap();
        assert!(k.next.is_some() && k.renew_after_s <= 30 * 86_400);
        let pk: [u8; 32] = B64.decode(k.current).unwrap().try_into().unwrap();
        B64.encode(handle::seal(&pk, &Handle { service, app: "app.example.circle".into(), token: token.into(), classes: classes.to_vec(), until_s }).unwrap())
    }
    async fn wake(&self, handle: &str, class: &str, frame: &[u8]) -> u16 { self.http.post(format!("{}/v1/wake", self.url)).json(&json!({ "handle": handle, "class": class, "frame": B64.encode(frame), "collapse": "loc", "ttl_s": 60 })).send().await.unwrap().status().as_u16() }
}

#[tokio::test(flavor = "multi_thread")]
async fn android_push() {
    let s = setup().await;
    let all = [Class::Location, Class::Silent, Class::Alert, Class::Critical];
    let h = s.handle(Service::Fcm, "tok:en", &all, now() + 600).await;
    assert_eq!(s.wake(&h, "critical", b"sealed").await, 202);
    assert_eq!(s.wake(&h, "silent", b"").await, 202);
    let asked = s.google.asked();
    assert_eq!(asked.iter().map(|a| a.path.as_str()).collect::<Vec<_>>(), ["/token", "/v1/projects/p1/messages:send", "/v1/projects/p1/messages:send"], "one login serves both");
    let form = String::from_utf8(asked[0].body.clone()).unwrap();
    let (claims, signed, sig) = open_jwt(form.split_once("assertion=").unwrap().1);
    UnparsedPublicKey::new(&RSA_PKCS1_2048_8192_SHA256, &s.rsa).verify(signed.as_bytes(), &sig).unwrap();
    assert_eq!((claims["iss"].as_str(), claims["scope"].as_str()), (Some("gw@p1.iam"), Some("https://www.googleapis.com/auth/firebase.messaging")));
    let (sos, quiet) = (asked[1].json(), asked[2].json());
    assert_eq!(asked[1].header("authorization"), Some("Bearer ya29"));
    assert_eq!(sos["message"], json!({ "token": "tok:en", "data": { "c": "critical", "f": B64.encode(b"sealed") }, "android": { "priority": "HIGH", "ttl": "60s" } }));
    assert_eq!((&quiet["message"]["android"]["priority"], &quiet["message"]["android"]["collapse_key"]), (&json!("NORMAL"), &json!("loc")));
    assert_eq!(s.wake(&s.handle(Service::Fcm, "gone", &all, now() + 600).await, "alert", b"").await, 410);
}

#[tokio::test(flavor = "multi_thread")]
async fn iphone_push() {
    let s = setup().await;
    let all = [Class::Location, Class::Silent, Class::Alert, Class::Critical, Class::Call];
    let h = s.handle(Service::Apns, "abcd", &all, now() + 600).await;
    for c in ["location", "silent", "alert", "critical", "call"] { assert_eq!(s.wake(&h, c, b"x").await, 202, "{c}"); }
    let a = s.apple.asked();
    let seen: Vec<_> = a.iter().map(|a| (a.header("apns-push-type").unwrap(), a.header("apns-topic").unwrap(), a.header("apns-priority").unwrap(), a.header("apns-collapse-id"))).collect();
    let id = "app.example.circle";
    assert_eq!(seen, [("location", "app.example.circle.location-query", "10", Some("loc")), ("background", id, "5", Some("loc")), ("alert", id, "10", None), ("alert", id, "10", None), ("voip", "app.example.circle.voip", "10", None)]);
    assert_eq!(a[0].path, "/3/device/abcd");
    assert_eq!((&a[2].json()["aps"]["alert"]["body"], &a[2].json()["aps"]["mutable-content"]), (&json!("New family alert"), &json!(1)));
    assert_eq!((&a[3].json()["aps"]["sound"]["critical"], &a[3].json()["aps"]["interruption-level"]), (&json!(1), &json!("critical")));
    assert_eq!(a[1].json()["aps"], json!({ "content-available": 1 }));
    let (claims, signed, sig) = open_jwt(a[0].header("authorization").unwrap().strip_prefix("Bearer ").unwrap());
    assert_eq!(claims["iss"], "TEAM");
    UnparsedPublicKey::new(&ECDSA_P256_SHA256_FIXED, &s.ec).verify(signed.as_bytes(), &sig).unwrap();
    assert!(a.iter().all(|x| x.header("authorization") == a[0].header("authorization")), "Apple refuses gateways that renew the login too often");
    for t in ["dead", "odd"] { assert_eq!(s.wake(&s.handle(Service::Apns, t, &all, now() + 600).await, "alert", b"").await, 410); }
    assert_eq!(s.wake(&s.handle(Service::ApnsSandbox, "abcd", &all, now() + 600).await, "alert", b"").await, 202);
    assert!(s.apple.asked().last().unwrap().path.starts_with("/sandbox/"));
}

#[tokio::test(flavor = "multi_thread")]
async fn abuse_is_refused() {
    let s = setup().await;
    let h = s.handle(Service::Fcm, "t", &[Class::Silent], now() + 600).await;
    assert_eq!(s.wake(&h, "critical", b"").await, 403, "class not in the handle");
    assert_eq!(s.wake(&h, "silent", &[0; 2801]).await, 400, "too large");
    assert_eq!(s.wake(&s.handle(Service::Fcm, "t", &[Class::Silent], now() - 1).await, "silent", b"").await, 410, "expired");
    assert_eq!(s.wake(&s.handle(Service::Fcm, "a/../b", &[Class::Silent], now() + 60).await, "silent", b"").await, 403, "a token is not a path");
    let mut bad = B64.decode(&h).unwrap();
    bad[100] ^= 1;
    assert_eq!(s.wake(&B64.encode(bad), "silent", b"").await, 410, "forged");
    for i in 0..31 { assert_eq!(s.wake(&h, "silent", b"").await, if i < 30 { 202 } else { 429 }, "{i}"); }
    // TURN logins only for holders of a handle, in the form coturn checks.
    let ask = |h: String| s.http.post(format!("{}/v1/turn", s.url)).json(&json!({ "handle": h })).send();
    assert_eq!(ask("AAAA".into()).await.unwrap().status(), 410);
    let t: TurnReply = ask(h).await.unwrap().json().await.unwrap();
    let until: u64 = t.username.split_once(':').unwrap().0.parse().unwrap();
    assert!(until.abs_diff(now() + 600) < 5 && t.urls == ["turn:turn.example.org:3478"]);
    let mac = aws_lc_rs::hmac::sign(&aws_lc_rs::hmac::Key::new(aws_lc_rs::hmac::HMAC_SHA1_FOR_LEGACY_USE_ONLY, b"north"), t.username.as_bytes());
    assert_eq!(t.credential, B64.encode(mac));
}

//! What must never be mirrored: one-time codes, and apps that hold money or passwords.
use std::collections::BTreeSet;

const WORDS: &[&str] = &["code", "otp", "2fa", "pin", "passcode", "password", "token", "verification", "verify", "authenticat", "one-time", "security",
    "código", "codigo", "senha", "verificação", "verificacao", "confirmação", "confirmacao", "verificación", "contraseña", "clave", "confirmación",
    "vérification", "mot de passe", "bestätigung", "sicherheitscode", "kennwort", "codice", "verifica", "doğrulama", "kod", "код", "пароль", "验证码", "認証", "確認コード", "인증"];

/// Four to eight digits next to a word that announces them, as in "Your code is 123 456" or "G-123456".
pub fn has_code(text: &str) -> bool {
    let low = text.to_lowercase();
    let word = WORDS.iter().any(|w| low.contains(w));
    let c: Vec<char> = low.chars().collect();
    let mut i = 0;
    while i < c.len() {
        if !c[i].is_ascii_digit() { i += 1; continue }
        let start = i;
        let mut digits = 0;
        while i < c.len() && (c[i].is_ascii_digit() || (matches!(c[i], ' ' | '-' | '\u{a0}') && digits > 0 && c.get(i + 1).is_some_and(|n| n.is_ascii_digit()) && digits <= 4)) { digits += c[i].is_ascii_digit() as usize; i += 1; }
        let before = c[..start].iter().rev().find(|x| !x.is_whitespace());
        let joined = start >= 2 && matches!(c[start - 1], ':' | '/' | '.' | ',') && c[start - 2].is_ascii_digit();
        let prefixed = start >= 2 && c[start - 1] == '-' && c[start - 2].is_ascii_alphabetic() && (start == 2 || !c[start - 3].is_alphanumeric());
        // Money, times, dates, decimals and phone numbers are not codes.
        let other = (matches!(before, Some('$' | '€' | '£' | '+' | '#')) || joined) && !prefixed || matches!(c.get(i), Some(':' | '/' | '%' | '°' | '€')) || (matches!(c.get(i), Some('.' | ',')) && c.get(i + 1).is_some_and(|n| n.is_ascii_digit()));
        if (4..=8).contains(&digits) && !other && (word || (prefixed && digits >= 5)) { return true }
    }
    false
}
pub fn hide_code(text: &str, notice: &str) -> String { if has_code(text) { notice.to_string() } else { text.to_string() } }

/// Shipped list. The words below catch most of the rest.
pub const PROTECTED: &[&str] = &[
    "com.google.android.apps.authenticator2", "com.azure.authenticator", "com.authy.authy", "com.duosecurity.duomobile", "com.beemdevelopment.aegis", "org.fedorahosted.freeotp",
    "com.google.android.apps.walletnfcrel", "com.samsung.android.spay", "com.samsung.android.samsungpass", "com.x8bit.bitwarden", "com.onepassword.android", "com.lastpass.lpandroid", "com.dashlane", "com.callpod.android_apps.keeper", "io.enpass.app", "proton.android.pass", "keepass2android.keepass2android", "com.kunzisoft.keepass.free",
    "com.paypal.android.p2pmobile", "com.venmo", "com.squareup.cash", "com.revolut.revolut", "de.number26.android", "com.transferwise.android", "com.chase.sig.android", "com.infonow.bofa", "com.wf.wellsfargomobile", "com.citi.citimobile",
    "com.nu.production", "com.itau", "com.bradesco", "br.com.bb.android", "br.com.gabba.Caixa", "br.gov.caixa.tem", "com.santander.app", "br.com.intermedium", "com.picpay", "com.mercadopago.wallet", "com.c6bank.app", "br.com.original.bank",
    "com.coinbase.android", "com.binance.dev", "io.metamask",
];
const PARTS: &[&str] = &["bank", "banco", "banca", "banking", "authenticator", "password", "keepass", "wallet", "otp"];
pub fn is_protected(package: &str) -> bool {
    PROTECTED.iter().any(|p| p.eq_ignore_ascii_case(package)) || package.to_ascii_lowercase().split('.').any(|s| PARTS.iter().any(|p| s.contains(p)))
}
/// Screens where a helper may look but not touch.
pub fn is_system_guard(package: &str, class: &str) -> bool {
    let (p, c) = (package.to_ascii_lowercase(), class.to_ascii_lowercase());
    p.contains("permissioncontroller") || p.contains("packageinstaller") || (p.contains("settings") && ["accessibility", "deviceadmin", "specialaccess", "installunknown", "biometric", "chooselock", "screenlock"].iter().any(|w| c.contains(w)))
}

#[derive(Clone, Copy, Debug, Default)]
pub struct Notice<'a> { pub package: &'a str, pub title: &'a str, pub text: &'a str, pub ongoing: bool, pub summary: bool, pub secret: bool }
#[derive(Clone, Debug, PartialEq)]
pub enum Mirror { No(&'static str), Yes { title: String, text: String } }
/// The order of the checks is part of the promise: nothing is looked at before the owner allowed the app.
pub fn mirror(n: &Notice, rule: Option<&str>, hidden: &str) -> Mirror {
    match rule { None | Some("never") => return Mirror::No("not allowed"), _ => {} }
    if is_protected(n.package) { return Mirror::No("protected app") }
    if n.secret || n.ongoing || n.summary { return Mirror::No("not a message") }
    if rule == Some("title_only") { return Mirror::Yes { title: hide_code(n.title, hidden), text: String::new() } }
    Mirror::Yes { title: hide_code(n.title, hidden), text: hide_code(n.text, hidden) }
}

/// No text to short codes and premium numbers.
pub fn sms_allowed(number: &str) -> bool {
    let kept: String = number.chars().filter(|c| c.is_ascii_digit() || *c == '+').collect();
    let d: String = kept.chars().filter(|c| c.is_ascii_digit()).collect();
    let odd: BTreeSet<char> = number.chars().filter(|c| !(c.is_ascii_digit() || " +-().".contains(*c))).collect();
    let premium = ["0900", "0906", "0909", "1900", "0300", "0500", "0190", "0899"].iter().any(|p| d.starts_with(p));
    odd.is_empty() && kept.rfind('+').is_none_or(|i| i == 0) && (7..=15).contains(&d.len()) && !premium
}

/// Links a peer may ask to open: plain web addresses only. Returns the domain to show.
pub fn link_domain(url: &str) -> Option<String> {
    let rest = url.trim().strip_prefix("https://").or_else(|| url.trim().strip_prefix("HTTPS://"))?;
    if url.chars().any(|c| c.is_control() || c.is_whitespace()) || url.len() > 2048 { return None }
    let host = rest.split(['/', '?', '#']).next()?;
    let host = host.rsplit_once(':').filter(|(_, p)| p.chars().all(|c| c.is_ascii_digit())).map_or(host, |h| h.0);
    (!host.is_empty() && !host.contains('@') && host.contains('.')).then(|| host.to_lowercase())
}

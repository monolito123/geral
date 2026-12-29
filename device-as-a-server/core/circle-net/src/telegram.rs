//! The optional bridge to the owner's own Telegram bot. Telegram can read what passes here; the app says so.
use crate::{dial::Web, http, NetError, Result};
use serde_json::{json, Value};
use std::time::Duration;

pub const API: &str = "https://api.telegram.org";
const LIMIT: Duration = Duration::from_secs(15);
const POLL_S: u64 = 50;

#[derive(Clone)]
pub struct Bot { web: Web, base: String }

#[derive(Clone, Debug, PartialEq)]
pub enum Update {
    /// A text command from a person, for example `/where`.
    Command { from: i64, chat: i64, text: String },
    /// A button under an alert.
    Button { from: i64, id: String, data: String },
}

impl Bot {
    pub fn new(web: Web, api: &str, token: &str) -> Self { Self { web, base: format!("{api}/bot{token}") } }

    async fn call(&self, method: &str, body: Value, limit: Duration) -> Result<Value> {
        let r = http::post_json(&self.web, &format!("{}/{method}", self.base), &body, limit).await?;
        let v: Value = serde_json::from_slice(&r.body).map_err(|_| NetError::Refused(r.status.to_string()))?;
        if v["ok"] == true { return Ok(v["result"].clone()) }
        // The address contains the token, so errors name only what Telegram said.
        Err(NetError::Refused(format!("{}: {}", v["error_code"], v["description"].as_str().unwrap_or("unknown"))))
    }
    /// Name of the bot, to check a scanned token.
    pub async fn me(&self) -> Result<String> { Ok(self.call("getMe", json!({}), LIMIT).await?["username"].as_str().unwrap_or_default().to_string()) }

    /// `buttons`: label and data. Returns the message id.
    pub async fn send(&self, chat: i64, text: &str, buttons: &[(&str, String)]) -> Result<i64> {
        let mut b = json!({ "chat_id": chat, "text": text });
        if !buttons.is_empty() { b["reply_markup"] = json!({ "inline_keyboard": [buttons.iter().map(|(t, d)| json!({ "text": t, "callback_data": d })).collect::<Vec<_>>()] }); }
        Ok(self.call("sendMessage", b, LIMIT).await?["message_id"].as_i64().unwrap_or(0))
    }
    /// A pin that moves for `live_s` seconds after the last edit.
    pub async fn pin(&self, chat: i64, lat: f64, lon: f64, live_s: u32) -> Result<i64> {
        Ok(self.call("sendLocation", json!({ "chat_id": chat, "latitude": lat, "longitude": lon, "live_period": live_s }), LIMIT).await?["message_id"].as_i64().unwrap_or(0))
    }
    pub async fn move_pin(&self, chat: i64, msg: i64, lat: f64, lon: f64, acc_m: f64) -> Result<()> {
        match self.call("editMessageLiveLocation", json!({ "chat_id": chat, "message_id": msg, "latitude": lat, "longitude": lon, "horizontal_accuracy": acc_m.clamp(0.0, 1500.0) }), LIMIT).await {
            Err(NetError::Refused(d)) if d.contains("not modified") => Ok(()),
            r => r.map(|_| ()),
        }
    }
    pub async fn stop_pin(&self, chat: i64, msg: i64) -> Result<()> { self.call("stopMessageLiveLocation", json!({ "chat_id": chat, "message_id": msg }), LIMIT).await.map(|_| ()) }
    pub async fn answer(&self, callback: &str, text: &str) -> Result<()> { self.call("answerCallbackQuery", json!({ "callback_query_id": callback, "text": text }), LIMIT).await.map(|_| ()) }

    /// An ambient recording as a voice message.
    pub async fn voice(&self, chat: i64, ogg: &[u8]) -> Result<()> {
        let b = "circle-7f3b1c9a5e";
        let head = format!("--{b}\r\nContent-Disposition: form-data; name=\"chat_id\"\r\n\r\n{chat}\r\n--{b}\r\nContent-Disposition: form-data; name=\"voice\"; filename=\"sos.ogg\"\r\nContent-Type: audio/ogg\r\n\r\n");
        let body = [head.as_bytes(), ogg, format!("\r\n--{b}--\r\n").as_bytes()].concat();
        let r = http::send(&self.web, "POST", &format!("{}/sendVoice", self.base), &[("content-type", &format!("multipart/form-data; boundary={b}"))], body, Duration::from_secs(60)).await?;
        if r.status == 200 { Ok(()) } else { Err(NetError::Refused(r.status.to_string())) }
    }

    /// Waits up to 50 seconds for news. Returns them with the offset for the next call.
    pub async fn updates(&self, offset: i64, wait: bool) -> Result<(Vec<Update>, i64)> {
        let s = if wait { POLL_S } else { 0 };
        let r = self.call("getUpdates", json!({ "offset": offset, "timeout": s, "allowed_updates": ["message", "callback_query"] }), Duration::from_secs(s + 15)).await?;
        let (mut out, mut next) = (vec![], offset);
        for u in r.as_array().into_iter().flatten() {
            next = next.max(u["update_id"].as_i64().unwrap_or(0) + 1);
            let (m, q) = (&u["message"], &u["callback_query"]);
            if let (Some(from), Some(chat), Some(text)) = (m["from"]["id"].as_i64(), m["chat"]["id"].as_i64(), m["text"].as_str()) { out.push(Update::Command { from, chat, text: text.to_string() }); }
            else if let (Some(from), Some(id), Some(data)) = (q["from"]["id"].as_i64(), q["id"].as_str(), q["data"].as_str()) { out.push(Update::Button { from, id: id.to_string(), data: data.to_string() }); }
        }
        Ok((out, next))
    }
}

//! Shared helpers for OAuth logins (GitHub + Google).
//!
//! Both providers support two callback shapes:
//!
//! 1. **Client-side callback** — provider redirects to the app, app posts
//!    the code to the server.
//! 2. **Server-side callback** — provider redirects to the server's own
//!    `web-callback` endpoint, server exchanges the code and bounces the
//!    user back to the app with tokens in a URL fragment.

use hmac::{Hmac, Mac};
use serde::{Deserialize, Serialize};
use sha2::Sha256;
use uuid::Uuid;

use crate::error::{AppError, AuthError};

type HmacSha256 = Hmac<Sha256>;

/// Only allow callbacks the app can actually receive: local dev servers,
/// production https origins, and Tauri bundle origins (desktop `tauri://`,
/// Android `http://tauri.localhost`). Providers additionally enforce their
/// own registered-callback match, so this is defense in depth against a
/// rogue `redirect_uri` turning the server into an open code exchanger.
pub fn validate_redirect(uri: &str) -> Result<String, AppError> {
    let trimmed = uri.trim();
    if trimmed.len() > 2048 {
        return Err(AppError::Auth(AuthError::InvalidInput(
            "invalid redirect_uri",
        )));
    }
    if trimmed.starts_with("http://localhost:")
        || trimmed.starts_with("http://127.0.0.1:")
        || trimmed.starts_with("http://tauri.localhost")
        || trimmed.starts_with("https://")
        || trimmed.starts_with("tauri://")
        || trimmed.starts_with("songnest://")
    {
        return Ok(trimmed.to_owned());
    }
    Err(AppError::Auth(AuthError::InvalidInput(
        "invalid redirect_uri",
    )))
}

/// Percent-encode a query parameter value (unreserved set left as-is).
pub fn urlencode(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for b in s.bytes() {
        match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => {
                out.push(b as char);
            }
            _ => out.push_str(&format!("%{b:02X}")),
        }
    }
    out
}

// ── Server-side callback: signed state + HTML pages ─────────────────

#[derive(Debug, Serialize, Deserialize)]
struct StateClaims {
    n: String,
    r: String,
    u: String,
}

/// Build an HMAC-signed `state` parameter that carries the return-to URL
/// and the redirect URI. `secret` is the provider's client secret.
pub fn sign_state(secret: &str, return_to: &str, redirect_uri: &str) -> String {
    let nonce = Uuid::new_v4().to_string().replace('-', "");
    let claims = StateClaims {
        n: nonce,
        r: return_to.to_owned(),
        u: redirect_uri.to_owned(),
    };
    let data = hex::encode(serde_json::to_string(&claims).unwrap());
    let sig = hmac_hex(secret, &data);
    format!("{data}.{sig}")
}

/// Verify and decode a signed state. Returns `(return_to, redirect_uri)`.
pub fn verify_state(state: &str, secret: &str) -> Option<(String, String)> {
    let (data_hex, sig_hex) = state.split_once('.')?;
    let expected = hmac_hex(secret, data_hex);
    if !constant_time_eq(sig_hex.as_bytes(), expected.as_bytes()) {
        return None;
    }
    let decoded = hex::decode(data_hex).ok()?;
    let claims: StateClaims = serde_json::from_slice(&decoded).ok()?;
    Some((claims.r, claims.u))
}

fn hmac_hex(secret: &str, data: &str) -> String {
    let mut mac = HmacSha256::new_from_slice(secret.as_bytes()).unwrap();
    mac.update(data.as_bytes());
    hex::encode(mac.finalize().into_bytes())
}

fn constant_time_eq(a: &[u8], b: &[u8]) -> bool {
    if a.len() != b.len() {
        return false;
    }
    a.iter()
        .zip(b.iter())
        .fold(0u8, |acc, (x, y)| acc | (x ^ y))
        == 0
}

/// HTML page that redirects to `return_to#songnest_auth=<pair_json>`.
pub fn success_page(return_to: &str, pair_json: &str) -> String {
    let safe_return = serde_json::to_string(return_to)
        .unwrap()
        .replace("</", "<\\/");
    let safe_tokens = serde_json::to_string(pair_json)
        .unwrap()
        .replace("</", "<\\/");
    let mut html = String::from(
        r#"<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>Signing in…</title></head>
<body style="font-family:system-ui;display:flex;align-items:center;justify-content:center;min-height:100vh;margin:0;background:#0a0a0a;color:#fff">
<p>Signing you in…</p>
<script>
try{window.location.replace("#,
    );
    html.push_str(&safe_return);
    html.push_str(r##"+"#songnest_auth="+encodeURIComponent("##);
    html.push_str(&safe_tokens);
    html.push_str(
        r#"))}catch(e){document.body.textContent="Login failed. Close this page and try again."}
</script>
</body></html>"#,
    );
    html
}

/// HTML error page (no redirect).
pub fn error_page(message: &str) -> String {
    let safe_msg = message
        .replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;");
    format!(
        r#"<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>Login failed</title></head>
<body style="font-family:system-ui;display:flex;align-items:center;justify-content:center;min-height:100vh;margin:0;background:#0a0a0a;color:#fff">
<p>{safe_msg}</p>
</body></html>"#
    )
}

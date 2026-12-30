//! "Login with Google" (OAuth 2.0 authorization-code flow).
//!
//! Two callback shapes:
//!
//! 1. **Client-side callback** (desktop loopback, dev server):
//!    Google redirects to the app with `?code=…&state=…`, the app posts the
//!    code to `POST /auth/google/callback`, the server exchanges it.
//!
//! 2. **Server-side callback** (mobile / production Tauri):
//!    Google redirects to `GET /auth/google/web-callback` on the accounts
//!    server. The server exchanges the code, issues tokens, and returns an
//!    HTML page that redirects back to the app with tokens in a URL fragment.
//!    This avoids registering `http://tauri.localhost` (which Google rejects)
//!    as a redirect URI — only `http://localhost:<port>` is needed.

use axum::{
    Json,
    extract::State,
    response::{Html, IntoResponse},
};
use serde::{Deserialize, Serialize};
use uuid::Uuid;

use crate::{
    AppState,
    error::{AppError, AuthError},
    password,
    routes::{
        auth::{TokenPair, issue_pair},
        oauth_common::{
            error_page, sign_state, success_page, urlencode, validate_redirect, verify_state,
        },
    },
    username::current_username,
};

#[derive(Debug, Deserialize)]
pub struct StartQuery {
    pub redirect_uri: String,
    /// App URL to redirect back to after the server-side web-callback.
    /// When present, `state` is a signed payload so `web_callback` can
    /// bounce the user back with tokens.
    pub return_to: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct StartResponse {
    pub authorize_url: String,
}

/// `GET /auth/google/start` → Google authorize URL for the frontend to visit.
pub async fn start(
    State(state): State<AppState>,
    axum::extract::Query(query): axum::extract::Query<StartQuery>,
) -> Result<impl IntoResponse, AppError> {
    let client_id =
        state
            .config
            .google_client_id
            .clone()
            .ok_or(AppError::Auth(AuthError::InvalidInput(
                "google login is not configured",
            )))?;
    let redirect = validate_redirect(&query.redirect_uri)?;
    let state_param = if let Some(return_to) = &query.return_to {
        let return_to = validate_redirect(return_to)?;
        let secret = state
            .config
            .google_client_secret
            .as_deref()
            .ok_or(AppError::Auth(AuthError::InvalidInput(
                "google login is not configured",
            )))?;
        sign_state(secret, &return_to, &redirect)
    } else {
        Uuid::new_v4().to_string().replace('-', "")
    };
    let url = format!(
        "https://accounts.google.com/o/oauth2/v2/auth?client_id={}&redirect_uri={}&response_type=code&scope=openid%20email%20profile&state={}",
        urlencode(&client_id),
        urlencode(&redirect),
        state_param,
    );
    Ok(Json(StartResponse { authorize_url: url }))
}

// ── Native token flow (Android / native Google Sign-In SDK) ────────

#[derive(Debug, Deserialize)]
pub struct NativeTokenBody {
    pub access_token: String,
}

/// `POST /auth/google/native-token` → verify a Google access token obtained
/// via the native Google Sign-In SDK (Android), fetch user info, find-or-create
/// user, return Songnest tokens.
pub async fn native_token(
    State(state): State<AppState>,
    Json(body): Json<NativeTokenBody>,
) -> Result<Json<TokenPair>, AppError> {
    let access = body.access_token.trim().to_owned();
    if access.is_empty() || access.len() > 4096 {
        return Err(AppError::Auth(AuthError::InvalidInput(
            "invalid google token",
        )));
    }

    let http = reqwest::Client::new();
    let info: GoogleUserinfo = http
        .get("https://openidconnect.googleapis.com/v1/userinfo")
        .bearer_auth(&access)
        .send()
        .await
        .map_err(|_| AppError::Auth(AuthError::Unauthorized))?
        .json()
        .await
        .map_err(|_| AppError::Auth(AuthError::Unauthorized))?;
    if !info.email_verified {
        return Err(AppError::Auth(AuthError::Unauthorized));
    }
    let email = password::normalize_email(&info.email);
    password::validate_email(&email).map_err(AuthError::InvalidInput)?;

    Ok(Json(
        find_or_create_google_user(&state, &info.sub, &email).await?,
    ))
}

// ── Authorization code callback (desktop / web) ────────────────────

#[derive(Debug, Deserialize)]
pub struct CallbackBody {
    pub code: String,
    pub redirect_uri: String,
}

/// `POST /auth/google/callback` → exchange `code`, find-or-create user,
/// return Songnest tokens.
pub async fn callback(
    State(state): State<AppState>,
    Json(body): Json<CallbackBody>,
) -> Result<Json<TokenPair>, AppError> {
    let client_id =
        state
            .config
            .google_client_id
            .clone()
            .ok_or(AppError::Auth(AuthError::InvalidInput(
                "google login is not configured",
            )))?;
    let code = body.code.trim();
    if code.is_empty() || code.len() > 2048 {
        return Err(AppError::Auth(AuthError::InvalidInput(
            "invalid google code",
        )));
    }
    let redirect = validate_redirect(&body.redirect_uri)?;

    let http = reqwest::Client::new();
    let mut token_body = serde_json::json!({
        "client_id": client_id,
        "code": code,
        "grant_type": "authorization_code",
        "redirect_uri": redirect,
    });
    // Android clients don't have a secret; web clients do.
    if let Some(secret) = &state.config.google_client_secret {
        token_body["client_secret"] = serde_json::json!(secret);
    }
    let token_res: GoogleTokenResponse = http
        .post("https://oauth2.googleapis.com/token")
        .json(&token_body)
        .send()
        .await
        .map_err(|_| AppError::Auth(AuthError::Unauthorized))?
        .json()
        .await
        .map_err(|_| AppError::Auth(AuthError::Unauthorized))?;
    let access = token_res.access_token.ok_or(AuthError::Unauthorized)?;
    if access.is_empty() {
        return Err(AppError::Auth(AuthError::Unauthorized));
    }

    let info: GoogleUserinfo = http
        .get("https://openidconnect.googleapis.com/v1/userinfo")
        .bearer_auth(&access)
        .send()
        .await
        .map_err(|_| AppError::Auth(AuthError::Unauthorized))?
        .json()
        .await
        .map_err(|_| AppError::Auth(AuthError::Unauthorized))?;
    if !info.email_verified {
        return Err(AppError::Auth(AuthError::Unauthorized));
    }
    let email = password::normalize_email(&info.email);
    password::validate_email(&email).map_err(AuthError::InvalidInput)?;

    Ok(Json(
        find_or_create_google_user(&state, &info.sub, &email).await?,
    ))
}

#[derive(Debug, Deserialize)]
struct GoogleTokenResponse {
    access_token: Option<String>,
}

#[derive(Debug, Deserialize)]
struct GoogleUserinfo {
    sub: String,
    email: String,
    #[serde(default)]
    email_verified: bool,
}

// ── Server-side callback (web-callback flow) ────────────────────────

#[derive(Debug, Deserialize)]
pub struct WebCallbackQuery {
    pub code: Option<String>,
    pub state: Option<String>,
    pub error: Option<String>,
}

/// `GET /auth/google/web-callback` — Google redirects here after the user
/// approves. Exchanges the code, issues Songnest tokens, and returns an
/// HTML page that bounces the user back to the app with tokens in a
/// fragment (`#songnest_auth=…`).
pub async fn web_callback(
    State(state): State<AppState>,
    axum::extract::Query(query): axum::extract::Query<WebCallbackQuery>,
) -> Html<String> {
    match web_callback_inner(state, query).await {
        Ok(html) => html,
        Err(msg) => Html(error_page(&msg)),
    }
}

async fn web_callback_inner(
    state: AppState,
    query: WebCallbackQuery,
) -> Result<Html<String>, String> {
    if let Some(error) = &query.error {
        return Err(if error == "access_denied" {
            "Login was cancelled — close this page and try again.".into()
        } else {
            "Login failed — close this page and try again.".into()
        });
    }

    let code = query.code.as_deref().unwrap_or("");
    if code.is_empty() || code.len() > 2048 {
        return Err("Invalid login response — try again.".into());
    }

    let (client_id, client_secret) = match (
        state.config.google_client_id.clone(),
        state.config.google_client_secret.clone(),
    ) {
        (Some(id), Some(secret)) => (id, secret),
        _ => return Err("Google login is not configured.".into()),
    };

    let state_str = query.state.as_deref().unwrap_or("");
    let (return_to, redirect_uri) = verify_state(state_str, &client_secret)
        .ok_or_else(|| "Invalid login state — try again.".to_owned())?;

    // Exchange code with Google.
    let http = reqwest::Client::new();
    let token_res: GoogleTokenResponse = http
        .post("https://oauth2.googleapis.com/token")
        .json(&serde_json::json!({
            "client_id": client_id,
            "client_secret": client_secret,
            "code": code,
            "grant_type": "authorization_code",
            "redirect_uri": redirect_uri,
        }))
        .send()
        .await
        .map_err(|_| "Couldn't reach Google — try again.".to_owned())?
        .json()
        .await
        .map_err(|_| "Couldn't complete sign-in — try again.".to_owned())?;

    let access = token_res
        .access_token
        .filter(|t| !t.is_empty())
        .ok_or_else(|| "Google didn't provide an access token — try again.".to_owned())?;

    let info: GoogleUserinfo = http
        .get("https://openidconnect.googleapis.com/v1/userinfo")
        .bearer_auth(&access)
        .send()
        .await
        .map_err(|_| "Couldn't reach Google — try again.".to_owned())?
        .json()
        .await
        .map_err(|_| "Couldn't get your Google profile — try again.".to_owned())?;

    if !info.email_verified {
        return Err("Your Google email isn't verified.".into());
    }
    let email = password::normalize_email(&info.email);
    password::validate_email(&email).map_err(|_| "Invalid email from Google.".to_owned())?;

    // Find or create user (same logic as the POST callback).
    let pair = find_or_create_google_user(&state, &info.sub, &email)
        .await
        .map_err(|_| "Couldn't create your account — try again.".to_owned())?;

    let pair_json =
        serde_json::to_string(&pair).map_err(|_| "Internal error — try again.".to_owned())?;
    Ok(Html(success_page(&return_to, &pair_json)))
}

async fn find_or_create_google_user(
    state: &AppState,
    google_sub: &str,
    email: &str,
) -> Result<TokenPair, AppError> {
    // 1. Known Google sub → that user.
    let by_google: Option<(Uuid, String)> =
        sqlx::query_as("SELECT id, email FROM users WHERE google_sub = $1")
            .bind(google_sub)
            .fetch_optional(&state.pool)
            .await?;
    if let Some((id, user_email)) = by_google {
        let username = current_username(&state.pool, id).await?;
        return issue_pair(state, id, &user_email, username, None).await;
    }

    // 2. Matching email → link Google sub onto it.
    let by_email: Option<(Uuid, String)> =
        sqlx::query_as("SELECT id, email FROM users WHERE email = $1")
            .bind(email)
            .fetch_optional(&state.pool)
            .await?;
    if let Some((id, user_email)) = by_email {
        sqlx::query("UPDATE users SET google_sub = $1 WHERE id = $2")
            .bind(google_sub)
            .bind(id)
            .execute(&state.pool)
            .await?;
        let username = current_username(&state.pool, id).await?;
        return issue_pair(state, id, &user_email, username, None).await;
    }

    // 3. New user — no password.
    let id = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO users (id, email, password_hash, google_sub) VALUES ($1, $2, NULL, $3)",
    )
    .bind(id)
    .bind(email)
    .bind(google_sub)
    .execute(&state.pool)
    .await?;
    issue_pair(state, id, email, None, None).await
}

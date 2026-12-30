//! Songnest accounts and sync API.
//!
//! Handles ONLY user accounts (sign-up / sign-in / tokens) and liked-songs
//! sync. It never touches yt-dlp, audio, or the music library — that stays
//! in `songnest-server`.

pub mod config;
pub mod db;
pub mod error;
pub mod password;
pub mod ratelimit;
pub mod routes;
pub mod storage;
pub mod tokens;
pub mod username;

use axum::{
    Router,
    http::HeaderValue,
    routing::{get, post, put},
};
use std::time::Duration;
use tower_http::cors::{AllowHeaders, AllowMethods, AllowOrigin, CorsLayer};
use tower_http::limit::RequestBodyLimitLayer;

use crate::{config::Config, ratelimit::RateLimitLayer};

/// Shared state for all handlers.
#[derive(Clone)]
pub struct AppState {
    pub pool: db::Pool,
    pub config: Config,
    /// Neon Object Storage. `None` when the `AWS_*` env is absent (local
    /// dev without storage) — avatar endpoints answer 503, the rest works.
    pub storage: Option<storage::Storage>,
}

/// Build the router. Split from [`run`] so tests can mount it in-process.
pub fn router(state: AppState) -> Router {
    Router::new()
        .route("/health", get(routes::health::health))
        .route("/webhooks/github", post(routes::webhook::github_webhook))
        .merge(auth_router(&state))
        .layer(RequestBodyLimitLayer::new(state.config.max_body_bytes))
        .layer(strict_cors(&state.config))
        .with_state(state)
}

/// Credential endpoints with a per-IP brute-force guard (token bucket:
/// `auth_per_minute` requests per 60s window).
///
/// NOTE: behind the Caddy reverse proxy the peer IP is loopback for all
/// clients; per-user throttling on top is a TODO once login-identity
/// keying is added (see routes::auth).
fn auth_router(state: &AppState) -> Router<AppState> {
    // Credential endpoints only: /me and /sync/* stay outside the
    // brute-force budget (sync pulls run on every launch).
    Router::new()
        .route("/auth/signup", post(routes::auth::signup))
        .route("/auth/login", post(routes::auth::login))
        .route("/auth/refresh", post(routes::auth::refresh))
        .route("/auth/logout", post(routes::auth::logout))
        .route("/auth/github/start", get(routes::github::start))
        .route("/auth/github/callback", post(routes::github::callback))
        .route(
            "/auth/github/web-callback",
            get(routes::github::web_callback),
        )
        .route("/auth/google/start", get(routes::google::start))
        .route("/auth/google/callback", post(routes::google::callback))
        .route(
            "/auth/google/native-token",
            post(routes::google::native_token),
        )
        .route(
            "/auth/google/web-callback",
            get(routes::google::web_callback),
        )
        .layer(RateLimitLayer::new(
            state.config.auth_per_minute.max(1) as u32,
            Duration::from_secs(60),
        ))
        .merge(api_router())
}

fn api_router() -> Router<AppState> {
    Router::new()
        .route("/me", get(routes::auth::me))
        .route("/me/username", put(routes::username::set_username))
        .route("/me/email", put(routes::auth::change_email))
        // GitHub device flow polls every few seconds — it lives outside the
        // per-IP auth budget (device codes are unguessable, polling a dead
        // code just 410s). The redirect flow stays rate-limited above.
        .route(
            "/auth/github/device/start",
            post(routes::github::device_start),
        )
        .route(
            "/auth/github/device/poll",
            post(routes::github::device_poll),
        )
        .route(
            "/me/avatar",
            put(routes::avatar::put_avatar).delete(routes::avatar::delete_avatar),
        )
        .route("/sync/likes", get(routes::sync::pull_likes))
        .route("/sync/likes", post(routes::sync::push_likes))
}

/// Exact-match CORS: only configured origins, common API methods/headers.
/// Everything else (credentials, exposed headers, wildcards) stays off.
fn strict_cors(config: &Config) -> CorsLayer {
    let allowed: Vec<HeaderValue> = config
        .cors_origins
        .iter()
        .filter_map(|o| HeaderValue::from_str(o).ok())
        .collect();
    CorsLayer::new()
        .allow_origin(AllowOrigin::predicate(move |origin: &HeaderValue, _| {
            allowed.iter().any(|a| a.as_bytes() == origin.as_bytes())
        }))
        .allow_methods(AllowMethods::mirror_request())
        .allow_headers(AllowHeaders::mirror_request())
}

/// Serve the API until killed.
pub async fn run(state: AppState) -> Result<(), error::AppError> {
    let app = router(state.clone());
    let listener = tokio::net::TcpListener::bind(state.config.bind).await?;
    tracing::info!("songnest-accounts listening on {}", state.config.bind);
    axum::serve(listener, app).await?;
    Ok(())
}

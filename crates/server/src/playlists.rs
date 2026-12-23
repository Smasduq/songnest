use axum::{
    extract::{Path, State},
    http::StatusCode,
    response::IntoResponse,
    Json,
};
use serde::{Deserialize, Serialize};
use std::sync::Arc;

use crate::{word_tokens, AppState, DzSearch, DzTrack};

const BROWSER_UA: &str = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36";

pub(crate) fn ensure_playlist_schema(db: &rusqlite::Connection) -> anyhow::Result<()> {
    db.execute_batch(
        "CREATE TABLE IF NOT EXISTS playlists (
            id INTEGER PRIMARY KEY,
            name TEXT NOT NULL,
            source_url TEXT NOT NULL DEFAULT '',
            cover_url TEXT NOT NULL DEFAULT '',
            created_at INTEGER NOT NULL
        );
        CREATE TABLE IF NOT EXISTS playlist_tracks (
            playlist_id INTEGER NOT NULL,
            position INTEGER NOT NULL,
            deezer_id INTEGER NOT NULL,
            title TEXT NOT NULL,
            artist TEXT NOT NULL,
            album TEXT NOT NULL DEFAULT '',
            duration INTEGER NOT NULL DEFAULT 0,
            cover TEXT NOT NULL DEFAULT '',
            PRIMARY KEY (playlist_id, deezer_id)
        );",
    )?;
    Ok(())
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub(crate) struct PlaylistTrackInput {
    pub dz: i64,
    pub title: String,
    pub artist: String,
    #[serde(default)]
    pub album: String,
    #[serde(default)]
    pub duration: i64,
    #[serde(default)]
    pub cover: String,
}

#[derive(Debug, Deserialize)]
pub(crate) struct CreatePlaylistBody {
    pub name: String,
    #[serde(default)]
    pub source_url: String,
    #[serde(default)]
    pub cover_url: String,
    #[serde(default)]
    pub tracks: Vec<PlaylistTrackInput>,
}

#[derive(Debug, Deserialize)]
pub(crate) struct AddTracksBody {
    pub tracks: Vec<PlaylistTrackInput>,
}

#[derive(Debug, Deserialize)]
pub(crate) struct SpotifyPreviewBody {
    #[serde(default)]
    pub url: String,
    #[serde(default)]
    pub csv: String,
    #[serde(default)]
    pub name: String,
}

#[derive(Debug, Clone, Serialize)]
pub(crate) struct SpotifyTrackInfo {
    pub title: String,
    pub artist: String,
    pub duration: i64,
    pub uri: String,
}

#[derive(Debug, Clone, Serialize)]
pub(crate) struct MatchedTrack {
    pub dz: u64,
    pub title: String,
    pub artist: String,
    pub album: String,
    pub duration: u32,
    pub cover: String,
    pub confidence: i32,
}

#[derive(Debug, Clone, Serialize)]
pub(crate) struct PreviewTrackItem {
    pub spotify: SpotifyTrackInfo,
    #[serde(rename = "match")]
    pub matched: Option<MatchedTrack>,
}

#[derive(Debug, Serialize)]
pub(crate) struct SpotifyPreviewResponse {
    pub playlist_name: String,
    pub cover_url: String,
    pub source_url: String,
    pub total_tracks: usize,
    pub matched_count: usize,
    pub truncated: bool,
    pub tracks: Vec<PreviewTrackItem>,
}

pub(crate) async fn api_playlists(State(s): State<AppState>) -> impl IntoResponse {
    let db = s.db.lock().unwrap();
    let rows: Vec<serde_json::Value> = db
        .prepare(
            "SELECT p.id, p.name, p.source_url, p.cover_url, p.created_at,
                    (SELECT COUNT(*) FROM playlist_tracks pt WHERE pt.playlist_id = p.id) AS track_count
             FROM playlists p
             ORDER BY p.created_at DESC, p.id DESC",
        )
        .map(|mut st| {
            st.query_map([], |r| {
                Ok(serde_json::json!({
                    "id": r.get::<_, i64>(0)?,
                    "name": r.get::<_, String>(1)?,
                    "source_url": r.get::<_, String>(2)?,
                    "cover_url": r.get::<_, String>(3)?,
                    "created_at": r.get::<_, i64>(4)?,
                    "track_count": r.get::<_, i64>(5)?,
                }))
            })
            .unwrap()
            .filter_map(|r| r.ok())
            .collect()
        })
        .unwrap_or_default();
    Json(rows)
}

pub(crate) async fn api_create_playlist(
    State(s): State<AppState>,
    Json(body): Json<CreatePlaylistBody>,
) -> impl IntoResponse {
    let name = body.name.trim();
    if name.is_empty() {
        return (StatusCode::BAD_REQUEST, "playlist name is required").into_response();
    }
    let cover_url = if !body.cover_url.trim().is_empty() {
        body.cover_url.trim().to_string()
    } else {
        body.tracks
            .iter()
            .find(|t| !t.cover.trim().is_empty())
            .map(|t| t.cover.trim().to_string())
            .unwrap_or_default()
    };

    let mut db = s.db.lock().unwrap();
    let tx = match db.transaction() {
        Ok(tx) => tx,
        Err(_) => return StatusCode::INTERNAL_SERVER_ERROR.into_response(),
    };
    if tx
        .execute(
            "INSERT INTO playlists (name, source_url, cover_url, created_at)
             VALUES (?1, ?2, ?3, strftime('%s','now'))",
            rusqlite::params![name, body.source_url.trim(), cover_url],
        )
        .is_err()
    {
        return StatusCode::INTERNAL_SERVER_ERROR.into_response();
    }
    let playlist_id = tx.last_insert_rowid();
    let mut inserted = 0usize;
    for (idx, t) in body.tracks.iter().enumerate() {
        if t.dz <= 0 || t.title.trim().is_empty() {
            continue;
        }
        if tx
            .execute(
                "INSERT OR IGNORE INTO playlist_tracks
                 (playlist_id, position, deezer_id, title, artist, album, duration, cover)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
                rusqlite::params![
                    playlist_id,
                    idx as i64,
                    t.dz,
                    t.title.trim(),
                    t.artist.trim(),
                    t.album.trim(),
                    t.duration,
                    t.cover.trim()
                ],
            )
            .is_ok()
        {
            inserted += 1;
        }
    }
    if tx.commit().is_err() {
        return StatusCode::INTERNAL_SERVER_ERROR.into_response();
    }
    Json(serde_json::json!({
        "id": playlist_id,
        "name": name,
        "cover_url": cover_url,
        "track_count": inserted,
    }))
    .into_response()
}

pub(crate) async fn api_get_playlist(
    State(s): State<AppState>,
    Path(id): Path<i64>,
) -> impl IntoResponse {
    let db = s.db.lock().unwrap();
    let header: Option<(i64, String, String, String, i64)> = db
        .query_row(
            "SELECT id, name, source_url, cover_url, created_at FROM playlists WHERE id = ?1",
            [id],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?)),
        )
        .ok();
    let Some((pid, name, source_url, cover_url, created_at)) = header else {
        return StatusCode::NOT_FOUND.into_response();
    };
    let tracks: Vec<serde_json::Value> = db
        .prepare(
            "SELECT deezer_id, title, artist, album, duration, cover
             FROM playlist_tracks
             WHERE playlist_id = ?1
             ORDER BY position ASC",
        )
        .map(|mut st| {
            st.query_map([pid], |r| {
                Ok(serde_json::json!({
                    "dz": r.get::<_, i64>(0)?,
                    "title": r.get::<_, String>(1)?,
                    "artist": r.get::<_, String>(2)?,
                    "album": r.get::<_, String>(3)?,
                    "duration": r.get::<_, i64>(4)?,
                    "cover": r.get::<_, String>(5)?,
                }))
            })
            .unwrap()
            .filter_map(|r| r.ok())
            .collect()
        })
        .unwrap_or_default();

    Json(serde_json::json!({
        "id": pid,
        "name": name,
        "source_url": source_url,
        "cover_url": cover_url,
        "created_at": created_at,
        "tracks": tracks,
    }))
    .into_response()
}

pub(crate) async fn api_delete_playlist(
    State(s): State<AppState>,
    Path(id): Path<i64>,
) -> impl IntoResponse {
    let db = s.db.lock().unwrap();
    let changed = db
        .execute("DELETE FROM playlists WHERE id = ?1", [id])
        .unwrap_or(0);
    if changed == 0 {
        return StatusCode::NOT_FOUND.into_response();
    }
    db.execute("DELETE FROM playlist_tracks WHERE playlist_id = ?1", [id])
        .ok();
    Json(serde_json::json!({ "deleted": true })).into_response()
}

pub(crate) async fn api_add_playlist_tracks(
    State(s): State<AppState>,
    Path(id): Path<i64>,
    Json(body): Json<AddTracksBody>,
) -> impl IntoResponse {
    let mut db = s.db.lock().unwrap();
    let exists: bool = db
        .query_row("SELECT 1 FROM playlists WHERE id = ?1", [id], |_| Ok(()))
        .is_ok();
    if !exists {
        return StatusCode::NOT_FOUND.into_response();
    }
    let start_pos: i64 = db
        .query_row(
            "SELECT COALESCE(MAX(position), -1) + 1 FROM playlist_tracks WHERE playlist_id = ?1",
            [id],
            |r| r.get(0),
        )
        .unwrap_or(0);
    let tx = match db.transaction() {
        Ok(tx) => tx,
        Err(_) => return StatusCode::INTERNAL_SERVER_ERROR.into_response(),
    };
    let mut added = 0usize;
    for (offset, t) in body.tracks.iter().enumerate() {
        if t.dz <= 0 || t.title.trim().is_empty() {
            continue;
        }
        if tx
            .execute(
                "INSERT OR IGNORE INTO playlist_tracks
                 (playlist_id, position, deezer_id, title, artist, album, duration, cover)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
                rusqlite::params![
                    id,
                    start_pos + offset as i64,
                    t.dz,
                    t.title.trim(),
                    t.artist.trim(),
                    t.album.trim(),
                    t.duration,
                    t.cover.trim()
                ],
            )
            .is_ok()
        {
            added += 1;
        }
    }
    if tx.commit().is_err() {
        return StatusCode::INTERNAL_SERVER_ERROR.into_response();
    }
    Json(serde_json::json!({ "added": added })).into_response()
}

pub(crate) async fn api_remove_playlist_track(
    State(s): State<AppState>,
    Path((id, dz)): Path<(i64, i64)>,
) -> impl IntoResponse {
    let db = s.db.lock().unwrap();
    let changed = db
        .execute(
            "DELETE FROM playlist_tracks WHERE playlist_id = ?1 AND deezer_id = ?2",
            rusqlite::params![id, dz],
        )
        .unwrap_or(0);
    if changed == 0 {
        return StatusCode::NOT_FOUND.into_response();
    }
    Json(serde_json::json!({ "removed": true })).into_response()
}

/// Extract a Spotify playlist ID from a URL or `spotify:playlist:<id>` URI.
pub(crate) fn extract_spotify_playlist_id(input: &str) -> Option<String> {
    let trimmed = input.trim();
    if let Some(rest) = trimmed.strip_prefix("spotify:playlist:") {
        let id: String = rest
            .chars()
            .take_while(|c| c.is_ascii_alphanumeric())
            .collect();
        if !id.is_empty() {
            return Some(id);
        }
    }
    if let Some(pos) = trimmed.find("/playlist/") {
        let rest = &trimmed[pos + "/playlist/".len()..];
        let id: String = rest
            .chars()
            .take_while(|c| c.is_ascii_alphanumeric())
            .collect();
        if !id.is_empty() {
            return Some(id);
        }
    }
    None
}

/// Parse `<script id="__NEXT_DATA__" type="application/json">...</script>` from
/// Spotify's embed playlist HTML.
pub(crate) fn parse_spotify_embed_html(
    html: &str,
) -> anyhow::Result<(String, String, Vec<SpotifyTrackInfo>, bool)> {
    let marker = r#"<script id="__NEXT_DATA__" type="application/json">"#;
    let start = html
        .find(marker)
        .ok_or_else(|| anyhow::anyhow!("Spotify embed page did not include playlist data"))?
        + marker.len();
    let end = html[start..]
        .find("</script>")
        .ok_or_else(|| anyhow::anyhow!("malformed __NEXT_DATA__ block"))?
        + start;
    let json_str = &html[start..end];
    let root: serde_json::Value = serde_json::from_str(json_str)?;
    let entity = root
        .pointer("/props/pageProps/state/data/entity")
        .ok_or_else(|| anyhow::anyhow!("playlist entity missing from Spotify embed"))?;

    let name = entity
        .get("name")
        .or_else(|| entity.get("title"))
        .and_then(|v| v.as_str())
        .unwrap_or("Imported Playlist")
        .trim()
        .to_string();

    let cover_url = entity
        .pointer("/coverArt/sources/0/url")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .to_string();

    let track_list = entity
        .get("trackList")
        .and_then(|v| v.as_array())
        .ok_or_else(|| anyhow::anyhow!("playlist has no tracks or is private"))?;

    let truncated = track_list.len() >= 100;
    let mut tracks = Vec::with_capacity(track_list.len());
    for item in track_list {
        let title = item
            .get("title")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .trim()
            .to_string();
        if title.is_empty() {
            continue;
        }
        let artist = item
            .get("subtitle")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .trim()
            .to_string();
        let duration_ms = item
            .get("duration")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        let uri = item
            .get("uri")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();
        tracks.push(SpotifyTrackInfo {
            title,
            artist,
            duration: (duration_ms + 500) / 1000,
            uri,
        });
    }
    Ok((name, cover_url, tracks, truncated))
}

fn split_csv_line(line: &str) -> Vec<String> {
    let mut out = Vec::new();
    let mut cur = String::new();
    let mut in_quotes = false;
    let mut chars = line.chars().peekable();
    while let Some(c) = chars.next() {
        match c {
            '"' => {
                if in_quotes && chars.peek() == Some(&'"') {
                    cur.push('"');
                    chars.next();
                } else {
                    in_quotes = !in_quotes;
                }
            }
            ',' if !in_quotes => {
                out.push(cur.trim().to_string());
                cur.clear();
            }
            _ => cur.push(c),
        }
    }
    out.push(cur.trim().to_string());
    out
}

/// Parse Exportify/Spotlistr CSV or plain-text `Artist - Title` lines.
pub(crate) fn parse_csv_or_text_tracks(input: &str) -> Vec<SpotifyTrackInfo> {
    let lines: Vec<&str> = input
        .lines()
        .map(|l| l.trim())
        .filter(|l| !l.is_empty())
        .collect();
    if lines.is_empty() {
        return Vec::new();
    }

    let first_cols: Vec<String> = split_csv_line(lines[0])
        .into_iter()
        .map(|c| c.to_ascii_lowercase())
        .collect();
    let title_idx = first_cols
        .iter()
        .position(|c| c == "track name" || c == "title" || c == "track" || c == "song");
    let artist_idx = first_cols.iter().position(|c| {
        c == "artist name(s)" || c == "artist name" || c == "artist" || c == "artists"
    });
    let dur_ms_idx = first_cols
        .iter()
        .position(|c| c == "duration (ms)" || c == "duration_ms");
    let uri_idx = first_cols
        .iter()
        .position(|c| c == "track uri" || c == "uri" || c == "spotify uri");

    if let (Some(ti), Some(ai)) = (title_idx, artist_idx) {
        let mut tracks = Vec::new();
        for line in lines.iter().skip(1) {
            let cols = split_csv_line(line);
            let title = cols.get(ti).cloned().unwrap_or_default();
            if title.is_empty() {
                continue;
            }
            let artist = cols.get(ai).cloned().unwrap_or_default().replace(';', ", ");
            let duration = dur_ms_idx
                .and_then(|di| cols.get(di))
                .and_then(|s| s.parse::<i64>().ok())
                .map(|ms| (ms + 500) / 1000)
                .unwrap_or(0);
            let uri = uri_idx
                .and_then(|ui| cols.get(ui))
                .cloned()
                .unwrap_or_default();
            tracks.push(SpotifyTrackInfo {
                title,
                artist,
                duration,
                uri,
            });
        }
        return tracks;
    }

    // Plain-text fallback: "Artist - Title" or just "Title" per line.
    lines
        .into_iter()
        .map(|line| {
            if let Some((artist, title)) = line.split_once(" - ") {
                SpotifyTrackInfo {
                    title: title.trim().to_string(),
                    artist: artist.trim().to_string(),
                    duration: 0,
                    uri: String::new(),
                }
            } else {
                SpotifyTrackInfo {
                    title: line.to_string(),
                    artist: String::new(),
                    duration: 0,
                    uri: String::new(),
                }
            }
        })
        .collect()
}

/// Strip parenthetical/bracketed suffixes like `(feat. X)` or `- Remastered`
/// for a cleaner fallback search query.
fn clean_title_for_search(title: &str) -> String {
    let mut out = String::with_capacity(title.len());
    let mut paren_depth = 0usize;
    let mut bracket_depth = 0usize;
    for c in title.chars() {
        match c {
            '(' => paren_depth += 1,
            ')' => paren_depth = paren_depth.saturating_sub(1),
            '[' => bracket_depth += 1,
            ']' => bracket_depth = bracket_depth.saturating_sub(1),
            _ if paren_depth == 0 && bracket_depth == 0 => out.push(c),
            _ => {}
        }
    }
    out.split(" - ")
        .next()
        .unwrap_or(&out)
        .trim()
        .to_string()
}

fn token_overlap_ratio(a: &[String], b: &[String]) -> f32 {
    if a.is_empty() || b.is_empty() {
        return 0.0;
    }
    let hits = a.iter().filter(|tok| b.contains(tok)).count();
    hits as f32 / a.len().max(1) as f32
}

pub(crate) fn score_deezer_candidate(sp: &SpotifyTrackInfo, dz: &DzTrack) -> i32 {
    let sp_title_toks = word_tokens(&sp.title);
    let sp_clean_toks = word_tokens(&clean_title_for_search(&sp.title));
    let dz_title_toks = word_tokens(&dz.title);

    let title_ratio = token_overlap_ratio(&sp_title_toks, &dz_title_toks)
        .max(token_overlap_ratio(&sp_clean_toks, &dz_title_toks));
    let mut score = (title_ratio * 55.0).round() as i32;

    if !sp_clean_toks.is_empty() && sp_clean_toks == dz_title_toks {
        score += 15;
    }

    if !sp.artist.trim().is_empty() {
        let sp_artist_toks = word_tokens(&sp.artist);
        let dz_artist_toks = word_tokens(&dz.artist.name);
        let artist_ratio = token_overlap_ratio(&sp_artist_toks, &dz_artist_toks);
        score += (artist_ratio * 35.0).round() as i32;
    } else {
        score += 15;
    }

    if sp.duration > 0 && dz.duration > 0 {
        let diff = (sp.duration - dz.duration as i64).abs();
        if diff <= 3 {
            score += 20;
        } else if diff <= 10 {
            score += 10;
        } else if diff > 30 {
            score -= 20;
        }
    }
    score
}

async fn match_single_track(http: &reqwest::Client, sp: SpotifyTrackInfo) -> PreviewTrackItem {
    let primary_artist = sp
        .artist
        .split(',')
        .next()
        .unwrap_or(&sp.artist)
        .trim()
        .to_string();
    let queries = [
        if primary_artist.is_empty() {
            sp.title.clone()
        } else {
            format!("{primary_artist} {}", sp.title)
        },
        if primary_artist.is_empty() {
            clean_title_for_search(&sp.title)
        } else {
            format!("{primary_artist} {}", clean_title_for_search(&sp.title))
        },
    ];

    let mut best: Option<(i32, DzTrack)> = None;
    for q in queries {
        let q_trimmed = q.trim();
        if q_trimmed.is_empty() {
            continue;
        }
        let resp = http
            .get("https://api.deezer.com/search")
            .query(&[("q", q_trimmed), ("limit", "5")])
            .timeout(std::time::Duration::from_secs(6))
            .send()
            .await;
        let Ok(r) = resp else { continue };
        let Ok(search) = r.json::<DzSearch>().await else {
            continue;
        };
        for cand in search.data {
            let s = score_deezer_candidate(&sp, &cand);
            if best.as_ref().map(|(bs, _)| s > *bs).unwrap_or(true) {
                best = Some((s, cand));
            }
        }
        if best.as_ref().map(|(s, _)| *s >= 70).unwrap_or(false) {
            break;
        }
    }

    let matched = best.and_then(|(score, dz)| {
        if score < 35 {
            return None;
        }
        Some(MatchedTrack {
            dz: dz.id,
            title: dz.title,
            artist: dz.artist.name,
            album: dz.album.title,
            duration: dz.duration,
            cover: dz.album.cover_big,
            confidence: score.clamp(0, 100),
        })
    });

    PreviewTrackItem {
        spotify: sp,
        matched,
    }
}

pub(crate) async fn api_spotify_preview(
    State(s): State<AppState>,
    Json(body): Json<SpotifyPreviewBody>,
) -> impl IntoResponse {
    let url_in = body.url.trim().to_string();
    let csv_in = body.csv.trim().to_string();
    if url_in.is_empty() && csv_in.is_empty() {
        return (
            StatusCode::BAD_REQUEST,
            "provide either a Spotify playlist URL or CSV/track list",
        )
            .into_response();
    }

    let (mut playlist_name, cover_url, source_url, sp_tracks, truncated) = if !url_in.is_empty() {
        let mut resolved_url = url_in.clone();
        let mut playlist_id = extract_spotify_playlist_id(&resolved_url);
        if playlist_id.is_none() && resolved_url.contains("spotify.link/") {
            if let Ok(resp) = s
                .http
                .get(&resolved_url)
                .header(reqwest::header::USER_AGENT, BROWSER_UA)
                .timeout(std::time::Duration::from_secs(8))
                .send()
                .await
            {
                resolved_url = resp.url().to_string();
                playlist_id = extract_spotify_playlist_id(&resolved_url);
            }
        }
        let Some(pid) = playlist_id else {
            return (
                StatusCode::BAD_REQUEST,
                "invalid Spotify playlist URL (expected open.spotify.com/playlist/... or spotify:playlist:...)",
            )
                .into_response();
        };
        let embed_url = format!("https://open.spotify.com/embed/playlist/{pid}");
        let Ok(resp) = s
            .http
            .get(&embed_url)
            .header(reqwest::header::USER_AGENT, BROWSER_UA)
            .timeout(std::time::Duration::from_secs(12))
            .send()
            .await
        else {
            return (StatusCode::BAD_GATEWAY, "failed to reach Spotify embed").into_response();
        };
        if !resp.status().is_success() {
            return (
                StatusCode::BAD_GATEWAY,
                format!("Spotify returned HTTP {}", resp.status().as_u16()),
            )
                .into_response();
        }
        let Ok(html) = resp.text().await else {
            return (StatusCode::BAD_GATEWAY, "failed to read Spotify response").into_response();
        };
        match parse_spotify_embed_html(&html) {
            Ok((name, cover, tracks, trunc)) => (name, cover, resolved_url, tracks, trunc),
            Err(e) => return (StatusCode::UNPROCESSABLE_ENTITY, e.to_string()).into_response(),
        }
    } else {
        let tracks = parse_csv_or_text_tracks(&csv_in);
        if tracks.is_empty() {
            return (
                StatusCode::BAD_REQUEST,
                "no tracks found in CSV or text input",
            )
                .into_response();
        }
        let name = if body.name.trim().is_empty() {
            "Imported Playlist".to_string()
        } else {
            body.name.trim().to_string()
        };
        (name, String::new(), String::new(), tracks, false)
    };

    if !body.name.trim().is_empty() {
        playlist_name = body.name.trim().to_string();
    }

    let total_tracks = sp_tracks.len();
    let sem = Arc::new(tokio::sync::Semaphore::new(5));
    let mut set = tokio::task::JoinSet::new();
    for (idx, sp) in sp_tracks.into_iter().enumerate() {
        let http = s.http.clone();
        let permit_sem = sem.clone();
        set.spawn(async move {
            let _permit = permit_sem.acquire_owned().await;
            (idx, match_single_track(&http, sp).await)
        });
    }

    let mut indexed: Vec<(usize, PreviewTrackItem)> = Vec::with_capacity(total_tracks);
    while let Some(res) = set.join_next().await {
        if let Ok(item) = res {
            indexed.push(item);
        }
    }
    indexed.sort_by_key(|(idx, _)| *idx);
    let tracks: Vec<PreviewTrackItem> = indexed.into_iter().map(|(_, item)| item).collect();
    let matched_count = tracks.iter().filter(|t| t.matched.is_some()).count();

    Json(SpotifyPreviewResponse {
        playlist_name,
        cover_url,
        source_url,
        total_tracks,
        matched_count,
        truncated,
        tracks,
    })
    .into_response()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{DzAlbum, DzArtist};

    #[test]
    fn extracts_spotify_playlist_ids() {
        assert_eq!(
            extract_spotify_playlist_id("https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=abc"),
            Some("37i9dQZF1DXcBWIGoYBM5M".to_string())
        );
        assert_eq!(
            extract_spotify_playlist_id("spotify:playlist:37i9dQZF1DXcBWIGoYBM5M"),
            Some("37i9dQZF1DXcBWIGoYBM5M".to_string())
        );
        assert_eq!(
            extract_spotify_playlist_id("https://open.spotify.com/track/12345"),
            None
        );
    }

    #[test]
    fn parses_embed_next_data() {
        let html = r#"<html><body><script id="__NEXT_DATA__" type="application/json">{"props":{"pageProps":{"state":{"data":{"entity":{"name":"Chill Vibes","coverArt":{"sources":[{"url":"https://i.scdn.co/image/abc"}]},"trackList":[{"title":"Midnight City","subtitle":"M83","duration":243000,"uri":"spotify:track:1"}]}}}}}}</script></body></html>"#;
        let (name, cover, tracks, truncated) = parse_spotify_embed_html(html).unwrap();
        assert_eq!(name, "Chill Vibes");
        assert_eq!(cover, "https://i.scdn.co/image/abc");
        assert!(!truncated);
        assert_eq!(tracks.len(), 1);
        assert_eq!(tracks[0].title, "Midnight City");
        assert_eq!(tracks[0].artist, "M83");
        assert_eq!(tracks[0].duration, 243);
    }

    #[test]
    fn parses_exportify_csv_with_quotes() {
        let csv = "Track URI,Track Name,Artist Name(s),Album Name,Duration (ms)\n\
                   spotify:track:1,\"Hello, World\",\"Daft Punk, Pharrell\",Random Access Memories,245000\n\
                   spotify:track:2,Nights,Frank Ocean,Blonde,307000\n";
        let tracks = parse_csv_or_text_tracks(csv);
        assert_eq!(tracks.len(), 2);
        assert_eq!(tracks[0].title, "Hello, World");
        assert_eq!(tracks[0].artist, "Daft Punk, Pharrell");
        assert_eq!(tracks[0].duration, 245);
        assert_eq!(tracks[1].title, "Nights");
        assert_eq!(tracks[1].duration, 307);
    }

    #[test]
    fn parses_plain_text_tracks() {
        let text = "M83 - Midnight City\nFrank Ocean - Nights\n";
        let tracks = parse_csv_or_text_tracks(text);
        assert_eq!(tracks.len(), 2);
        assert_eq!(tracks[0].artist, "M83");
        assert_eq!(tracks[0].title, "Midnight City");
    }

    #[test]
    fn scores_deezer_candidate_accurately() {
        let sp = SpotifyTrackInfo {
            title: "Midnight City".to_string(),
            artist: "M83".to_string(),
            duration: 243,
            uri: String::new(),
        };
        let good = DzTrack {
            id: 1,
            title: "Midnight City".to_string(),
            duration: 244,
            artist: DzArtist {
                name: "M83".to_string(),
            },
            album: DzAlbum {
                title: "Hurry Up, We're Dreaming".to_string(),
                cover_big: String::new(),
            },
            preview: String::new(),
            contributors: vec![],
            title_short: String::new(),
            title_version: String::new(),
        };
        let bad = DzTrack {
            id: 2,
            title: "Midnight City (Slowed + Reverb)".to_string(),
            duration: 310,
            artist: DzArtist {
                name: "Random Cover".to_string(),
            },
            album: DzAlbum {
                title: "Covers".to_string(),
                cover_big: String::new(),
            },
            preview: String::new(),
            contributors: vec![],
            title_short: String::new(),
            title_version: String::new(),
        };
        assert!(score_deezer_candidate(&sp, &good) > score_deezer_candidate(&sp, &bad));
        assert!(score_deezer_candidate(&sp, &good) >= 90);
    }

    #[test]
    fn playlist_schema_creates_tables() {
        let conn = rusqlite::Connection::open_in_memory().unwrap();
        ensure_playlist_schema(&conn).unwrap();
        conn.execute(
            "INSERT INTO playlists (name, source_url, cover_url, created_at) VALUES ('Test', '', '', 1)",
            [],
        )
        .unwrap();
        let count: i64 = conn
            .query_row("SELECT COUNT(*) FROM playlists", [], |r| r.get(0))
            .unwrap();
        assert_eq!(count, 1);
    }
}

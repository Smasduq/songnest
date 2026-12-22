use serde::{Deserialize, Serialize};
use std::process::Command;
use std::sync::RwLock;

#[cfg(feature = "songnestpy")]
use songnest_extract::{Extractor, SongnestPyExtractor};

/// YouTube backend: yt-dlp subprocess (default) or SongnestPy — yt-dlp
/// running on the embedded CPython interpreter (Chaquopy) inside the
/// Android app, reached over JNI. The phone build uses SongnestPy: there is
/// no subprocess yt-dlp on Android.
#[derive(Clone)]
pub enum Backend {
    YtDlp,
    #[cfg(feature = "songnestpy")]
    SongnestPy(SongnestPyExtractor),
}

impl Backend {
    fn name(&self) -> &'static str {
        match self {
            Backend::YtDlp => "ytdlp",
            #[cfg(feature = "songnestpy")]
            Backend::SongnestPy(_) => "songnestpy",
        }
    }
}

/// Build the on-device backend directly (phone embedder; no env needed).
/// `data_dir` is the app data dir: `<data_dir>/cookies.txt` is handed to
/// yt-dlp when present, anonymous otherwise.
#[cfg(feature = "songnestpy")]
pub fn backend_songnestpy(data_dir: &str) -> anyhow::Result<Backend> {
    Ok(Backend::SongnestPy(SongnestPyExtractor::new(data_dir)))
}

/// Pick the YouTube backend. Desktop only has the yt-dlp subprocess; the
/// phone builds its SongnestPy backend directly (see backend_songnestpy)
/// because the interpreter lives inside the app process.
pub fn backend_from_env() -> anyhow::Result<Backend> {
    let want = std::env::var("SONGNEST_BACKEND").unwrap_or_else(|_| "ytdlp".to_string());
    if want == "ytdlp" {
        return Ok(Backend::YtDlp);
    }
    anyhow::bail!("unknown SONGNEST_BACKEND={want} (only ytdlp on desktop)");
}

#[derive(Deserialize)]
struct DzSearch {
    data: Vec<DzTrack>,
}
#[derive(Deserialize)]
struct DzContributor {
    #[serde(default)]
    name: String,
}
#[derive(Deserialize)]
struct DzTrack {
    id: u64,
    title: String,
    duration: u32,
    artist: DzArtist,
    album: DzAlbum,
    #[serde(default)]
    preview: String,
    #[serde(default)]
    contributors: Vec<DzContributor>,
    #[serde(default)]
    title_short: String,
    #[serde(default)]
    title_version: String,
}
#[derive(Deserialize)]
struct DzArtist {
    name: String,
}
#[derive(Deserialize)]
struct DzAlbum {
    #[serde(default)]
    id: u64,
    title: String,
    cover_big: String,
}

#[derive(Deserialize)]
struct YtList {
    entries: Vec<YtEntry>,
}
#[derive(Deserialize)]
struct YtEntry {
    id: String,
    title: String,
    duration: Option<f64>,
    channel: Option<String>,
}

/// Timestamped trace log for stream/download diagnosis (stderr).
/// `t0` is process start; every line carries elapsed ms so lock waits,
/// subprocess spawns, first bytes and completions can be ordered.
fn trace(tag: &str, msg: String) {
    use std::sync::OnceLock;
    static T0: OnceLock<Instant> = OnceLock::new();
    let t0 = T0.get_or_init(Instant::now);
    eprintln!(
        "[trace {:>9}ms {:<8}] {}",
        t0.elapsed().as_millis(),
        tag,
        msg
    );
}

#[derive(Clone)]
struct AppState {
    db: Db,
    http: reqwest::Client,
    backend: Backend,
    urls: Arc<Mutex<HashMap<String, (String, String, Instant)>>>,
    resolve_lock: Arc<tokio::sync::Mutex<()>>,
    /// max 2 concurrent downloads (anti-bot: look human, not a farm)
    dl_sem: Arc<tokio::sync::Semaphore>,
    /// set when YouTube 429s/bot-checks us; queue + resolves pause meanwhile
    yt_cooldown_until: Arc<Mutex<Option<Instant>>>,
    /// last googlevideo media request: paced player-style, never bursty
    last_media: Arc<tokio::sync::Mutex<Option<Instant>>>,
    /// downloader (yt-dlp binary, JS runtimes, health, updater)
    downloader: DownloaderState,
}

/// Seconds left on the YouTube cooldown, if any.
fn cooled_down(s: &AppState) -> Option<u64> {
    s.yt_cooldown_until
        .lock()
        .unwrap()
        .filter(|t| *t > Instant::now())
        .map(|t| t.duration_since(Instant::now()).as_secs())
}

/// True when backend output smells like throttling/bot-check.
/// 403s land here too: YouTube refuses this way when an IP is throttled
/// (both yt-dlp stderr and direct-fetch errors flow through this).
fn youtube_blocked(text: &str) -> bool {
    text.contains("429")
        || text.contains("403")
        || text.contains("Sign in to confirm")
        || text.contains("bot check")
}

/// Lowercase alphanumeric tokens, with YouTube/Deezer filler stripped.
/// Single letters are kept ("treat u right" needs the "u").
fn word_tokens(s: &str) -> Vec<String> {
    const FILLER: &[&str] = &[
        "official",
        "audio",
        "video",
        "music",
        "lyrics",
        "lyric",
        "visualizer",
        "topic",
        "vevo",
        "records",
        "entertainment",
        "hq",
        "hd",
        "4k",
    ];
    s.to_lowercase()
        .split(|c: char| !c.is_alphanumeric())
        .filter(|w| !w.is_empty() && !FILLER.contains(w))
        .map(|w| w.to_string())
        .collect()
}

/// "Fola, Young Jonn" style artist string: every credited name, deduped.
fn artist_string(t: &DzTrack) -> String {
    let mut names: Vec<String> = t
        .contributors
        .iter()
        .map(|c| c.name.trim().to_string())
        .filter(|n| !n.is_empty())
        .collect();
    if names.is_empty() {
        names.push(t.artist.name.clone());
    }
    let mut seen = std::collections::HashSet::new();
    names.retain(|n| seen.insert(n.to_lowercase()));
    names.join(" ")
}

/// Display version: comma-separated for song cards, player, tags, DB rows.
fn display_artists(t: &DzTrack) -> String {
    let mut names: Vec<String> = t
        .contributors
        .iter()
        .map(|c| c.name.trim().to_string())
        .filter(|n| !n.is_empty())
        .collect();
    if names.is_empty() {
        names.push(t.artist.name.clone());
    }
    let mut seen = std::collections::HashSet::new();
    names.retain(|n| seen.insert(n.to_lowercase()));
    names.join(", ")
}

/// Search/chart payloads omit `contributors`, so featured artists would be
/// lost on song cards. Fill them from the per-track endpoint (concurrent,
/// best-effort with a short timeout — failures keep the main artist).
async fn with_contributors(http: &reqwest::Client, mut tracks: Vec<DzTrack>) -> Vec<DzTrack> {
    let mut set = tokio::task::JoinSet::new();
    for (i, t) in tracks.iter().enumerate() {
        if !t.contributors.is_empty() {
            continue;
        }
        let http = http.clone();
        let id = t.id;
        set.spawn(async move {
            let res = http
                .get(format!("https://api.deezer.com/track/{id}"))
                .timeout(std::time::Duration::from_secs(4))
                .send()
                .await;
            let contributors = match res {
                Ok(r) => r.json::<DzTrack>().await.ok().map(|full| full.contributors),
                Err(_) => None,
            };
            (i, contributors)
        });
    }
    while let Some(res) = set.join_next().await {
        if let Ok((i, Some(contributors))) = res {
            if !contributors.is_empty() {
                tracks[i].contributors = contributors;
            }
        }
    }
    tracks
}

/// Total tracks on a Deezer album, or 0 when unknown. The library uses this
/// to keep an album out of the Albums list until every track is downloaded.
async fn album_track_count(http: &reqwest::Client, album_id: u64) -> i64 {
    #[derive(Deserialize)]
    struct AlbumTracks {
        #[serde(default)]
        total: u32,
        #[serde(default)]
        data: Vec<serde_json::Value>,
    }
    let res = http
        .get(format!(
            "https://api.deezer.com/album/{album_id}/tracks?limit=1"
        ))
        .timeout(std::time::Duration::from_secs(5))
        .send()
        .await;
    match res {
        Ok(r) => r
            .json::<AlbumTracks>()
            .await
            .map(|a| {
                if a.total > 0 {
                    a.total as i64
                } else {
                    a.data.len() as i64
                }
            })
            .unwrap_or(0),
        Err(_) => 0,
    }
}

/// Short title first: "Treat U Right" beats "Treat U Right (Official Audio)".
fn short_title(t: &DzTrack) -> &str {
    if t.title_short.trim().is_empty() {
        &t.title
    } else {
        &t.title_short
    }
}

/// Deezer can keep the version suffix separate from both `title` and
/// `title_short`; include it when searching YouTube.
fn qualified_title(t: &DzTrack) -> String {
    let title = t.title.trim();
    let version = t.title_version.trim();
    if version.is_empty() || title.to_lowercase().contains(&version.to_lowercase()) {
        title.to_string()
    } else {
        format!("{title} {version}")
    }
}

/// Queries tried in order until one scores a confident match.
fn search_queries(t: &DzTrack) -> Vec<String> {
    let artists = artist_string(t);
    let title = short_title(t).trim();
    let mut out = Vec::new();
    // Qualified first: when the full title names a version or a feature
    // the short title drops ("X (Remix)", "X (feat. B)"), searching only
    // the short form returns plain originals to choose from.
    let full = qualified_title(t);
    if !full.is_empty() && full != title {
        out.push(format!("{artists} - {full}"));
    }
    out.extend([
        format!("{artists} - {title}"),
        format!("{artists} {title} official audio"),
        format!("{} {}", t.artist.name, title),
    ]);
    out.iter_mut().for_each(|q| {
        *q = q.split_whitespace().collect::<Vec<_>>().join(" ");
    });
    let mut seen = std::collections::HashSet::new();
    out.into_iter()
        .filter(|q| {
            let k = q.to_lowercase();
            seen.insert(k)
        })
        .collect()
}

/// Fraction of the track's title tokens present in the YouTube title.
fn title_coverage(yt_title: &str, t: &DzTrack) -> f32 {
    let want = word_tokens(short_title(t));
    if want.is_empty() {
        return 1.0;
    }
    let got = yt_title.to_lowercase();
    let hit = want.iter().filter(|w| got.contains(w.as_str())).count();
    hit as f32 / want.len() as f32
}

fn score(e: &YtEntry, t: &DzTrack) -> i32 {
    let mut s = 0;
    // versions the Deezer title demands (remix, live, … — never remaster:
    // same recording, usually untagged on YouTube, see deezer_versions)
    let versions = deezer_versions(t);
    // duration: small gaps are pressing/rounding noise, big gaps are a
    // different cut (remix, extended, compilation)
    if let Some(d) = e.duration {
        let diff = (d as i32 - t.duration as i32).abs();
        if diff <= 2 {
            s += 10;
        } else if diff <= 5 {
            s += 5;
        } else if diff <= 10 {
            s += 0;
        } else if diff > 45 {
            s -= 60;
        } else {
            s -= (diff - 10) * 2;
        }
    }
    if e.channel
        .as_deref()
        .map_or(false, |c| c.ends_with("- Topic"))
    {
        s += 20;
    }
    // The canonical audio upload: title is exactly the song ("STAY") or
    // "Artist - Title", with no "(Official Video)"-style qualifier, and it
    // sits on the artist's own channel. This is the strongest single signal
    // we have — it is the release itself, not a user upload of it — so it
    // is computed once here and used both to skip the collab-feature
    // penalty (topic masters name only the primary artist) and to score
    // the bonus below.
    let artist_trim = t.artist.name.trim().to_lowercase();
    let on_artist_channel = !artist_trim.is_empty()
        && e.channel
            .as_deref()
            .map(|c| c.to_lowercase().starts_with(&artist_trim))
            .unwrap_or(false);
    let bare_master = on_artist_channel && is_bare_title_upload(&e.title, t);
    // same-name guard: the artist must actually match, not just the title
    let artist = t.artist.name.to_lowercase();
    if !artist.is_empty() {
        let chan = e.channel.as_deref().unwrap_or("").to_lowercase();
        if chan.starts_with(&artist) {
            s += 30;
        } else if chan.contains(&artist) {
            s += 15;
        } else {
            s -= 25;
        }
        // every credited artist named in the video title is a strong signal
        let yt = e.title.to_lowercase();
        for name in artist_string(t)
            .to_lowercase()
            .split_whitespace()
            .filter(|w| w.len() > 2)
        {
            if yt.contains(name) {
                s += 8;
            }
        }
        if yt.contains(&artist) {
            s += 10;
        }
        // Collab fidelity: every credited artist should be named somewhere.
        // A video naming only the main artist is usually the solo/original
        // cut, not the collaboration picked on Deezer. The canonical master
        // is exempt: a topic/YouTube-Music upload of a collab is titled
        // with the primary artist alone, so penalising it for "missing"
        // features would disqualify the very recording we want.
        if !bare_master {
            for feat in featured_names(t) {
                if yt.contains(&feat) || chan.contains(&feat) {
                    s += 12;
                } else {
                    s -= 12;
                }
            }
        }
    }
    // the title itself must match: each wanted word found scores up,
    // each missing word scores down hard so a same-artist wrong song
    // can never win (e.g. Fola "Treat U Right" vs Fola "Alone").
    let want = word_tokens(short_title(t));
    let yt = e.title.to_lowercase();
    for w in &want {
        if yt.contains(w) {
            s += 12;
        } else {
            s -= 20;
        }
    }
    // Audio vs video. Deezer tracks are audio, so an "Official Audio"
    // upload is exactly what we want. A music/official *video* is a
    // different edit (longer, video-only sections) — the classic "this
    // isn't the audio" complaint — so it is demoted, not vetoed: it still
    // wins when it is the only upload of the song, but any real audio
    // upload outranks it.
    if yt.contains("official audio") {
        s += 10;
    }
    if [
        "official video",
        "official music video",
        "music video",
        "video letra",
    ]
    .iter()
    .any(|v| yt.contains(v))
    {
        s -= 25;
    }
    // Reward the canonical master decisively: on the artist's channel with
    // a bare title it is the studio recording, and must outrank a verbose
    // "(Official Video)" whose title happens to name every collaborator.
    if bare_master {
        s += 25;
    }
    // Version fidelity: a Deezer remix/live/acoustic is a different
    // recording from the plain original — the video must say so too.
    for v in &versions {
        if yt.contains(v) {
            s += 15;
        } else {
            s -= 30;
        }
    }
    // Version-looking words are only suspicious when Deezer does NOT name
    // them: a "remix" tag on a remix track is the correct answer, not a
    // bootleg signal. These only cost points; [`variant_suspect`] is the
    // hard gate that actually rejects the recording.
    for bad in [
        "lyrics", "cover", "karaoke", "slowed", "sped up", "tiktok", "reverb", "8d",
    ] {
        if yt.contains(bad) && !versions.iter().any(|v| *v == bad) {
            s -= 20;
        }
    }
    s
}

/// True when a candidate is the canonical audio upload of exactly this
/// track: its title is the song title alone ("STAY"), or "Artist - Title"
/// with the artist and title exact on both sides, and carries no trailing
/// "(…)"/"[…]" qualifier. Streams on auto-generated music channels are
/// titled like this because they *are* the release, not a user upload *of*
/// it — the "STAY" master that the fuller-titled "Official Lyric Video"
/// otherwise outranks.
///
/// Deliberately strict: any parenthesised suffix ("Official Video",
/// "Lyric Video", "Live", "Remix") makes it a qualified upload, which the
/// rest of the scorer already knows how to weigh. Whether it is really the
/// artist's own upload is left to the caller's channel bonus, not decided
/// here.
fn is_bare_title_upload(yt_title: &str, t: &DzTrack) -> bool {
    let title = short_title(t).trim().to_lowercase();
    if title.is_empty() {
        return false;
    }
    let yt = yt_title.trim().to_lowercase();
    // Any "(…)" / "[…]" qualifier is a version tag; those are weighed
    // elsewhere, never treated as the bare release.
    if yt.contains('(') || yt.contains('[') {
        return false;
    }
    if yt == title {
        return true;
    }
    let artist = t.artist.name.trim().to_lowercase();
    if artist.is_empty() {
        return false;
    }
    // Only "artist - title" / "title - artist" count, with both halves
    // exact. A bare title carrying any other dash-separated suffix
    // ("STAY - Remastered") is not the plain release.
    match split_on_dash(&yt) {
        Some((left, right)) => {
            (left == artist && right == title) || (left == title && right == artist)
        }
        None => false,
    }
}

/// Split `s` on the first "-", "–", "—", ":" or "|", trimming both halves
/// and honouring multi-byte separators.
fn split_on_dash(s: &str) -> Option<(&str, &str)> {
    for (i, c) in s.char_indices() {
        if matches!(c, '-' | '–' | '—' | ':' | '|') {
            let left = s[..i].trim();
            let right = s[i + c.len_utf8()..].trim();
            return Some((left, right));
        }
    }
    None
}

/// Version tags in the Deezer title that denote a *different recording*.
/// Single words match whole tokens ("Alive" must not demand "live");
/// "remaster" is deliberately excluded (same recording, rarely tagged).
fn deezer_versions(t: &DzTrack) -> Vec<&'static str> {
    const SINGLE: &[&str] = &[
        "remix", "live", "acoustic", "unplugged", "cover", "karaoke", "slowed", "reverb", "8d",
        "tiktok", "instrumental", "acapella", "nightcore",
    ];
    const PHRASE: &[&str] = &["sped up", "slow reverb", "a cappella"];
    let full = format!("{} {} {}", t.title, t.title_short, t.title_version).to_lowercase();
    let toks: std::collections::HashSet<&str> = full
        .split(|c: char| !c.is_alphanumeric())
        .filter(|w| !w.is_empty())
        .collect();
    let mut out: Vec<&'static str> =
        SINGLE.iter().copied().filter(|v| toks.contains(v)).collect();
    out.extend(PHRASE.iter().copied().filter(|v| full.contains(v)));
    out
}

/// Non-main credited artists, lowercase: contributors plus "(feat. X)"
/// names parsed out of the title itself (payloads without contributors).
fn featured_names(t: &DzTrack) -> Vec<String> {
    let main = t.artist.name.trim().to_lowercase();
    let mut names: Vec<String> = t
        .contributors
        .iter()
        .map(|c| c.name.trim().to_lowercase())
        .filter(|n| !n.is_empty() && *n != main)
        .collect();
    names.extend(feat_from_title(&t.title));
    names.extend(feat_from_title(&t.title_short));
    let mut seen = std::collections::HashSet::new();
    names.retain(|n| *n != main && seen.insert(n.clone()));
    names
}

/// "Song (feat. A & B)" -> ["a", "b"]. Only parenthesized/bracketed
/// credits count, so ordinary words ("defeat") can never match.
fn feat_from_title(title: &str) -> Vec<String> {
    let lower = title.to_lowercase();
    let mut out = Vec::new();
    for (open, close) in [('(', ')'), ('[', ']')] {
        let mut search = 0;
        while let Some(o) = lower[search..].find(open) {
            let o = search + o;
            let Some(c) = lower[o..].find(close) else {
                break;
            };
            let c = o + c;
            let inner = lower[o + 1..c].trim();
            // "featuring" before "feat": prefix order matters.
            let mut rest = None;
            for marker in ["featuring", "feat.", "feat", "ft.", "ft"] {
                if let Some(r) = inner.strip_prefix(marker) {
                    rest = Some(r);
                    break;
                }
            }
            if let Some(r) = rest {
                let mut parts = vec![r.to_string()];
                for sep in [" and ", " x ", " feat. ", " ft. ", " with "] {
                    parts = parts
                        .iter()
                        .flat_map(|p| p.split(sep).map(|x| x.to_string()).collect::<Vec<_>>())
                        .collect();
                }
                for p in parts
                    .iter()
                    .flat_map(|p| p.split([',', '&', '+', '/', ';']).collect::<Vec<_>>())
                {
                    let name = p.trim().trim_matches(['.', ' ']).to_string();
                    if !name.is_empty() {
                        out.push(name);
                    }
                }
            }
            search = c + 1;
        }
    }
    out
}

/// Confident match: decent score AND at least half the title words present
/// AND every version the Deezer title demands present in the video title —
/// otherwise it is the plain original, not our recording.
fn is_confident(e: &YtEntry, t: &DzTrack, s: i32) -> bool {
    s >= 25 && title_coverage(&e.title, t) >= 0.5 && versioned_title(&e.title, t)
}

/// Every version tag Deezer names must appear in the video title.
fn versioned_title(yt_title: &str, t: &DzTrack) -> bool {
    let yt = yt_title.to_lowercase();
    deezer_versions(t).iter().all(|v| yt.contains(v))
}

/// Uploads of a *different recording* wearing the same name. YouTube is
/// full of them — "(Live On SNL)", "(Acoustic)", "(Karaoke Version)",
/// "(Traducción al Español)", "1 hour loop" — and they score high enough to
/// win: the artist channel starts with the artist, the duration is close,
/// and every title word is present. Deezer's plain track means the studio
/// recording, so any re-recording tag it did not ask for disqualifies the
/// candidate outright ([`is_confident`] can't catch this because coverage
/// and duration are perfect).
///
/// Tags the Deezer title *does* name are what we are looking for, never a
/// disqualifier; "remaster" is deliberately absent ("same recording,
/// untagged on YouTube"), and `live` matches whole words so "Alive" is safe.
/// `session`/`performance` catch the "(Live at …)" cuts whose own title
/// omits the word "live" (e.g. "The Circle° Sessions", award-show uploads).
fn variant_suspect(yt_title: &str, t: &DzTrack) -> bool {
    const TAGS: &[&str] = &[
        "live",
        "cover",
        "acoustic",
        "unplugged",
        "karaoke",
        "remix",
        "slowed",
        "reverb",
        "8d",
        "nightcore",
        "instrumental",
        "acapella",
        "loop",
        "session",
        "sessions",
        "performance",
        "performing",
    ];
    const PHRASES: &[&str] = &[
        "1 hour",
        "one hour",
        "sped up",
        "slow reverb",
        "a cappella",
        // A "lyric video" / "video letra" is a produced *video* release,
        // not the audio master: it often ships a different mix and its
        // on-screen lyrics drift. Deezer's plain track means the studio
        // audio, so these lose to a genuine audio upload.
        "lyric video",
        "lyrics video",
        "video letra",
    ];
    const UPLOADS: &[&str] = &[
        "traducc",
        "español",
        "espanol",
        "subtitul",
        "letra",
        "翻訳",
        "和訳",
        "歌詞",
    ];
    let versions = deezer_versions(t);
    let yt = yt_title.to_lowercase();
    let toks: std::collections::HashSet<&str> = yt
        .split(|c: char| !c.is_alphanumeric())
        .filter(|w| !w.is_empty())
        .collect();
    if TAGS
        .iter()
        .any(|tag| toks.contains(tag) && !versions.contains(tag))
    {
        return true;
    }
    if PHRASES
        .iter()
        .any(|p| yt.contains(p) && !versions.contains(p))
    {
        return true;
    }
    UPLOADS.iter().any(|u| yt.contains(u))
}

// ---- downloader: yt-dlp binary, JS runtimes, health, updates ----
//
// Runtime minimums below are quoted from
// https://github.com/yt-dlp/yt-dlp/wiki/EJS as fetched on 2026-10-04:
//   deno:      "Minimum supported version: `2.3.0`" (enabled by default)
//   node:      "Minimum supported version: `22.0.0`"
//   bun:       "Minimum supported version: `1.2.11`",
//              "Latest supported version: `1.3.14`",
//              "Support for `bun` is deprecated!"
//   quickjs:   "Minimum supported QuickJS version: `2023-12-9`"
//   quickjs-ng: "All versions of QuickJS-NG are supported."
// Wiki priority order (also in --help): deno, node, quickjs, bun.
const DENO_MIN: (u64, u64, u64) = (2, 3, 0);
const NODE_MIN: (u64, u64, u64) = (22, 0, 0);
const BUN_MIN: (u64, u64, u64) = (1, 2, 11);
const BUN_MAX: (u64, u64, u64) = (1, 3, 14);
const QUICKJS_MIN_DATE: (u64, u64, u64) = (2023, 12, 9);

/// Exact binary names probed on PATH (change 8: nothing else is executed).
const RUNTIME_BINS: &[&str] = &["deno", "node", "bun", "qjs", "quickjs-ng"];

#[derive(Clone, Copy, PartialEq, Eq, Debug, Default, Serialize)]
#[serde(rename_all = "lowercase")]
enum Health {
    Ok,
    #[serde(rename = "rate_limited")]
    RateLimited,
    Outdated,
    Offline,
    #[serde(rename = "js_runtime_missing")]
    JsRuntimeMissing,
    #[default]
    Unknown,
}

#[derive(Clone, Debug, Default, Serialize)]
struct RuntimeInfo {
    name: String,
    version: String,
    supported: bool,
    path: String,
}

#[derive(Clone, Default)]
struct DownloaderInner {
    binary_path: String,
    /// "managed" | "path" | "none"
    binary_source: String,
    version: String,
    latest: Option<String>,
    update_available: bool,
    last_check_at: i64,
    last_update_at: Option<i64>,
    health: Health,
    last_error: String,
    ffmpeg: Option<String>,
    runtimes: Vec<RuntimeInfo>,
    runtime_in_use: Option<String>,
    /// auto | deno | node | bun | quickjs, optionally name:/explicit/path
    runtime_setting: String,
    /// parsed (name, path) from runtime_setting when it carries a path
    setting_path: Option<(String, String)>,
    /// None = unknown (see ejs_note)
    ejs_available: Option<bool>,
    ejs_note: String,
    /// in-flight resolve/download calls; updater waits for 0
    active: u64,
}

#[derive(Clone, Default)]
struct DownloaderState {
    inner: Arc<RwLock<DownloaderInner>>,
}

impl DownloaderState {
    fn read<R>(&self, f: impl FnOnce(&DownloaderInner) -> R) -> R {
        f(&self.inner.read().unwrap())
    }

    /// Hold an in-flight slot (RAII: see ActiveGuard).
    fn hold(&self) -> ActiveGuard {
        self.inner.write().unwrap().active += 1;
        ActiveGuard {
            inner: self.inner.clone(),
        }
    }

    /// (binary, extra args) without the in-flight guard (sync call sites
    /// hold their own guard).
    fn argv(&self) -> anyhow::Result<(String, Vec<String>)> {
        let (bin, name, path) = {
            let d = self.inner.read().unwrap();
            if d.binary_path.is_empty() {
                anyhow::bail!("no yt-dlp binary configured");
            }
            let (name, path) =
                pick_runtime(&d.runtimes, &d.runtime_setting, d.setting_path.as_ref())
                    .unwrap_or_default();
            (d.binary_path.clone(), name, path)
        };
        let mut args = Vec::new();
        if !name.is_empty() {
            args.push("--js-runtimes".to_string());
            args.push(match path {
                Some(p) => format!("{name}:{p}"),
                None => name.clone(),
            });
            self.inner.write().unwrap().runtime_in_use = Some(name);
        } else {
            self.inner.write().unwrap().runtime_in_use = None;
        }
        Ok((bin, args))
    }
}

/// Detect everything about the downloader. Runs at startup (data dir = CWD).
async fn init_downloader() -> DownloaderState {
    let st = DownloaderState::default();
    let (bin, source) = resolve_ytdlp_binary().await;
    let version = if bin.is_empty() {
        String::new()
    } else {
        run_timeout(tokio::process::Command::new(&bin).arg("--version"), 10)
            .await
            .and_then(|o| String::from_utf8(o.stdout).ok())
            .unwrap_or_default()
            .lines()
            .next()
            .unwrap_or("")
            .trim()
            .to_string()
    };
    let (ejs_available, ejs_note) = probe_ejs(&bin, &source).await;
    let ffmpeg = probe_ffmpeg().await;
    let setting_raw = std::fs::read_to_string("js_runtime.txt")
        .map(|s| s.trim().to_string())
        .unwrap_or_default();
    let setting_env = std::env::var("SONGNEST_JS_RUNTIME").unwrap_or_default();
    let (setting, setting_path) = parse_runtime_setting(if setting_raw.is_empty() {
        &setting_env
    } else {
        &setting_raw
    });
    let runtimes = detect_runtimes(setting_path.clone()).await;
    {
        let mut d = st.inner.write().unwrap();
        d.binary_path = bin;
        d.binary_source = source;
        d.version = version;
        d.ejs_available = ejs_available;
        d.ejs_note = ejs_note;
        d.ffmpeg = ffmpeg;
        d.runtime_setting = setting;
        d.setting_path = setting_path;
        d.runtimes = runtimes;
        d.health = Health::Unknown;
    }
    st
}

/// RAII guard: the in-flight counter goes back down on drop, so errors,
/// early returns and panics can never leave it stuck above zero.
struct ActiveGuard {
    inner: Arc<RwLock<DownloaderInner>>,
}

impl Drop for ActiveGuard {
    fn drop(&mut self) {
        if let Ok(mut d) = self.inner.write() {
            d.active = d.active.saturating_sub(1);
        }
    }
}

struct YtDlpCall {
    cmd: tokio::process::Command,
    _guard: ActiveGuard,
}

/// Run a command with a timeout. None on timeout, spawn failure, or non-UTF8 issues.
async fn run_timeout(cmd: &mut tokio::process::Command, secs: u64) -> Option<std::process::Output> {
    tokio::time::timeout(Duration::from_secs(secs), cmd.output())
        .await
        .ok()?
        .ok()
}

/// Parse the first `N.N.N` triple in a --version string.
fn parse_triple(s: &str) -> Option<(u64, u64, u64)> {
    let mut nums = Vec::new();
    let mut cur = String::new();
    for ch in s.chars().chain(std::iter::once(' ')) {
        if ch.is_ascii_digit() {
            cur.push(ch);
        } else if ch == '.' && !cur.is_empty() {
            nums.push(cur.parse::<u64>().ok()?);
            cur = String::new();
        } else if !cur.is_empty() {
            nums.push(cur.parse::<u64>().ok()?);
            cur = String::new();
            if nums.len() == 3 {
                break;
            }
        }
    }
    if nums.len() == 3 {
        Some((nums[0], nums[1], nums[2]))
    } else {
        None
    }
}

/// Parse the first `YYYY-MM-DD` date in a version string (QuickJS style).
fn parse_qjs_date(s: &str) -> Option<(u64, u64, u64)> {
    let bytes = s.as_bytes();
    for i in 0..bytes.len().saturating_sub(9) {
        let w = &s[i..i + 10];
        let parts: Vec<&str> = w.split('-').collect();
        if parts.len() == 3
            && parts[0].len() == 4
            && parts[1].len() == 2
            && parts[2].len() == 2
            && parts.iter().all(|p| p.bytes().all(|b| b.is_ascii_digit()))
        {
            return Some((
                parts[0].parse().ok()?,
                parts[1].parse().ok()?,
                parts[2].parse().ok()?,
            ));
        }
    }
    None
}

/// (name, supported) decision for one probed runtime.
fn classify_runtime(bin: &str, version_out: &str) -> (String, bool) {
    match bin {
        "deno" => (
            "deno".to_string(),
            parse_triple(version_out).is_some_and(|v| v >= DENO_MIN),
        ),
        "node" => (
            "node".to_string(),
            parse_triple(version_out).is_some_and(|v| v >= NODE_MIN),
        ),
        "bun" => (
            "bun".to_string(),
            parse_triple(version_out).is_some_and(|v| v >= BUN_MIN && v <= BUN_MAX),
        ),
        "qjs" => {
            // classic QuickJS prints a date; a quickjs-ng binary answers semver
            if let Some(d) = parse_qjs_date(version_out) {
                ("quickjs".to_string(), d >= QUICKJS_MIN_DATE)
            } else if parse_triple(version_out).is_some() {
                ("quickjs".to_string(), true)
            } else {
                ("quickjs".to_string(), false)
            }
        }
        _ => {
            // "quickjs-ng" binary (or future names): semver or date = supported
            if parse_triple(version_out).is_some() || parse_qjs_date(version_out).is_some() {
                ("quickjs".to_string(), true)
            } else {
                ("quickjs".to_string(), false)
            }
        }
    }
}

/// Probe one binary name with `--version` (8s timeout each).
async fn probe_runtime(bin: &str) -> Option<(String, String)> {
    let out = run_timeout(tokio::process::Command::new(bin).arg("--version"), 8).await?;
    if !out.status.success() {
        return None;
    }
    let text = String::from_utf8(out.stdout).ok()?;
    let version = text.lines().next().unwrap_or("").trim().to_string();
    if version.is_empty() {
        return None;
    }
    Some((bin.to_string(), version))
}

/// Detect runtimes: exact binary names on PATH, or an explicit user path.
async fn detect_runtimes(setting_path: Option<(String, String)>) -> Vec<RuntimeInfo> {
    let mut out = Vec::new();
    if let Some((name, path)) = setting_path {
        // user explicitly set this path: probe exactly it, nothing else extra
        let probed = run_timeout(tokio::process::Command::new(&path).arg("--version"), 8).await;
        if let Some(o) = probed.filter(|o| o.status.success()) {
            let version = String::from_utf8(o.stdout)
                .ok()
                .and_then(|t| t.lines().next().map(|l| l.trim().to_string()))
                .unwrap_or_default();
            let (n, supported) = classify_runtime(&name, &version);
            out.push(RuntimeInfo {
                name: n,
                version,
                supported,
                path,
            });
        }
        return out;
    }
    for bin in RUNTIME_BINS {
        if let Some((_, version)) = probe_runtime(bin).await {
            let (name, supported) = classify_runtime(bin, &version);
            out.push(RuntimeInfo {
                name,
                version,
                supported,
                path: bin.to_string(),
            });
        }
    }
    out
}

/// Pick (runtime name, explicit path or None) for the --js-runtimes arg.
/// Auto order follows the wiki: deno, node, quickjs, bun.
fn pick_runtime(
    runtimes: &[RuntimeInfo],
    setting: &str,
    setting_path: Option<&(String, String)>,
) -> Option<(String, Option<String>)> {
    let want = setting.split(':').next().unwrap_or("auto");
    let usable = |name: &str| {
        runtimes
            .iter()
            .find(|r| r.name == name && r.supported)
            .map(|_| {
                let explicit = setting_path
                    .filter(|(n, _)| n == name)
                    .map(|(_, p)| p.clone());
                (name.to_string(), explicit)
            })
    };
    if want != "auto" {
        return usable(want);
    }
    ["deno", "node", "quickjs", "bun"]
        .into_iter()
        .find_map(usable)
}

/// Split a `name:/path` runtime setting. Returns (name, Option<(name, path)>).
fn parse_runtime_setting(raw: &str) -> (String, Option<(String, String)>) {
    let raw = raw.trim();
    if raw.is_empty() {
        return ("auto".to_string(), None);
    }
    match raw.split_once(':') {
        Some((name, path)) if !path.is_empty() => {
            (name.to_string(), Some((name.to_string(), path.to_string())))
        }
        _ => (raw.to_string(), None),
    }
}
/// Managed binary location inside the app data dir.
fn managed_bin_path() -> std::path::PathBuf {
    let exe = if cfg!(windows) {
        "yt-dlp.exe"
    } else {
        "yt-dlp"
    };
    std::path::Path::new("bin").join(exe)
}

/// Resolve the yt-dlp binary: managed copy -> PATH -> none.
/// Returns (path to exec, source label).
async fn resolve_ytdlp_binary() -> (String, String) {
    let managed = managed_bin_path();
    if managed.exists() {
        return (
            managed.to_string_lossy().into_owned(),
            "managed".to_string(),
        );
    }
    // PATH check without executing anything: an executable file named
    // yt-dlp in any PATH dir (plus .exe on Windows).
    let on_path = std::env::var_os("PATH")
        .map(|paths| {
            std::env::split_paths(&paths).any(|d| {
                #[cfg(windows)]
                if d.join("yt-dlp.exe").is_file() {
                    return true;
                }
                d.join("yt-dlp").is_file()
            })
        })
        .unwrap_or(false);
    if on_path {
        return ("yt-dlp".to_string(), "path".to_string());
    }
    (String::new(), "none".to_string())
}

/// Three-way EJS check. Returns (available, explanation).
/// - managed/standalone binaries bundle yt-dlp-ejs -> true
/// - script installs: probe `import yt_dlp_ejs` with the interpreter from
///   the script's own shebang line (never whatever python3 resolves to)
/// - unidentifiable binaries -> None (unknown), never assumed false:
///   distro packages may ship yt-dlp-ejs separately
async fn probe_ejs(binary: &str, source: &str) -> (Option<bool>, String) {
    if source == "managed" {
        return (
            Some(true),
            "bundled with the official standalone build".to_string(),
        );
    }
    if binary.is_empty() || binary == "yt-dlp" {
        // PATH lookup: find the real file first
        let found = ["yt-dlp", "/usr/bin/yt-dlp", "/usr/local/bin/yt-dlp"]
            .into_iter()
            .find(|p| std::path::Path::new(p).exists());
        match found {
            Some(p) => return probe_ejs_file(p).await,
            None => {
                return (
                    None,
                    "no yt-dlp binary to inspect (PATH lookup failed)".to_string(),
                );
            }
        }
    }
    probe_ejs_file(binary).await
}

async fn probe_ejs_file(path: &str) -> (Option<bool>, String) {
    let bytes = tokio::fs::read(path).await.unwrap_or_default();
    if bytes.is_empty() {
        return (None, "could not read the yt-dlp binary".to_string());
    }
    // ELF / Mach-O / PE = standalone executable -> EJS bundled
    let standalone = bytes.starts_with(b"\x7fELF")
        || bytes.starts_with(b"\xcf\xfa\xed\xfb")
        || bytes.starts_with(b"\xfe\xed\xfa\xce")
        || bytes.starts_with(b"MZ");
    if standalone {
        return (
            Some(true),
            "standalone executable bundles yt-dlp-ejs".to_string(),
        );
    }
    let text = String::from_utf8_lossy(&bytes);
    let first = text.lines().next().unwrap_or("");
    if !(first.starts_with("#!") && first.contains("python")) {
        return (
            None,
            "binary type unrecognized; cannot tell if yt-dlp-ejs is present".to_string(),
        );
    }
    // shebang interpreter, e.g. "#!/usr/bin/python3" (env -S forms included)
    let interp = first
        .trim_start_matches("#!")
        .trim()
        .replace("/usr/bin/env -S ", "")
        .replace("/usr/bin/env ", "");
    let interp = interp.split_whitespace().next().unwrap_or("").to_string();
    if interp.is_empty() {
        return (
            None,
            "shebang interpreter could not be determined".to_string(),
        );
    }
    let ok = run_timeout(
        tokio::process::Command::new(&interp)
            .arg("-c")
            .arg("import yt_dlp_ejs"),
        15,
    )
    .await
    .is_some_and(|o| o.status.success());
    if ok {
        (Some(true), format!("yt_dlp_ejs importable under {interp}"))
    } else {
        (
            None,
            format!(
                "yt_dlp_ejs not importable under {interp}; distro packages may ship it separately"
            ),
        )
    }
}

async fn probe_ffmpeg() -> Option<String> {
    let out = run_timeout(tokio::process::Command::new("ffmpeg").arg("-version"), 8).await?;
    if !out.status.success() {
        return None;
    }
    String::from_utf8(out.stdout)
        .ok()
        .and_then(|t| t.lines().next().map(|l| l.trim().to_string()))
        .filter(|l| !l.is_empty())
}

/// Single entry point for every yt-dlp invocation. Resolves the configured
/// binary plus the `--js-runtimes` choice, and holds the in-flight guard
/// until the returned call is dropped.
fn ytdlp_command(dl: &DownloaderState) -> anyhow::Result<YtDlpCall> {
    let (bin, args) = dl.argv()?;
    let mut cmd = tokio::process::Command::new(&bin);
    cmd.args(&args);
    Ok(YtDlpCall {
        cmd,
        _guard: dl.hold(),
    })
}

/// Compare date-style versions ("2025.01.26", optional suffix).
/// Numeric components compare numerically, extras lexicographically.
fn cmp_date_version(a: &str, b: &str) -> std::cmp::Ordering {
    use std::cmp::Ordering;
    fn parts(s: &str) -> Vec<String> {
        s.split(|c: char| !c.is_ascii_alphanumeric())
            .filter(|p| !p.is_empty())
            .map(|p| p.to_string())
            .collect()
    }
    let (ap, bp) = (parts(a), parts(b));
    for (x, y) in ap.iter().zip(bp.iter()) {
        let ord = match (x.parse::<u64>(), y.parse::<u64>()) {
            (Ok(xn), Ok(yn)) => xn.cmp(&yn),
            _ => x.cmp(y),
        };
        if ord != Ordering::Equal {
            return ord;
        }
    }
    ap.len().cmp(&bp.len())
}

/// Health classification. Order matters: offline -> rate_limited ->
/// js_runtime_missing -> outdated. Only Outdated may trigger an update.
fn classify_failure(stderr_text: &str, io_failed: bool) -> Health {
    let t = stderr_text.to_lowercase();
    if io_failed
        || t.contains("dns")
        || t.contains("network is unreachable")
        || t.contains("connection refused")
        || t.contains("connection timed out")
        || t.contains("temporary failure")
    {
        return Health::Offline;
    }
    if t.contains("429") || t.contains("sign in to confirm") || t.contains("bot check") {
        return Health::RateLimited;
    }
    if t.contains("js runtime")
        || t.contains("javascript runtime")
        || t.contains("challenge solving")
        || t.contains("could not solve")
        || t.contains("ejs script")
        || t.contains("challenge solver")
    {
        return Health::JsRuntimeMissing;
    }
    Health::Outdated
}

/// Where the YouTube cookie jar lives (`SONGNEST_COOKIES` overrides the
/// default `cookies.txt` in the data dir).
fn cookies_file() -> std::path::PathBuf {
    std::path::PathBuf::from(
        std::env::var("SONGNEST_COOKIES").unwrap_or_else(|_| "cookies.txt".to_string()),
    )
}

/// Extra yt-dlp args from the cookie jar.
/// Empty when the file doesn't exist: YouTube works until it 429s us.
fn cookie_args() -> Vec<String> {
    let path = cookies_file();
    if path.exists() {
        vec!["--cookies".to_string(), path.to_string_lossy().into_owned()]
    } else {
        Vec::new()
    }
}

/// Cookie names that prove a browser profile is logged into Google/YouTube
/// (names only — no decryption needed for discovery).
const YT_AUTH_COOKIES: &[&str] = &[
    "SID",
    "LOGIN_INFO",
    "__Secure-1PSID",
    "__Secure-3PSID",
    "__Secure-1PSIDTS",
    "__Secure-3PSIDTS",
];

fn home_dir() -> Option<std::path::PathBuf> {
    std::env::var_os("HOME")
        .map(std::path::PathBuf::from)
        .or_else(|| std::env::var_os("USERPROFILE").map(std::path::PathBuf::from))
}

/// (yt-dlp browser id, config root, firefox schema?) for browsers actually
/// installed on this device. No desktop browser on Android/iOS, so mobile
/// in-process servers simply find nothing and keep the paste fallback.
fn browser_search_roots() -> Vec<(&'static str, std::path::PathBuf, bool)> {
    let mut out: Vec<(&'static str, std::path::PathBuf, bool)> = Vec::new();
    #[cfg(windows)]
    {
        if let Ok(local) = std::env::var("LOCALAPPDATA") {
            let l = std::path::PathBuf::from(local);
            out.extend([
                ("chrome", l.join("Google/Chrome/User Data"), false),
                ("chromium", l.join("Chromium/User Data"), false),
                ("brave", l.join("BraveSoftware/Brave-Browser"), false),
                ("edge", l.join("Microsoft/Edge/User Data"), false),
                ("vivaldi", l.join("Vivaldi"), false),
                ("opera", l.join("Opera Software/Opera Stable"), false),
            ]);
        }
        if let Ok(app) = std::env::var("APPDATA") {
            out.push((
                "firefox",
                std::path::PathBuf::from(app).join("Mozilla/Firefox/Profiles"),
                true,
            ));
        }
    }
    #[cfg(target_os = "macos")]
    {
        if let Some(h) = home_dir() {
            let base = h.join("Library/Application Support");
            out.extend([
                ("chrome", base.join("Google/Chrome"), false),
                ("chromium", base.join("Chromium"), false),
                ("brave", base.join("BraveSoftware/Brave-Browser"), false),
                ("edge", base.join("Microsoft Edge"), false),
                ("vivaldi", base.join("Vivaldi"), false),
                ("opera", base.join("com.operasoftware.Opera"), false),
                ("firefox", base.join("Firefox/Profiles"), true),
            ]);
        }
    }
    #[cfg(target_os = "linux")]
    {
        if let Some(h) = home_dir() {
            out.extend([
                ("chrome", h.join(".config/google-chrome"), false),
                ("chromium", h.join(".config/chromium"), false),
                (
                    "brave",
                    h.join(".config/BraveSoftware/Brave-Browser"),
                    false,
                ),
                ("edge", h.join(".config/microsoft-edge"), false),
                ("vivaldi", h.join(".config/vivaldi"), false),
                ("opera", h.join(".config/opera"), false),
            ]);
            out.push(("firefox", h.join(".mozilla/firefox"), true));
        }
    }
    out.into_iter().filter(|(_, p, _)| p.is_dir()).collect()
}

/// True when a browser cookie DB mentions YouTube/Google auth cookies.
/// Reads names from a temp copy (the live DB may be locked) — values stay
/// encrypted until yt-dlp itself decrypts them during import.
fn profile_has_yt_login(db_src: &std::path::Path, firefox: bool) -> bool {
    let tmp = std::env::temp_dir().join(format!("songnest-ck-{}.sqlite", std::process::id()));
    if std::fs::copy(db_src, &tmp).is_err() {
        return false;
    }
    let found = (|| -> anyhow::Result<bool> {
        let conn = rusqlite::Connection::open(&tmp)?;
        let (table, host_col) = if firefox {
            ("moz_cookies", "host")
        } else {
            ("cookies", "host_key")
        };
        let placeholders = YT_AUTH_COOKIES
            .iter()
            .map(|_| "?")
            .collect::<Vec<_>>()
            .join(",");
        let sql = format!(
            "SELECT 1 FROM {table} WHERE ({host_col} LIKE '%youtube%' OR {host_col} LIKE '%google%') AND name IN ({placeholders}) LIMIT 1"
        );
        let mut st = conn.prepare(&sql)?;
        let mut rows = st.query(rusqlite::params_from_iter(YT_AUTH_COOKIES.iter()))?;
        Ok(rows.next()?.is_some())
    })();
    let _ = std::fs::remove_file(&tmp);
    found.unwrap_or(false)
}

/// (yt-dlp `--cookies-from-browser` spec, UI label) for every local browser
/// profile, logged-into-YouTube profiles first. Non-logged-in profiles are
/// skipped: anonymous cookies can't fix throttling, and each attempt costs
/// a network probe.
fn cookie_import_candidates() -> Vec<(String, String)> {
    let mut out = Vec::new();
    for (id, root, firefox) in browser_search_roots() {
        let mut profiles: Vec<(String, std::path::PathBuf)> = Vec::new();
        if let Ok(rd) = std::fs::read_dir(&root) {
            for e in rd.flatten() {
                if firefox {
                    let db = e.path().join("cookies.sqlite");
                    if db.is_file() {
                        profiles.push((e.file_name().to_string_lossy().into_owned(), db));
                    }
                } else {
                    if !e.file_type().map(|t| t.is_dir()).unwrap_or(false) {
                        continue;
                    }
                    let name = e.file_name().to_string_lossy().into_owned();
                    for db in [e.path().join("Cookies"), e.path().join("Network/Cookies")] {
                        if db.is_file() {
                            profiles.push((name.clone(), db));
                            break;
                        }
                    }
                }
            }
        }
        profiles.sort_by_key(|(n, _)| if n == "Default" { 0 } else { 1 });
        for (profile, db) in profiles {
            if profile_has_yt_login(&db, firefox) {
                out.push((format!("{id}:{profile}"), format!("{id} ({profile})")));
            }
        }
    }
    out
}

fn tmp_has_youtube(tmp: &std::path::Path) -> bool {
    std::fs::read_to_string(tmp)
        .map(|t| {
            t.contains("youtube.com")
                && t.lines().any(|l| {
                    let l = l.trim();
                    !l.starts_with('#') && l.split('\t').count() >= 6
                })
        })
        .unwrap_or(false)
}

fn install_cookies_file(tmp: &std::path::Path, dest: &std::path::Path) -> bool {
    let bytes = match std::fs::read(tmp) {
        Ok(b) => b,
        Err(_) => return false,
    };
    if std::fs::write(dest, &bytes).is_err() {
        return false;
    }
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = std::fs::set_permissions(dest, std::fs::Permissions::from_mode(0o600));
    }
    true
}

/// Try one browser profile: extract its jar to a temp file and validate it
/// with a real YouTube fetch in the same command. Only a jar that defeats
/// the bot check is installed.
async fn try_import_spec(bin: &str, spec: &str, dest: &std::path::Path) -> bool {
    // Linux needs the explicit keyring choice first: yt-dlp's default
    // BASICTEXT backend can't decrypt, so every cookie is silently skipped
    // and the "import" looks successful while fixing nothing.
    let mut specs = vec![spec.to_string()];
    #[cfg(target_os = "linux")]
    {
        if let Some((browser, rest)) = spec.split_once(':') {
            specs.insert(0, format!("{browser}+gnomekeyring:{rest}"));
        }
    }
    for s in &specs {
        let tmp = std::env::temp_dir().join(format!("songnest-cookies-{}.txt", std::process::id()));
        let _ = std::fs::remove_file(&tmp);
        let probe = tokio::time::timeout(
            std::time::Duration::from_secs(120),
            tokio::process::Command::new(bin)
                .args(["--cookies-from-browser", s, "--cookies"])
                .arg(&tmp)
                .args([
                    "--skip-download",
                    "--no-warnings",
                    "--print",
                    "title",
                    "https://www.youtube.com/watch?v=jNQXAC9IVRw",
                ])
                .output(),
        )
        .await;
        let ok = match probe {
            Ok(Ok(out)) => {
                let stdout = String::from_utf8_lossy(&out.stdout);
                let stderr = String::from_utf8_lossy(&out.stderr);
                out.status.success()
                    && !stdout.trim().is_empty()
                    && !youtube_blocked(&stderr)
                    && tmp_has_youtube(&tmp)
            }
            _ => false,
        };
        if ok && install_cookies_file(&tmp, dest) {
            let _ = std::fs::remove_file(&tmp);
            return true;
        }
        let _ = std::fs::remove_file(&tmp);
    }
    false
}

/// Pull YouTube cookies from a browser on this device into the cookie jar.
/// Returns a human label ("chromium (Default)") for the UI toast.
async fn import_browser_cookies(dl: &DownloaderState) -> Result<String, String> {
    let bin = dl.argv().map(|(b, _)| b).map_err(|e| e.to_string())?;
    let dest = cookies_file();
    let cands = cookie_import_candidates();
    if cands.is_empty() {
        return Err(
            "no browser logged into YouTube found on this device — log in, then try again"
                .to_string(),
        );
    }
    for (spec, label) in cands.iter().take(3) {
        if try_import_spec(&bin, spec, &dest).await {
            return Ok(label.clone());
        }
    }
    Err(
        "couldn't read your browser's cookies (the browser may be locked) — try again, or paste an export below"
            .to_string(),
    )
}

/// Background one-shot at startup: no jar installed -> try the device's
/// browsers. Best-effort and quiet on failure (the paste box and the
/// import button remain for manual use).
async fn ensure_cookies(s: AppState) {
    let present = std::fs::metadata(cookies_file())
        .map(|m| m.len() > 0)
        .unwrap_or(false);
    if present || !matches!(s.backend, Backend::YtDlp) {
        return;
    }
    match import_browser_cookies(&s.downloader).await {
        Ok(label) => eprintln!("songnest: imported YouTube cookies from {label}"),
        Err(e) => eprintln!("songnest: automatic cookie import unavailable ({e})"),
    }
}

fn download(dl: &DownloaderState, video_id: &str, out_dir: &str) -> anyhow::Result<String> {
    let template = format!("{out_dir}/%(id)s.%(ext)s");
    let _guard = dl.hold();
    let (bin, js_args) = dl.argv()?;
    let mut args = cookie_args();
    args.extend(js_args);
    args.extend(
        [
            "-f",
            "ba[ext=m4a]/ba",
            "-x",
            "--audio-format",
            "m4a",
            "-o",
            &template,
            &format!("https://youtube.com/watch?v={video_id}"),
        ]
        .into_iter()
        .map(|s| s.to_string()),
    );
    let status = Command::new(&bin).args(&args).status()?;
    anyhow::ensure!(status.success(), "yt-dlp failed");
    Ok(format!("{out_dir}/{video_id}.m4a"))
}

use lofty::picture::{MimeType, Picture, PictureType};
use lofty::prelude::*;
use lofty::probe::Probe;

fn tag_file(path: &str, t: &DzTrack, cover: &[u8]) -> anyhow::Result<()> {
    let mut f = Probe::open(path)?.read()?;
    let tag = match f.primary_tag_mut() {
        Some(tag) => tag,
        None => {
            let ty = f.primary_tag_type();
            f.insert_tag(lofty::tag::Tag::new(ty));
            f.primary_tag_mut().unwrap()
        }
    };
    tag.set_title(t.title.clone());
    tag.set_artist(display_artists(t));
    tag.set_album(t.album.title.clone());
    tag.push_picture(Picture::new_unchecked(
        PictureType::CoverFront,
        Some(MimeType::Jpeg),
        None,
        cover.to_vec(),
    ));
    tag.save_to_path(path, Default::default())?;
    Ok(())
}

use axum::{
    Json, Router,
    body::Body,
    extract::{Path, Query, State},
    http::Request,
    response::IntoResponse,
    routing::{delete, get, post},
};
use std::sync::{Arc, Mutex};
use tower::ServiceExt;
use tower_http::{cors::CorsLayer, services::ServeFile};

type Db = Arc<Mutex<rusqlite::Connection>>;

fn ensure_schema(db: &rusqlite::Connection) -> anyhow::Result<()> {
    db.execute_batch(
        "CREATE TABLE IF NOT EXISTS tracks (
        id INTEGER PRIMARY KEY, title TEXT, artist TEXT, album TEXT,
        duration INTEGER, video_id TEXT UNIQUE, path TEXT)",
    )?;
    // best-effort migration for existing DBs; fails if column already exists
    let _ = db.execute("ALTER TABLE tracks ADD COLUMN cover_url TEXT", []);
    let _ = db.execute("ALTER TABLE tracks ADD COLUMN deezer_id INTEGER", []);
    // album identity + total track count let the library show an album only
    // once every one of its tracks has been downloaded.
    let _ = db.execute("ALTER TABLE tracks ADD COLUMN album_id INTEGER", []);
    let _ = db.execute("ALTER TABLE tracks ADD COLUMN album_tracks INTEGER", []);
    // Deezer track -> YouTube video match, searched once then reused
    db.execute_batch(
        "CREATE TABLE IF NOT EXISTS yt_match (
        deezer_id INTEGER PRIMARY KEY, video_id TEXT NOT NULL,
        score INTEGER NOT NULL, matched_at INTEGER NOT NULL)",
    )?;
    // match algo versioning: rows written by an older scorer/query set are
    // ignored (re-searched once with the current ones) instead of replaying
    // a wrong song forever. Bump MATCH_ALGO when the queries/scorer change.
    let _ = db.execute(
        "ALTER TABLE yt_match ADD COLUMN algo INTEGER NOT NULL DEFAULT 0",
        [],
    );
    // download queue: bulk downloads go here, 2 at a time max
    db.execute_batch(
        "CREATE TABLE IF NOT EXISTS downloads (
        id INTEGER PRIMARY KEY, deezer_id INTEGER NOT NULL,
        video_id TEXT NOT NULL DEFAULT '', status TEXT NOT NULL DEFAULT 'queued',
        progress INTEGER NOT NULL DEFAULT 0, error TEXT,
        queued_at INTEGER NOT NULL, updated_at INTEGER NOT NULL)",
    )?;
    // A job left 'active' by a killed server can never be claimed again —
    // the worker only picks up 'queued' — so every later enqueue for that
    // track would 409 "already queued" forever and the client would show
    // "download failed" on every retry. This runs before any worker is
    // spawned, so every 'active' row is definitionally stale: requeue it.
    db.execute(
        "UPDATE downloads SET status='queued', progress=0, error=NULL,
         updated_at=strftime('%s','now') WHERE status='active'",
        [],
    )?;
    // liked songs: key is "dz:<id>" or "db:<id>"
    db.execute_batch(
        "CREATE TABLE IF NOT EXISTS liked (
        key TEXT PRIMARY KEY, title TEXT NOT NULL, artist TEXT NOT NULL,
        album TEXT NOT NULL DEFAULT '', cover TEXT NOT NULL DEFAULT '',
        liked_at INTEGER NOT NULL)",
    )?;
    // lyrics cache: key is the frontend track id ("dz:<id>" or "db:<id>").
    // Raw LRC + plain text verbatim, fetched_at (unix secs), and the user's
    // per-track sync offset in ms. Checked first so lyrics work offline.
    db.execute_batch(
        "CREATE TABLE IF NOT EXISTS lyrics (
        key TEXT PRIMARY KEY, lrc TEXT, plain TEXT,
        instrumental INTEGER NOT NULL DEFAULT 0,
        fetched_at INTEGER NOT NULL, offset_ms INTEGER NOT NULL DEFAULT 0)",
    )?;
    // user playlists: named collections of tracks. `key` uses the same
    // "dz:<id>" / "db:<id>" identity as likes so a playlist can hold both
    // streamed catalog songs and downloaded library rows.
    db.execute_batch(
        "CREATE TABLE IF NOT EXISTS playlists (
        id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL,
        created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL)",
    )?;
    db.execute_batch(
        "CREATE TABLE IF NOT EXISTS playlist_tracks (
        playlist_id INTEGER NOT NULL, key TEXT NOT NULL,
        title TEXT NOT NULL, artist TEXT NOT NULL DEFAULT '',
        album TEXT NOT NULL DEFAULT '', cover TEXT NOT NULL DEFAULT '',
        duration INTEGER NOT NULL DEFAULT 0, position INTEGER NOT NULL,
        added_at INTEGER NOT NULL, PRIMARY KEY (playlist_id, key))",
    )?;
    Ok(())
}

/// One cached lyrics row: raw LRC, plain text, instrumental flag, offset.
fn lyrics_cached(
    db: &Db,
    key: &str,
) -> Option<(Option<String>, Option<String>, bool, i64)> {
    db.lock().unwrap().query_row(
        "SELECT lrc, plain, instrumental, offset_ms FROM lyrics WHERE key = ?1",
        [key],
        |r| {
            let lrc: Option<String> = r.get(0)?;
            let plain: Option<String> = r.get(1)?;
            let inst: i64 = r.get(2)?;
            let offset: i64 = r.get(3)?;
            Ok((lrc, plain, inst != 0, offset))
        },
    ).ok().filter(|(lrc, plain, inst, _)| {
        *inst || lrc.as_deref().is_some_and(|s| !s.trim().is_empty())
            || plain.as_deref().is_some_and(|s| !s.trim().is_empty())
    })
}

fn lyrics_store(
    db: &Db,
    key: &str,
    lrc: Option<&str>,
    plain: Option<&str>,
    instrumental: bool,
) {
    let _ = db.lock().unwrap().execute(
        "INSERT INTO lyrics (key, lrc, plain, instrumental, fetched_at, offset_ms)
         VALUES (?1, ?2, ?3, ?4, strftime('%s','now'), 0)
         ON CONFLICT(key) DO UPDATE SET
           lrc = excluded.lrc, plain = excluded.plain,
           instrumental = excluded.instrumental, fetched_at = excluded.fetched_at",
        rusqlite::params![key, lrc, plain, i64::from(instrumental)],
    );
}

fn lyrics_set_offset(db: &Db, key: &str, offset_ms: i64) {
    let offset_ms = offset_ms.clamp(-5000, 5000);
    let db = db.lock().unwrap();
    let n = db.execute(
        "UPDATE lyrics SET offset_ms = ?1 WHERE key = ?2",
        rusqlite::params![offset_ms, key],
    ).unwrap_or(0);
    if n == 0 {
        let _ = db.execute(
            "INSERT INTO lyrics (key, lrc, plain, instrumental, fetched_at, offset_ms)
             VALUES (?1, NULL, NULL, 0, strftime('%s','now'), ?2)
             ON CONFLICT(key) DO UPDATE SET offset_ms = excluded.offset_ms",
            rusqlite::params![key, offset_ms],
        );
    }
}

/// Best-effort lyrics prefetch for a finished download. Never fails the job:
/// a slow LRCLIB must not block the queue worker.
async fn prefetch_lyrics(
    db: &Db,
    artist: &str,
    title: &str,
    album: &str,
    duration: u32,
    keys: &[String],
) {
    for k in keys {
        if lyrics_cached(db, k).is_some() {
            continue;
        }
    }
    let keys: Vec<String> = keys
        .iter()
        .filter(|k| lyrics_cached(db, k).is_none())
        .cloned()
        .collect();
    if keys.is_empty() {
        return;
    }
    let fetched: Option<(Option<String>, Option<String>, bool)> =
        tokio::time::timeout(std::time::Duration::from_secs(15), songnest_core::lyrics::fetch_lyrics_raw(artist, title, album, duration))
            .await
            .ok()
            .and_then(|r| r.ok());
    let Some((lrc, plain, instrumental)) = fetched else {
        return;
    };
    for k in &keys {
        lyrics_store(db, k, lrc.as_deref(), plain.as_deref(), instrumental);
    }
}

/// GET /api/lyrics?key=<track id>&artist=&title=&album=&duration=<secs>[&dz=]
///
/// Cache first (offline): a stored row is returned without touching the
/// network. Otherwise LRCLIB is fetched via `songnest-core` and cached.
async fn api_lyrics(
    State(s): State<AppState>,
    Query(q): Query<HashMap<String, String>>,
) -> impl IntoResponse {
    let key = q.get("key").cloned().unwrap_or_default();
    let dz = q.get("dz").cloned().unwrap_or_default();
    let dz_key = if dz.is_empty() {
        None
    } else {
        Some(format!("dz-{dz}"))
    };
    // Cache first: exact key, then the dz twin ("db-7" <-> "dz-123").
    for cand in [key.clone(), dz_key.clone().unwrap_or_default()] {
        if cand.is_empty() {
            continue;
        }
        if let Some((lrc, plain, instrumental, offset)) = lyrics_cached(&s.db, &cand) {
            let synced = lrc
                .as_deref()
                .map(songnest_core::lyrics::parse_lrc)
                .filter(|v| !v.is_empty());
            if instrumental {
                return Json(serde_json::json!({
                    "instrumental": true, "synced": null, "plain": null,
                    "offset_ms": offset, "from_cache": true,
                }))
                .into_response();
            }
            return Json(serde_json::json!({
                "instrumental": false,
                "synced": synced.map(|v| v.iter().map(|l| serde_json::json!({"ms": l.ms, "text": l.text})).collect::<Vec<_>>()),
                "plain": plain, "offset_ms": offset, "from_cache": true,
            }))
            .into_response();
        }
    }
    if key.is_empty() {
        return StatusCode::BAD_REQUEST.into_response();
    }
    // Resolve metadata: explicit query wins; "db-<id>" rows can omit it.
    let mut artist = q.get("artist").cloned().unwrap_or_default();
    let mut title = q.get("title").cloned().unwrap_or_default();
    let mut album = q.get("album").cloned().unwrap_or_default();
    let mut duration: u32 = q.get("duration").and_then(|v| v.parse().ok()).unwrap_or(0);
    if (artist.is_empty() || title.is_empty()) && key.starts_with("db-") {
        if let Ok(n) = key[3..].parse::<i64>() {
            let row: Option<(String, String, String, i64)> = s.db.lock().unwrap()
                .query_row(
                    "SELECT title, artist, album, duration FROM tracks WHERE id = ?1",
                    [n],
                    |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)),
                ).ok();
            if let Some((t, a, al, d)) = row {
                if title.is_empty() { title = t; }
                if artist.is_empty() { artist = a; }
                if album.is_empty() { album = al; }
                if duration == 0 { duration = d.max(0) as u32; }
            }
        }
    }
    if artist.trim().is_empty() || title.trim().is_empty() || duration == 0 {
        return StatusCode::BAD_REQUEST.into_response();
    }
    let fetched = songnest_core::lyrics::fetch_lyrics_raw(&artist, &title, &album, duration).await;
    // Distinct failures, distinct statuses: a genuine miss is 404, but an
    // LRCLIB outage/rate-limit is 502 — and a bare 404 with no JSON body
    // means this backend predates the route entirely (stale sidecar).
    let (lrc, plain, instrumental) = match fetched {
        Ok(v) => v,
        Err(songnest_core::lyrics::LyricsError::NotFound) => {
            return (
                StatusCode::NOT_FOUND,
                Json(serde_json::json!({"error": "lyrics_not_found"})),
            )
                .into_response();
        }
        Err(songnest_core::lyrics::LyricsError::Unavailable) => {
            return (
                StatusCode::BAD_GATEWAY,
                Json(serde_json::json!({"error": "lyrics_unavailable"})),
            )
                .into_response();
        }
    };
    lyrics_store(&s.db, &key, lrc.as_deref(), plain.as_deref(), instrumental);
    if let Some(dk) = dz_key.filter(|d| d != &key) {
        if lyrics_cached(&s.db, &dk).is_none() {
            lyrics_store(&s.db, &dk, lrc.as_deref(), plain.as_deref(), instrumental);
        }
    }
    let offset: i64 = lyrics_cached(&s.db, &key).map(|r| r.3).unwrap_or(0);
    if instrumental {
        return Json(serde_json::json!({
            "instrumental": true, "synced": null, "plain": null,
            "offset_ms": offset, "from_cache": false,
        }))
        .into_response();
    }
    let synced = lrc
        .as_deref()
        .map(songnest_core::lyrics::parse_lrc)
        .filter(|v| !v.is_empty());
    Json(serde_json::json!({
        "instrumental": false,
        "synced": synced.map(|v| v.iter().map(|l| serde_json::json!({"ms": l.ms, "text": l.text})).collect::<Vec<_>>()),
        "plain": plain, "offset_ms": offset, "from_cache": false,
    }))
    .into_response()
}

/// POST /api/lyrics/offset {"key": "db-7", "offset_ms": 200}
async fn api_lyrics_offset(
    State(s): State<AppState>,
    Json(body): Json<serde_json::Value>,
) -> impl IntoResponse {
    let key = body.get("key").and_then(|v| v.as_str()).unwrap_or_default();
    let Some(off) = body.get("offset_ms").and_then(|v| v.as_i64()) else {
        return StatusCode::BAD_REQUEST.into_response();
    };
    if key.is_empty() {
        return StatusCode::BAD_REQUEST.into_response();
    }
    lyrics_set_offset(&s.db, key, off);
    let offset = lyrics_cached(&s.db, key).map(|r| r.3).unwrap_or(off.clamp(-5000, 5000));
    Json(serde_json::json!({"key": key, "offset_ms": offset})).into_response()
}

/// Bump when the search queries or scorer change: cached rows stamped with
/// an older algo are ignored and re-searched once, so a wrong match made by
/// a previous version can never stick around. Applies to both backends
/// (desktop yt-dlp and on-device SongnestPy share this cache).
///
/// v2: version fidelity (remix/live/… must match) + featured-artist credit
/// + full-title query for qualified tracks.
///
/// v3: Android searches the same 10 candidates per query as desktop.
///
/// v4: Deezer's separate title_version field participates in matching.
///
/// v5: every candidate is inspected (not just each query's top hit) and
/// undemanded re-recording tags (live/acoustic/karaoke/…) are vetoed.
const MATCH_ALGO: i64 = 6;

/// Cached Deezer->YouTube match. `fresh=true` skips the cache, and rows
/// stamped by an older algo are treated as a miss (re-searched below).
fn get_match(db: &Db, deezer_id: u64) -> Option<(String, i32)> {
    db.lock()
        .unwrap()
        .query_row(
            "SELECT video_id, score FROM yt_match WHERE deezer_id = ?1 AND algo >= ?2",
            rusqlite::params![deezer_id as i64, MATCH_ALGO],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )
        .ok()
}

fn put_match(db: &Db, deezer_id: u64, video_id: &str, score: i32) {
    let _ = db.lock().unwrap().execute(
        "INSERT INTO yt_match (deezer_id, video_id, score, matched_at, algo)
         VALUES (?1, ?2, ?3, strftime('%s','now'), ?4)
         ON CONFLICT(deezer_id) DO UPDATE SET
           video_id = excluded.video_id, score = excluded.score,
           matched_at = excluded.matched_at, algo = excluded.algo",
        rusqlite::params![deezer_id as i64, video_id, score, MATCH_ALGO],
    );
}

/// Best acceptable candidate from one query's results: the highest-scoring
/// entry that is both confident and not a [`variant_suspect`] re-recording.
///
/// Critically, the *vetoed* entries never occupy the "best" slot. Tracking
/// the raw score maximum instead let a vetoed top hit — a lyric video, a
/// live cut — shadow a perfectly good lower-scoring studio upload, so the
/// caller saw a top entry that failed the veto and returned a false 404
/// even though the same result list contained the right recording.
fn best_acceptable(mut entries: Vec<YtEntry>, t: &DzTrack) -> Option<(YtEntry, i32)> {
    entries.sort_by_key(|e| -score(e, t));
    entries.into_iter().find_map(|e| {
        let sc = score(&e, t);
        (is_confident(&e, t, sc) && !variant_suspect(&e.title, t)).then_some((e, sc))
    })
}

/// The upload we actually want: the studio audio on the artist's own
/// channel — the bare-titled master, or an explicit "Official Audio".
///
/// Used to decide whether to stop searching. A music video or a
/// third-party re-upload scoring confidently is *not* a reason to stop:
/// those frequently outrank the real master on title text alone, while the
/// master only turns up under a later query ("STAY" surfaced solely for
/// "The Kid LAROI STAY", not for the collab query that returns the video).
fn is_canonical_audio(e: &YtEntry, t: &DzTrack) -> bool {
    let artist = t.artist.name.trim().to_lowercase();
    let on_artist = !artist.is_empty()
        && e.channel
            .as_deref()
            .map(|c| c.to_lowercase().starts_with(&artist))
            .unwrap_or(false);
    on_artist
        && (is_bare_title_upload(&e.title, t)
            || e.title.to_lowercase().contains("official audio"))
}

/// Match a Deezer track to a YouTube video id (cached). yt-dlp runs
/// `ytsearch10` over artist-aware queries — all credited artists plus the
/// song title — trying each query until one scores a confident match;
/// low-confidence bests are rejected (404) instead of playing a wrong song.
/// SongnestPy searches via on-device yt-dlp and reuses the same scorer.
async fn youtube_match(
    dl: &DownloaderState,
    #[cfg_attr(not(feature = "songnestpy"), allow(unused_variables))] backend: &Backend,
    db: &Db,
    t: &DzTrack,
    fresh: bool,
) -> Option<(String, i32)> {
    if !fresh {
        if let Some(hit) = get_match(db, t.id) {
            trace("match", format!("dz={} cache hit -> {}", t.id, hit.0));
            return Some(hit);
        }
    }
    trace("match", format!("dz={} miss, searching", t.id));
    #[cfg(feature = "songnestpy")]
    if let Backend::SongnestPy(ex) = backend {
        // on-device search fans out over the same queries as desktop
        let mut best: Option<(String, i32)> = None;
        for q in search_queries(t) {
            // A failed/timed-out query is not fatal: try the next one.
            // The embedded interpreter has no outer timeout of its own, so a
            // stuck yt-dlp search must not hold the whole job hostage.
            let Ok(Ok(hits)) =
                tokio::time::timeout(Duration::from_secs(30), ex.search_music(&q)).await
            else {
                continue;
            };
            let entries: Vec<YtEntry> = hits
                .iter()
                .map(|c| YtEntry {
                    id: c.id.clone(),
                    title: c.title.clone(),
                    duration: c.duration_secs.map(|d| d as f64),
                    channel: c.channel.clone(),
                })
                .collect();
            if let Some((e, sc)) = best_acceptable(entries, t) {
                let canonical = is_canonical_audio(&e, t);
                if best.as_ref().map_or(true, |(_, b)| sc > *b) {
                    best = Some((e.id, sc));
                }
                // Only the artist's own audio ends the search; a video or
                // third-party hit leaves room for a better later query.
                if canonical {
                    break;
                }
            }
        }
        let (id, sc) = best?;
        put_match(db, t.id, &id, sc);
        return Some((id, sc));
    }
    // desktop: up to 3 queries, 10 candidates each, 25s per search
    let mut best: Option<(String, i32)> = None;
    for q in search_queries(t) {
        trace("match", format!("dz={} ytsearch start", t.id));
        let YtDlpCall { mut cmd, _guard } = ytdlp_command(dl).ok()?;
        // A search that times out, fails to spawn, or returns non-JSON is a
        // transient YouTube hiccup — move on to the next query rather than
        // aborting the whole match (which would surface as a false 404).
        let Ok(Ok(out)) = tokio::time::timeout(
            Duration::from_secs(25),
            cmd.args(cookie_args())
                .args([
                    "-J",
                    "--flat-playlist",
                    "--no-playlist",
                    &format!("ytsearch10:{q}"),
                ])
                .output(),
        )
        .await
        else {
            continue;
        };
        if !out.status.success() {
            continue;
        }
        let Ok(list): Result<YtList, _> = serde_json::from_slice(&out.stdout) else {
            continue;
        };
        if let Some((e, sc)) = best_acceptable(list.entries, t) {
            let canonical = is_canonical_audio(&e, t);
            if best.as_ref().map_or(true, |(_, b)| sc > *b) {
                best = Some((e.id, sc));
            }
            if canonical {
                break;
            }
        }
    }
    let Some((id, sc)) = best else {
        trace("match", format!("dz={} no confident match", t.id));
        return None;
    };
    trace("match", format!("dz={} matched {id} (score {sc})", t.id));
    put_match(db, t.id, &id, sc);
    Some((id, sc))
}

async fn track(
    State(s): State<AppState>,
    Path(id): Path<i64>,
    req: Request<Body>,
) -> impl IntoResponse {
    let path: String =
        s.db.lock()
            .unwrap()
            .query_row("SELECT path FROM tracks WHERE id = ?1", [id], |r| r.get(0))
            .unwrap_or_default();
    ServeFile::new(path).oneshot(req).await.unwrap()
}

fn set_job(db: &Db, id: i64, status: &str, progress: i64, error: Option<&str>) {
    let _ = db.lock().unwrap().execute(
        "UPDATE downloads SET status=?1, progress=?2, error=?3, updated_at=strftime('%s','now') WHERE id=?4",
        rusqlite::params![status, progress, error, id],
    );
}

/// Unique scratch dir for one download job: two jobs for the same video
/// (different songs can match one video) must never share yt-dlp's `.part`
/// file, and `/stream` must never see a half-written `<base>/<id>.m4a`.
/// The finished file is atomically promoted into `base` afterwards.
fn job_tmp_dir(base: &str, job_id: i64) -> String {
    format!("{base}/.tmp-{job_id}")
}

/// Promote a finished download out of its scratch dir into `base`
/// (same-filesystem rename: atomic) and remove the scratch dir.
/// Returns the final path, or the tmp path when promotion fails so the
/// caller still tags/inserts something usable.
fn promote_download(base: &str, job_id: i64, tmp_path: &str) -> String {
    let tmp_dir = job_tmp_dir(base, job_id);
    let file_name = std::path::Path::new(tmp_path)
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_else(|| tmp_path.to_string());
    let dest = format!("{base}/{file_name}");
    if std::fs::rename(tmp_path, &dest).is_ok() {
        trace("dl", format!("job {job_id} promoted -> {dest}"));
    } else {
        return tmp_path.to_string();
    }
    let _ = std::fs::remove_dir_all(&tmp_dir);
    dest
}

/// Drop scratch dirs left behind by killed jobs/older versions.
fn clean_stale_tmp_dirs() {
    clean_stale_tmp_dirs_in("music");
}

fn clean_stale_tmp_dirs_in(base: &str) {
    if let Ok(rd) = std::fs::read_dir(base) {
        for e in rd.flatten() {
            let p = e.path();
            if p.is_dir() && e.file_name().to_string_lossy().starts_with(".tmp-") {
                let _ = std::fs::remove_dir_all(&p);
            }
        }
    }
}

/// Parse `[download]  34.5% of ...` progress lines.
fn parse_progress(line: &str) -> Option<u8> {
    let after = line.split("[download]").nth(1)?;
    let pct = after.split_whitespace().next()?;
    pct.strip_suffix('%')?
        .parse::<f64>()
        .ok()
        .map(|p| p.clamp(0.0, 100.0) as u8)
}

/// Blocking yt-dlp download with human-like pauses and progress.
/// Err carries stderr tail for throttle detection.
///
/// Stream wiring that matters: yt-dlp prints `[download] NN%` progress to
/// STDOUT (drained) and errors to STDERR (kept as a bounded tail). Parsing
/// progress from stderr yields nothing, ever; reading stderr to EOF and
/// *then* calling `wait_with_output` always yields an empty error.
fn download_job(
    dl: &DownloaderState,
    video_id: &str,
    out_dir: &str,
    on_progress: &(dyn Fn(u8) + Send + Sync),
) -> Result<String, String> {
    use std::collections::VecDeque;
    use std::io::BufRead;
    let template = format!("{out_dir}/%(id)s.%(ext)s");
    let _guard = dl.hold();
    let (bin, js_args) = dl.argv().map_err(|e| e.to_string())?;
    let mut args = cookie_args();
    args.extend(js_args);
    args.extend(
        [
            "--sleep-requests",
            "2",
            "--sleep-interval",
            "3",
            "--max-sleep-interval",
            "10",
            "--newline",
            "--progress",
            "-f",
            "ba[ext=m4a]/ba",
            "-x",
            "--audio-format",
            "m4a",
            "-o",
            &template,
            &format!("https://youtube.com/watch?v={video_id}"),
        ]
        .into_iter()
        .map(|s| s.to_string()),
    );
    let mut child = Command::new(&bin)
        .args(&args)
        .stdout(std::process::Stdio::piped())
        .stderr(std::process::Stdio::piped())
        .spawn()
        .map_err(|e| e.to_string())?;
    trace(
        "dl",
        format!("yt-dlp spawned pid={} id={video_id}", child.id()),
    );
    // Progress flows on stdout: parse it on the drain thread and ship
    // percentages back, so the child never blocks on a full pipe.
    let (ptx, prx) = std::sync::mpsc::channel::<u8>();
    let sout = child.stdout.take().unwrap();
    let drain = std::thread::spawn(move || {
        for line in std::io::BufReader::new(sout).lines().map_while(Result::ok) {
            if let Some(p) = parse_progress(&line) {
                if ptx.send(p).is_err() {
                    break;
                }
            }
        }
    });
    // Errors flow on stderr: keep a bounded tail for the failure message.
    let serr = child.stderr.take().unwrap();
    let mut tail: VecDeque<String> = VecDeque::with_capacity(5);
    let mut saw_first_progress = false;
    let mut pump_progress = |saw_first: &mut bool| {
        for p in prx.try_iter() {
            if !*saw_first {
                trace("dl", format!("id={video_id} first progress {p}%"));
                *saw_first = true;
            }
            on_progress(p);
        }
    };
    for line in std::io::BufReader::new(serr).lines().map_while(Result::ok) {
        pump_progress(&mut saw_first_progress);
        if tail.len() == 5 {
            tail.pop_front();
        }
        tail.push_back(line);
    }
    // stderr hit EOF (child done): reap the status, then collect stragglers.
    let status = child.wait().map_err(|e| e.to_string())?;
    drain.join().ok();
    pump_progress(&mut saw_first_progress);
    trace(
        "dl",
        format!("id={video_id} yt-dlp exited success={}", status.success()),
    );
    if !status.success() {
        return Err(tail.make_contiguous().join("\n"));
    }
    on_progress(100);
    Ok(format!("{out_dir}/{video_id}.m4a"))
}

/// Fetch audio bytes directly (no yt-dlp/ffmpeg): resolve via the shared
/// URL cache, then stream bounded 1MB range chunks to `<out_dir>/<id>.<ext>`
/// with progress (out_dir is the job's scratch dir; the caller promotes the
/// finished file into `music/`). No transcoding — the resolved stream is
/// already m4a.
/// Err carries a short message, checked for throttle signals by the caller.
/// Browser-grade headers for googlevideo media requests, copied from a
/// working player session: bare-bones clients get flagged faster.
const MEDIA_UA: &str = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/150.0.0.0 Safari/537.36";

fn media_request(
    http: &reqwest::Client,
    url: &str,
    range: Option<String>,
) -> reqwest::RequestBuilder {
    let mut rb = http
        .get(url)
        .header(reqwest::header::USER_AGENT, MEDIA_UA)
        .header(
            reqwest::header::ACCEPT,
            "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
        )
        .header(reqwest::header::ACCEPT_LANGUAGE, "en-us,en;q=0.5")
        .header("Sec-Fetch-Mode", "navigate")
        .header(reqwest::header::ACCEPT_ENCODING, "identity");
    if let Some(r) = range {
        rb = rb.header(reqwest::header::RANGE, r);
    }
    rb
}

/// Sleep until a player-like gap passed since the last media request,
/// then record this one. Serializes googlevideo traffic (1.5s + up to
/// 1.5s jitter) instead of machine-gunning it.
async fn pace_media(s: &AppState) {
    const BASE_MS: u64 = 1500;
    let jitter = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| (d.subsec_nanos() as u64) % 1500)
        .unwrap_or(500);
    let gap = BASE_MS + jitter;
    let mut last = s.last_media.lock().await;
    if let Some(t) = *last {
        let elapsed = t.elapsed().as_millis() as u64;
        if elapsed < gap {
            trace("pace", format!("sleeping {}ms (media gate)", gap - elapsed));
            tokio::time::sleep(Duration::from_millis(gap - elapsed)).await;
        }
    }
    *last = Some(Instant::now());
}

async fn paced_media_get(
    s: &AppState,
    url: &str,
    range: Option<String>,
) -> Result<reqwest::Response, reqwest::Error> {
    pace_media(s).await;
    media_request(&s.http, url, range).send().await
}

/// Backend-agnostic direct fetch: the URL comes from whichever extractor
/// resolved it (yt-dlp `-g` on desktop, SongnestPy resolve on phone).
/// Only the on-device backend downloads this way today, hence the gate.
#[cfg(feature = "songnestpy")]
async fn download_direct(
    s: &AppState,
    video_id: &str,
    out_dir: &str,
    on_progress: &(dyn Fn(u8) + Send + Sync),
) -> Result<String, String> {
    use tokio::io::AsyncWriteExt;
    trace("dl", format!("direct download start {video_id} (resolve)"));
    let mut url = resolve_url(s, video_id, false)
        .await
        .map_err(|e| e.to_string())?;
    trace(
        "dl",
        format!("direct download {video_id} resolved, fetching chunks"),
    );
    let ext = audio_ext(&cached_mime(s, video_id).unwrap_or_else(|| "audio/mp4".to_string()));
    const CHUNK: u64 = 1024 * 1024;
    std::fs::create_dir_all(out_dir).map_err(|e| e.to_string())?;
    let tmp = format!("{out_dir}/{video_id}.{ext}.part");
    let final_path = format!("{out_dir}/{video_id}.{ext}");
    let mut file = tokio::fs::File::create(&tmp)
        .await
        .map_err(|e| e.to_string())?;
    let mut start: u64 = 0;
    let mut total: u64 = 0;
    let mut logged_decile: u64 = 0;
    // One paced retry max: a second 403 means throttling, not a stale URL.
    // Hammering hot retries is what gets IPs flagged — fail fast into the
    // shared cooldown instead.
    let mut retried = false;
    loop {
        let resp = paced_media_get(
            s,
            &url,
            Some(format!("bytes={start}-{}", start + CHUNK - 1)),
        )
        .await
        .map_err(|e| e.to_string())?;
        let status = resp.status();
        if status == reqwest::StatusCode::FORBIDDEN && !retried {
            retried = true;
            tokio::time::sleep(std::time::Duration::from_secs(3)).await;
            url = resolve_url(s, video_id, true)
                .await
                .map_err(|e| e.to_string())?;
            continue;
        }
        if status == reqwest::StatusCode::RANGE_NOT_SATISFIABLE {
            break; // past EOF
        }
        if !(status.is_success() || status.as_u16() == 206) {
            let _ = tokio::fs::remove_file(&tmp).await;
            let host = url.split('/').nth(2).unwrap_or("?");
            eprintln!("direct download: {status} host={host} start={start}");
            return Err(format!("audio fetch HTTP {status}"));
        }
        if total == 0 {
            // `bytes 0-1048575/4025466` -> total; missing -> unknown (0)
            total = resp
                .headers()
                .get(reqwest::header::CONTENT_RANGE)
                .and_then(|v| v.to_str().ok())
                .and_then(|v| v.rsplit('/').next())
                .and_then(|v| v.parse().ok())
                .unwrap_or(0);
        }
        let bytes = resp
            .bytes()
            .await
            .map_err(|e| format!("audio fetch failed: {e}"))?;
        if bytes.is_empty() {
            break;
        }
        {
            file.write_all(&bytes).await.map_err(|e| e.to_string())?;
        }
        start += bytes.len() as u64;
        if total > 0 {
            let pct = start
                .saturating_mul(100)
                .checked_div(total)
                .unwrap_or(0)
                .min(100) as u8;
            if pct as u64 >= logged_decile + 10 || pct == 100 {
                logged_decile = pct as u64 / 10 * 10;
                trace("dl", format!("direct download {video_id} {pct}%"));
            }
            on_progress(pct);
        }
        if total > 0 && start >= total {
            break;
        }
        if status.as_u16() == 200 {
            break; // server ignored the range: full body in one shot
        }
        // pacing is enforced by the shared media gate (paced_media_get)
    }
    file.flush().await.map_err(|e| e.to_string())?;
    drop(file);
    std::fs::rename(&tmp, &final_path).map_err(|e| e.to_string())?;
    // empty file = failed fetch wearing a 200
    if std::fs::metadata(&final_path).map(|m| m.len()).unwrap_or(0) == 0 {
        let _ = std::fs::remove_file(&final_path);
        return Err("audio fetch returned empty file".to_string());
    }
    on_progress(100);
    Ok(final_path)
}

async fn run_job(s: &AppState, job_id: i64, dzid: u64) {
    // 1. Deezer metadata (exact song, exact cover)
    let t: DzTrack = match s
        .http
        .get(format!("https://api.deezer.com/track/{dzid}"))
        .send()
        .await
    {
        Ok(r) => match r.json().await {
            Ok(t) => t,
            Err(_) => {
                set_job(&s.db, job_id, "error", 0, Some("deezer track fetch failed"));
                return;
            }
        },
        Err(_) => {
            set_job(&s.db, job_id, "error", 0, Some("deezer track fetch failed"));
            return;
        }
    };
    // 2. cached match: each song is searched once, even across queue jobs
    trace("dl", format!("job {job_id} matching dz={dzid}"));
    let Some((video_id, _)) = youtube_match(&s.downloader, &s.backend, &s.db, &t, false).await
    else {
        set_job(
            &s.db,
            job_id,
            "error",
            0,
            Some("no YouTube match (throttled?)"),
        );
        trace("dl", format!("job {job_id} match failed"));
        return;
    };
    s.db.lock()
        .unwrap()
        .execute(
            "UPDATE downloads SET video_id=?1, updated_at=strftime('%s','now') WHERE id=?2",
            rusqlite::params![video_id, job_id],
        )
        .ok();
    // 3. download with progress (yt-dlp subprocess, or direct fetch on songnestpy)
    // into a per-job scratch dir (see job_tmp_dir): concurrent jobs for
    // the same video must not share partial files.
    let tmp_dir = job_tmp_dir("music", job_id);
    std::fs::create_dir_all(&tmp_dir).ok();
    trace("dl", format!("job {job_id} download start {video_id}"));
    let tmp_dir_ref = &tmp_dir;
    let dl_result: Result<String, String> = match &s.backend {
        Backend::YtDlp => {
            let db2 = s.db.clone();
            let vid2 = video_id.clone();
            let dl_state = s.downloader.clone();
            let out2 = tmp_dir.clone();
            tokio::task::spawn_blocking(move || {
                download_job(&dl_state, &vid2, &out2, &|p| {
                    let _ = db2.lock().unwrap().execute(
                        "UPDATE downloads SET progress=?1, updated_at=strftime('%s','now') WHERE id=?2",
                        rusqlite::params![p as i64, job_id],
                    );
                })
            })
            .await
            .unwrap_or(Err("download task failed".to_string()))
        }
        #[cfg(feature = "songnestpy")]
        Backend::SongnestPy(_) => {
            let db2 = s.db.clone();
            download_direct(s, &video_id, tmp_dir_ref, &|p| {
                let _ = db2.lock().unwrap().execute(
                    "UPDATE downloads SET progress=?1, updated_at=strftime('%s','now') WHERE id=?2",
                    rusqlite::params![p as i64, job_id],
                );
            })
            .await
        }
    };
    let path = match dl_result {
        Ok(p) => {
            trace("dl", format!("job {job_id} download finished -> {p}"));
            promote_download("music", job_id, &p)
        }
        Err(msg) => {
            trace(
                "dl",
                format!(
                    "job {job_id} download failed: {}",
                    msg.chars().take(120).collect::<String>()
                ),
            );
            let _ = std::fs::remove_dir_all(&tmp_dir);
            if youtube_blocked(&msg) {
                *s.yt_cooldown_until.lock().unwrap() =
                    Some(Instant::now() + Duration::from_secs(5 * 60));
            }
            let msg: String = msg.chars().take(300).collect();
            set_job(&s.db, job_id, "error", 0, Some(&msg));
            return;
        }
    };
    // 4. cover + tag + library insert (same pipeline as the CLI)
    let cover = match s.http.get(&t.album.cover_big).send().await {
        Ok(r) => match r.bytes().await {
            Ok(b) => b,
            Err(_) => {
                set_job(&s.db, job_id, "error", 100, Some("cover fetch failed"));
                return;
            }
        },
        Err(_) => {
            set_job(&s.db, job_id, "error", 100, Some("cover fetch failed"));
            return;
        }
    };
    let title = t.title.clone();
    let artist = display_artists(&t);
    let album = t.album.title.clone();
    let duration = t.duration;
    let cover_url = t.album.cover_big.clone();
    let dz = t.id as i64;
    let album_id = t.album.id as i64;
    // Reuse a count already learned for this album so an album download
    // doesn't re-query Deezer once per track.
    let album_tracks: i64 = {
        let cached = s
            .db
            .lock()
            .unwrap()
            .query_row(
                "SELECT album_tracks FROM tracks WHERE album_id = ?1 AND album_tracks > 0 LIMIT 1",
                [album_id],
                |r| r.get::<_, i64>(0),
            )
            .ok();
        match cached {
            Some(n) => n,
            None => album_track_count(&s.http, t.album.id).await,
        }
    };
    // keep the downloaded path (extension depends on backend mime) for the row below
    let lib_path = path.clone();
    let tag_ok = tokio::task::spawn_blocking(move || tag_file(&path, &t, &cover))
        .await
        .map(|r| r.is_ok())
        .unwrap_or(false);
    if !tag_ok {
        set_job(&s.db, job_id, "error", 100, Some("tagging failed"));
        return;
    }
    s.db
        .lock()
        .unwrap()
        .execute(
            "INSERT INTO tracks (title, artist, album, duration, video_id, path, cover_url, deezer_id, album_id, album_tracks)
             VALUES (?1,?2,?3,?4,?5,?6,?7,?8,?9,?10)
             ON CONFLICT(video_id) DO UPDATE SET
               title=excluded.title, artist=excluded.artist, album=excluded.album,
               duration=excluded.duration, path=excluded.path,
               cover_url=excluded.cover_url, deezer_id=excluded.deezer_id,
               album_id=excluded.album_id, album_tracks=excluded.album_tracks",
            rusqlite::params![
                title, artist, album, duration as i64, video_id, lib_path, cover_url, dz, album_id, album_tracks
            ],
        )
        .ok();
    // 5. lyrics at download time (best-effort): the row is cached under both
    // the dz key and the new db id so playback works offline later.
    {
        let db_id: Option<i64> = s.db.lock().unwrap().query_row(
            "SELECT id FROM tracks WHERE video_id = ?1",
            [&video_id],
            |r| r.get(0),
        ).ok();
        let mut keys = vec![format!("dz-{}", dz)];
        if let Some(id) = db_id {
            keys.push(format!("db-{id}"));
        }
        prefetch_lyrics(&s.db, &artist, &title, &album, duration, &keys).await;
    }
    set_job(&s.db, job_id, "done", 100, None);
}

async fn download_worker(s: AppState) {
    loop {
        // atomic claim under one lock: oldest queued job becomes active
        let job: Option<(i64, u64)> = {
            let db = s.db.lock().unwrap();
            let next: Option<(i64, i64)> = db
                .query_row(
                    "SELECT id, deezer_id FROM downloads WHERE status='queued' ORDER BY queued_at LIMIT 1",
                    [],
                    |r| Ok((r.get(0)?, r.get(1)?)),
                )
                .ok();
            match next {
                Some((id, dz)) => {
                    db.execute(
                        "UPDATE downloads SET status='active', updated_at=strftime('%s','now') WHERE id=?1",
                        [id],
                    )
                    .ok();
                    Some((id, dz as u64))
                }
                None => None,
            }
        };
        let Some((job_id, dzid)) = job else {
            tokio::time::sleep(Duration::from_secs(2)).await;
            continue;
        };
        trace("dl", format!("job {job_id} claimed (dz={dzid})"));
        // cooling down: put it back, wait it out, don't burn calls
        if let Some(secs) = cooled_down(&s) {
            trace("dl", format!("job {job_id} parked: cooling down {secs}s"));
            set_job(&s.db, job_id, "queued", 0, None);
            tokio::time::sleep(Duration::from_secs(secs.min(60).max(5))).await;
            continue;
        }
        let _permit = s.dl_sem.acquire().await.unwrap();
        trace("dl", format!("job {job_id} semaphore acquired"));
        run_job(&s, job_id, dzid).await;
        // pause between downloads: never machine-gun YouTube
        tokio::time::sleep(Duration::from_secs(3)).await;
    }
}

/// Enqueue a Deezer track for download. Fast: matching happens in the worker.
async fn enqueue(
    State(s): State<AppState>,
    Query(q): Query<HashMap<String, String>>,
) -> impl IntoResponse {
    let dzid: u64 = match q.get("dz").and_then(|v| v.parse().ok()) {
        Some(id) => id,
        None => return StatusCode::BAD_REQUEST.into_response(),
    };
    let db = s.db.lock().unwrap();
    // already in library?
    let in_lib: bool = db
        .query_row(
            "SELECT 1 FROM tracks WHERE deezer_id = ?1 LIMIT 1",
            [dzid as i64],
            |_| Ok(()),
        )
        .is_ok();
    if in_lib {
        return (StatusCode::CONFLICT, "already in library").into_response();
    }
    // already queued/active?
    let pending: bool = db
        .query_row(
            "SELECT 1 FROM downloads WHERE deezer_id = ?1 AND status IN ('queued','active') LIMIT 1",
            [dzid as i64],
            |_| Ok(()),
        )
        .is_ok();
    if pending {
        return (StatusCode::CONFLICT, "already queued").into_response();
    }
    db.execute(
        "INSERT INTO downloads (deezer_id, queued_at, updated_at)
         VALUES (?1, strftime('%s','now'), strftime('%s','now'))",
        [dzid as i64],
    )
    .ok();
    let id = db.last_insert_rowid();
    drop(db);
    trace("dl", format!("enqueue requested dz={dzid} -> job {id}"));
    Json(serde_json::json!({"job": id})).into_response()
}

async fn downloads_list(State(s): State<AppState>) -> impl IntoResponse {
    let rows: Vec<serde_json::Value> = s
        .db
        .lock()
        .unwrap()
        .prepare("SELECT id, deezer_id, video_id, status, progress, COALESCE(error,'') FROM downloads ORDER BY queued_at DESC LIMIT 50")
        .map(|mut st| {
            st.query_map([], |r| {
                Ok(serde_json::json!({
                    "id": r.get::<_, i64>(0)?,
                    "deezer_id": r.get::<_, i64>(1)?,
                    "video_id": r.get::<_, String>(2)?,
                    "status": r.get::<_, String>(3)?,
                    "progress": r.get::<_, i64>(4)?,
                    "error": r.get::<_, String>(5)?,
                }))
            })
            .unwrap()
            .filter_map(|r| r.ok())
            .collect()
        })
        .unwrap_or_default();
    Json(rows)
}

async fn queue_page(State(s): State<AppState>) -> impl IntoResponse {
    let rows: Vec<(i64, i64, String, String, i64, String)> = s
        .db
        .lock()
        .unwrap()
        .prepare("SELECT id, deezer_id, video_id, status, progress, COALESCE(error,'') FROM downloads ORDER BY queued_at DESC LIMIT 50")
        .map(|mut st| {
            st.query_map([], |r| {
                Ok((
                    r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?, r.get(5)?,
                ))
            })
            .unwrap()
            .filter_map(|r| r.ok())
            .collect()
        })
        .unwrap_or_default();
    let mut items = String::new();
    for (id, dz, vid, status, prog, err) in &rows {
        items.push_str(&format!(
            "<li>#{id} dz={dz} yt={vid} [{status}] {prog}% {err}</li>",
            id = id,
            dz = dz,
            vid = esc(vid),
            status = esc(status),
            prog = prog,
            err = esc(err),
        ));
    }
    if items.is_empty() {
        items = "<li>(queue empty)</li>".to_string();
    }
    axum::response::Html(format!(
        "<h1>download queue</h1><ul>{items}</ul><p><a href=\"/\">back</a></p>"
    ))
}

/// A playlist from Deezer's chart payload. Only the fields the home page
/// cards need are decoded; everything else is ignored.
#[derive(Deserialize)]
struct DzPlaylist {
    id: u64,
    title: String,
    #[serde(default)]
    nb_tracks: u32,
    #[serde(default)]
    picture_big: String,
    #[serde(default)]
    picture_medium: String,
    #[serde(default)]
    picture: String,
    #[serde(default)]
    link: String,
    #[serde(default)]
    user: Option<DzPlaylistUser>,
}

#[derive(Deserialize)]
struct DzPlaylistUser {
    #[serde(default)]
    name: String,
}

#[derive(Deserialize)]
struct DzPlaylistList {
    data: Vec<DzPlaylist>,
}

/// Full playlist payload: Deezer nests the tracks under `tracks.data`.
#[derive(Deserialize)]
struct DzPlaylistFull {
    tracks: Option<DzSearch>,
}

impl DzPlaylist {
    fn cover(&self) -> &str {
        for candidate in [&self.picture_big, &self.picture_medium, &self.picture] {
            if !candidate.is_empty() {
                return candidate;
            }
        }
        ""
    }
}

/// Trending playlists: Deezer global chart playlists, top 10.
async fn api_trending_playlists(State(s): State<AppState>) -> impl IntoResponse {
    #[derive(Deserialize)]
    struct Chart {
        playlists: DzPlaylistList,
    }
    // Chart hiccups are not an error for the home page: an empty list just
    // hides the section until the next load.
    let Ok(resp) = s.http.get("https://api.deezer.com/chart").send().await else {
        return Json(Vec::<serde_json::Value>::new()).into_response();
    };
    let Ok(chart): Result<Chart, _> = resp.json().await else {
        return Json(Vec::<serde_json::Value>::new()).into_response();
    };
    Json(
        chart
            .playlists
            .data
            .into_iter()
            .take(10)
            .map(|p| {
                let cover = p.cover().to_string();
                let creator = p.user.map(|u| u.name).unwrap_or_default();
                serde_json::json!({
                    "id": p.id,
                    "title": p.title,
                    "creator": creator,
                    "cover": cover,
                    "track_count": p.nb_tracks,
                    "link": p.link,
                })
            })
            .collect::<Vec<_>>(),
    )
    .into_response()
}

/// Tracks of one Deezer playlist, shaped like `/api/suggest` hits so the
/// player can queue them directly.
async fn api_deezer_playlist(
    Path(id): Path<u64>,
    State(s): State<AppState>,
) -> impl IntoResponse {
    let Ok(resp) = s
        .http
        .get(format!("https://api.deezer.com/playlist/{id}"))
        .send()
        .await
    else {
        return StatusCode::BAD_GATEWAY.into_response();
    };
    let Ok(full): Result<DzPlaylistFull, _> = resp.json().await else {
        return StatusCode::BAD_GATEWAY.into_response();
    };
    // Playlist tracks carry only the main artist; skip the per-track
    // contributor lookups here (30 extra Deezer calls per playlist) and
    // let the song card show the primary artist.
    let tracks = full
        .tracks
        .map(|t| t.data)
        .unwrap_or_default()
        .into_iter()
        .take(30)
        .collect::<Vec<_>>();
    Json(
        tracks
            .iter()
            .map(|t| {
                serde_json::json!({
                    "dz": t.id,
                    "title": t.title,
                    "artist": display_artists(t),
                    "album": t.album.title,
                    "duration": t.duration,
                    "cover": t.album.cover_big,
                })
            })
            .collect::<Vec<_>>(),
    )
    .into_response()
}

/// An album from Deezer's chart payload.
#[derive(Deserialize)]
struct DzChartAlbum {
    id: u64,
    title: String,
    #[serde(default)]
    cover_big: String,
    #[serde(default)]
    cover_medium: String,
    #[serde(default)]
    cover: String,
    #[serde(default)]
    artist: Option<DzArtist>,
}

#[derive(Deserialize)]
struct DzAlbumList {
    data: Vec<DzChartAlbum>,
}

impl DzChartAlbum {
    fn cover(&self) -> &str {
        for candidate in [&self.cover_big, &self.cover_medium, &self.cover] {
            if !candidate.is_empty() {
                return candidate;
            }
        }
        ""
    }
}

/// Trending albums: Deezer global chart albums, top 10.
async fn api_trending_albums(State(s): State<AppState>) -> impl IntoResponse {
    #[derive(Deserialize)]
    struct Chart {
        albums: DzAlbumList,
    }
    // Chart hiccups are not an error for the home page: an empty list just
    // hides the section until the next load.
    let Ok(resp) = s.http.get("https://api.deezer.com/chart").send().await else {
        return Json(Vec::<serde_json::Value>::new()).into_response();
    };
    let Ok(chart): Result<Chart, _> = resp.json().await else {
        return Json(Vec::<serde_json::Value>::new()).into_response();
    };
    Json(
        chart
            .albums
            .data
            .into_iter()
            .take(10)
            .map(|a| {
                let cover = a.cover().to_string();
                let artist = a.artist.map(|x| x.name).unwrap_or_default();
                serde_json::json!({
                    "id": a.id,
                    "title": a.title,
                    "artist": artist,
                    "cover": cover,
                })
            })
            .collect::<Vec<_>>(),
    )
    .into_response()
}

/// Queue every track of a Deezer album that isn't already downloaded or
/// pending. The library only shows the album once all tracks land.
async fn api_enqueue_album(Path(id): Path<u64>, State(s): State<AppState>) -> impl IntoResponse {
    #[derive(Deserialize)]
    struct AlbumTrack {
        id: u64,
    }
    #[derive(Deserialize)]
    struct AlbumTracks {
        data: Vec<AlbumTrack>,
    }
    let Ok(resp) = s
        .http
        .get(format!(
            "https://api.deezer.com/album/{id}/tracks?limit=500"
        ))
        .send()
        .await
    else {
        return StatusCode::BAD_GATEWAY.into_response();
    };
    let Ok(page): Result<AlbumTracks, _> = resp.json().await else {
        return StatusCode::BAD_GATEWAY.into_response();
    };
    let tracks = page.data;
    let total = tracks.len();
    let mut enqueued = 0usize;
    {
        let db = s.db.lock().unwrap();
        for t in &tracks {
            let dzid = t.id as i64;
            let in_lib: bool = db
                .query_row(
                    "SELECT 1 FROM tracks WHERE deezer_id = ?1 LIMIT 1",
                    [dzid],
                    |_| Ok(()),
                )
                .is_ok();
            if in_lib {
                continue;
            }
            let pending: bool = db
                .query_row(
                    "SELECT 1 FROM downloads WHERE deezer_id = ?1 AND status IN ('queued','active') LIMIT 1",
                    [dzid],
                    |_| Ok(()),
                )
                .is_ok();
            if pending {
                continue;
            }
            db.execute(
                "INSERT INTO downloads (deezer_id, queued_at, updated_at)
                 VALUES (?1, strftime('%s','now'), strftime('%s','now'))",
                [dzid],
            )
            .ok();
            enqueued += 1;
        }
    }
    Json(serde_json::json!({"enqueued": enqueued, "total": total})).into_response()
}

/// Suggested songs: Deezer global chart, top 10.
async fn api_suggest(State(s): State<AppState>) -> impl IntoResponse {
    #[derive(Deserialize)]
    struct Chart {
        tracks: DzSearch,
    }
    let Ok(resp) = s.http.get("https://api.deezer.com/chart").send().await else {
        return StatusCode::BAD_GATEWAY.into_response();
    };
    let Ok(chart): Result<Chart, _> = resp.json().await else {
        return StatusCode::BAD_GATEWAY.into_response();
    };
    let tracks = with_contributors(&s.http, chart.tracks.data.into_iter().take(10).collect()).await;
    Json(
        tracks
            .iter()
            .map(|t| {
                serde_json::json!({
                    "dz": t.id,
                    "title": t.title,
                    "artist": display_artists(t),
                    "album": t.album.title,
                    "duration": t.duration,
                    "cover": t.album.cover_big,
                })
            })
            .collect::<Vec<_>>(),
    )
    .into_response()
}

#[derive(Deserialize)]
struct LikeBody {
    key: String,
    title: String,
    artist: String,
    #[serde(default)]
    album: String,
    #[serde(default)]
    cover: String,
}

async fn api_likes(State(s): State<AppState>) -> impl IntoResponse {
    let rows: Vec<serde_json::Value> =
        s.db.lock()
            .unwrap()
            .prepare("SELECT key, title, artist, album, cover FROM liked ORDER BY liked_at DESC")
            .map(|mut st| {
                st.query_map([], |r| {
                    Ok(serde_json::json!({
                        "key": r.get::<_, String>(0)?,
                        "title": r.get::<_, String>(1)?,
                        "artist": r.get::<_, String>(2)?,
                        "album": r.get::<_, String>(3)?,
                        "cover": r.get::<_, String>(4)?,
                    }))
                })
                .unwrap()
                .filter_map(|r| r.ok())
                .collect()
            })
            .unwrap_or_default();
    Json(rows)
}

async fn api_like(State(s): State<AppState>, Json(b): Json<LikeBody>) -> impl IntoResponse {
    if b.key.trim().is_empty() || b.title.trim().is_empty() {
        return StatusCode::BAD_REQUEST.into_response();
    }
    // Cards carry the search-time artist (main only); refresh full credits
    // from the per-track endpoint so liked songs list every artist.
    let mut artist = b.artist.clone();
    if let Some(id) = b
        .key
        .strip_prefix("dz:")
        .and_then(|v| v.parse::<u64>().ok())
    {
        if let Ok(resp) = s
            .http
            .get(format!("https://api.deezer.com/track/{id}"))
            .timeout(std::time::Duration::from_secs(4))
            .send()
            .await
        {
            if let Ok(t) = resp.json::<DzTrack>().await {
                artist = display_artists(&t);
            }
        }
    }
    s.db.lock()
        .unwrap()
        .execute(
            "INSERT INTO liked (key, title, artist, album, cover, liked_at)
             VALUES (?1,?2,?3,?4,?5,strftime('%s','now'))
             ON CONFLICT(key) DO UPDATE SET
               title=excluded.title, artist=excluded.artist,
               album=excluded.album, cover=excluded.cover",
            rusqlite::params![b.key, b.title, artist, b.album, b.cover],
        )
        .ok();
    Json(serde_json::json!({"liked": true})).into_response()
}

async fn api_unlike(
    State(s): State<AppState>,
    Query(q): Query<HashMap<String, String>>,
) -> impl IntoResponse {
    match q.get("key") {
        Some(k) => {
            s.db.lock()
                .unwrap()
                .execute("DELETE FROM liked WHERE key = ?1", [k])
                .ok();
            Json(serde_json::json!({"liked": false})).into_response()
        }
        None => StatusCode::BAD_REQUEST.into_response(),
    }
}

#[derive(Deserialize)]
struct PlaylistBody {
    name: String,
}

#[derive(Deserialize)]
struct PlaylistTrackBody {
    key: String,
    title: String,
    #[serde(default)]
    artist: String,
    #[serde(default)]
    album: String,
    #[serde(default)]
    cover: String,
    #[serde(default)]
    duration: i64,
}

/// Valid playlist name: trimmed, non-empty, bounded so the sidebar stays sane.
fn clean_playlist_name(raw: &str) -> Option<String> {
    let name = raw.trim();
    if name.is_empty() || name.chars().count() > 120 {
        return None;
    }
    Some(name.to_string())
}

/// GET /api/playlists — every playlist with its track count and first cover.
async fn api_playlists(State(s): State<AppState>) -> impl IntoResponse {
    let rows: Vec<serde_json::Value> = s
        .db
        .lock()
        .unwrap()
        .prepare(
            "SELECT p.id, p.name, p.created_at,
                    COUNT(t.key),
                    COALESCE((SELECT cover FROM playlist_tracks
                              WHERE playlist_id = p.id AND cover != ''
                              ORDER BY position LIMIT 1), '')
             FROM playlists p
             LEFT JOIN playlist_tracks t ON t.playlist_id = p.id
             GROUP BY p.id
             ORDER BY p.created_at DESC",
        )
        .map(|mut st| {
            st.query_map([], |r| {
                Ok(serde_json::json!({
                    "id": r.get::<_, i64>(0)?,
                    "name": r.get::<_, String>(1)?,
                    "created_at": r.get::<_, i64>(2)?,
                    "track_count": r.get::<_, i64>(3)?,
                    "cover": r.get::<_, String>(4)?,
                }))
            })
            .unwrap()
            .filter_map(|r| r.ok())
            .collect()
        })
        .unwrap_or_default();
    Json(rows)
}

/// GET /api/playlists/:id — playlist metadata plus its ordered tracks.
async fn api_playlist_get(State(s): State<AppState>, Path(id): Path<i64>) -> impl IntoResponse {
    let db = s.db.lock().unwrap();
    let (name, created_at): (String, i64) = match db.query_row(
        "SELECT name, created_at FROM playlists WHERE id = ?1",
        [id],
        |r| Ok((r.get(0)?, r.get(1)?)),
    ) {
        Ok(row) => row,
        Err(_) => return StatusCode::NOT_FOUND.into_response(),
    };
    let tracks: Vec<serde_json::Value> = db
        .prepare(
            "SELECT key, title, artist, album, cover, duration
             FROM playlist_tracks WHERE playlist_id = ?1
             ORDER BY position, added_at",
        )
        .map(|mut st| {
            st.query_map([id], |r| {
                Ok(serde_json::json!({
                    "key": r.get::<_, String>(0)?,
                    "title": r.get::<_, String>(1)?,
                    "artist": r.get::<_, String>(2)?,
                    "album": r.get::<_, String>(3)?,
                    "cover": r.get::<_, String>(4)?,
                    "duration": r.get::<_, i64>(5)?,
                }))
            })
            .unwrap()
            .filter_map(|r| r.ok())
            .collect()
        })
        .unwrap_or_default();
    let cover = tracks
        .iter()
        .find_map(|t| t.get("cover").and_then(|c| c.as_str()))
        .unwrap_or("")
        .to_string();
    Json(serde_json::json!({
        "id": id,
        "name": name,
        "created_at": created_at,
        "track_count": tracks.len(),
        "cover": cover,
        "tracks": tracks,
    }))
    .into_response()
}

/// POST /api/playlists {"name": "..."} — create an empty playlist.
async fn api_playlist_create(
    State(s): State<AppState>,
    Json(b): Json<PlaylistBody>,
) -> impl IntoResponse {
    let Some(name) = clean_playlist_name(&b.name) else {
        return StatusCode::BAD_REQUEST.into_response();
    };
    let db = s.db.lock().unwrap();
    db.execute(
        "INSERT INTO playlists (name, created_at, updated_at)
         VALUES (?1, strftime('%s','now'), strftime('%s','now'))",
        [&name],
    )
    .ok();
    let id = db.last_insert_rowid();
    Json(serde_json::json!({
        "id": id, "name": name, "track_count": 0,
        "cover": "", "created_at": now_unix(),
    }))
    .into_response()
}

/// PATCH /api/playlists/:id {"name": "..."} — rename a playlist.
async fn api_playlist_rename(
    State(s): State<AppState>,
    Path(id): Path<i64>,
    Json(b): Json<PlaylistBody>,
) -> impl IntoResponse {
    let Some(name) = clean_playlist_name(&b.name) else {
        return StatusCode::BAD_REQUEST.into_response();
    };
    let n = s
        .db
        .lock()
        .unwrap()
        .execute(
            "UPDATE playlists SET name = ?1, updated_at = strftime('%s','now')
             WHERE id = ?2",
            rusqlite::params![name, id],
        )
        .unwrap_or(0);
    if n == 0 {
        return StatusCode::NOT_FOUND.into_response();
    }
    Json(serde_json::json!({ "id": id, "name": name })).into_response()
}

/// DELETE /api/playlists/:id — remove a playlist and its track list.
async fn api_playlist_delete(State(s): State<AppState>, Path(id): Path<i64>) -> impl IntoResponse {
    let db = s.db.lock().unwrap();
    let n = db
        .execute("DELETE FROM playlists WHERE id = ?1", [id])
        .unwrap_or(0);
    if n == 0 {
        return StatusCode::NOT_FOUND.into_response();
    }
    db.execute("DELETE FROM playlist_tracks WHERE playlist_id = ?1", [id])
        .ok();
    StatusCode::NO_CONTENT.into_response()
}

/// POST /api/playlists/:id/tracks — append a song to a playlist.
/// Duplicate keys are ignored (idempotent add from a double tap).
async fn api_playlist_add_track(
    State(s): State<AppState>,
    Path(id): Path<i64>,
    Json(b): Json<PlaylistTrackBody>,
) -> impl IntoResponse {
    let key = b.key.trim();
    let valid = key
        .strip_prefix("dz:")
        .or_else(|| key.strip_prefix("db:"))
        .is_some_and(|n| !n.is_empty() && n.chars().all(|c| c.is_ascii_digit()));
    if !valid || b.title.trim().is_empty() {
        return StatusCode::BAD_REQUEST.into_response();
    }
    let db = s.db.lock().unwrap();
    let exists: bool = db
        .query_row("SELECT 1 FROM playlists WHERE id = ?1", [id], |_| Ok(()))
        .is_ok();
    if !exists {
        return StatusCode::NOT_FOUND.into_response();
    }
    let position: i64 = db
        .query_row(
            "SELECT COALESCE(MAX(position), 0) + 1 FROM playlist_tracks
             WHERE playlist_id = ?1",
            [id],
            |r| r.get(0),
        )
        .unwrap_or(1);
    let added = db
        .execute(
            "INSERT OR IGNORE INTO playlist_tracks
             (playlist_id, key, title, artist, album, cover, duration, position, added_at)
             VALUES (?1,?2,?3,?4,?5,?6,?7,?8,strftime('%s','now'))",
            rusqlite::params![
                id,
                key,
                b.title.trim(),
                b.artist,
                b.album,
                b.cover,
                b.duration,
                position
            ],
        )
        .unwrap_or(0);
    db.execute(
        "UPDATE playlists SET updated_at = strftime('%s','now') WHERE id = ?1",
        [id],
    )
    .ok();
    Json(serde_json::json!({ "added": added > 0 })).into_response()
}

/// DELETE /api/playlists/:id/tracks?key=dz:123 — remove one song.
async fn api_playlist_remove_track(
    State(s): State<AppState>,
    Path(id): Path<i64>,
    Query(q): Query<HashMap<String, String>>,
) -> impl IntoResponse {
    let Some(key) = q.get("key").filter(|k| !k.trim().is_empty()) else {
        return StatusCode::BAD_REQUEST.into_response();
    };
    let db = s.db.lock().unwrap();
    db.execute(
        "DELETE FROM playlist_tracks WHERE playlist_id = ?1 AND key = ?2",
        rusqlite::params![id, key],
    )
    .ok();
    db.execute(
        "UPDATE playlists SET updated_at = strftime('%s','now') WHERE id = ?1",
        [id],
    )
    .ok();
    StatusCode::NO_CONTENT.into_response()
}

/// DELETE /api/track/:id — delete a downloaded track: audio file, library
/// row, its `db:<id>` like, the cached Deezer->YouTube match and the
/// download job history.
///
/// The match and history must go too, not just the row: a re-download would
/// otherwise reuse the cached `yt_match` video id (the very recording the
/// user deleted) and skip searching. Dropping both is what makes "delete
/// then download again" produce a genuinely fresh, re-searched download.
async fn api_delete_track(State(s): State<AppState>, Path(id): Path<i64>) -> impl IntoResponse {
    let row: Option<(String, Option<i64>)> = s
        .db
        .lock()
        .unwrap()
        .query_row(
            "SELECT path, deezer_id FROM tracks WHERE id = ?1",
            [id],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )
        .ok();
    let Some((path, deezer_id)) = row else {
        return StatusCode::NOT_FOUND.into_response();
    };
    let _ = std::fs::remove_file(&path);
    // A re-download reuses `music/<video_id>.<ext>` as its final path; clear
    // the match first so the video id (and therefore the file name) is not
    // silently reused. Also drop the cached stream URL so playback cannot
    // serve the deleted video from memory.
    if let Some(dz) = deezer_id {
        purge_track_caches(&s, dz);
    }
    {
        let db = s.db.lock().unwrap();
        db.execute("DELETE FROM tracks WHERE id = ?1", [id]).ok();
        db.execute("DELETE FROM liked WHERE key = ?1", [format!("db:{id}")])
            .ok();
        // playlist rows would otherwise point at a file that no longer exists
        db.execute(
            "DELETE FROM playlist_tracks WHERE key = ?1",
            [format!("db:{id}")],
        )
        .ok();
    }
    StatusCode::NO_CONTENT.into_response()
}

/// Drop the caches that would otherwise make a deleted song come back as the
/// same download: the cached match, its download jobs, and the in-memory
/// stream URL for that video. Deliberately does NOT touch lyrics (tied to
/// the recording, not the match) or the audio file (already removed).
fn purge_track_caches(s: &AppState, deezer_id: i64) {
    let video_ids: Vec<String> = {
        let db = s.db.lock().unwrap();
        let mut st = match db.prepare(
            "SELECT video_id FROM yt_match WHERE deezer_id = ?1
             UNION SELECT video_id FROM downloads WHERE deezer_id = ?1",
        ) {
            Ok(st) => st,
            Err(_) => return,
        };
        st.query_map([deezer_id], |r| r.get::<_, String>(0))
            .map(|rows| rows.filter_map(|r| r.ok()).collect())
            .unwrap_or_default()
    };
    {
        let db = s.db.lock().unwrap();
        db.execute("DELETE FROM yt_match WHERE deezer_id = ?1", [deezer_id])
            .ok();
        db.execute("DELETE FROM downloads WHERE deezer_id = ?1", [deezer_id])
            .ok();
    }
    let mut urls = s.urls.lock().unwrap();
    for id in video_ids {
        urls.remove(&id);
    }
}

/// POST /api/auth/device — retired (its OAuth device flow is gone; auth is
/// via cookies.txt). Kept as a route so older frontends fail cleanly.
async fn api_auth_device(State(_s): State<AppState>) -> impl IntoResponse {
    (
        StatusCode::CONFLICT,
        "device sign-in is retired; auth is via cookies.txt",
    )
        .into_response()
}

/// GET /api/auth/status — retired; always 410 Gone.
async fn api_auth_status(State(_s): State<AppState>) -> impl IntoResponse {
    (StatusCode::GONE, "device sign-in is retired").into_response()
}

/// POST /api/auth/logout — retired; always 410 Gone.
async fn api_auth_logout(State(_s): State<AppState>) -> impl IntoResponse {
    (StatusCode::GONE, "device sign-in is retired").into_response()
}

/// GET /api/cookies — whether a cookies.txt is installed.
async fn api_cookies_status() -> impl IntoResponse {
    let present = std::fs::metadata(cookies_file())
        .map(|m| m.len() > 0)
        .unwrap_or(false);
    Json(serde_json::json!({ "present": present }))
}

/// POST /api/cookies — install a cookies.txt (same file the desktop reads
/// from its data dir). Body is the raw Netscape-format export: paste it
/// from the browser extension while logged into YouTube. Validated
/// strictly — yt-dlp ignores malformed jars silently, which looks exactly
/// like being throttled.
async fn api_cookies_install(body: String) -> impl IntoResponse {
    if body.len() > 1024 * 1024 {
        return (StatusCode::PAYLOAD_TOO_LARGE, "cookies file too large").into_response();
    }
    let mut lines = body.lines().filter(|l| !l.trim().is_empty());
    let header = lines.next().unwrap_or("");
    let ok_header = header.starts_with("# Netscape HTTP Cookie File")
        || header.starts_with("# HTTP Cookie File");
    let ok_body = body.contains("youtube.com")
        && body.lines().any(|l| {
            let l = l.trim();
            !l.starts_with('#') && l.split('\t').count() >= 6
        });
    if !(ok_header && ok_body) {
        return (
            StatusCode::BAD_REQUEST,
            "not a Netscape cookie export (need the '# Netscape HTTP Cookie File' header and youtube.com rows)",
        )
            .into_response();
    }
    if std::fs::write(cookies_file(), body).is_err() {
        return (
            StatusCode::INTERNAL_SERVER_ERROR,
            "could not write cookies.txt",
        )
            .into_response();
    }
    Json(serde_json::json!({ "ok": true, "cookies": true })).into_response()
}

/// POST /api/cookies/import — one-click cookie setup: read YouTube login
/// cookies from a browser on this device into the jar, validated with a
/// real fetch. This is the non-technical path; the paste box stays as the
/// fallback for locked browsers and phones without desktop browsers.
async fn api_cookies_import(State(s): State<AppState>) -> impl IntoResponse {
    match import_browser_cookies(&s.downloader).await {
        Ok(browser) => {
            // re-probe now so the UI flips to ok immediately instead of
            // showing the stale anonymous state until the next cycle
            health_check_once(&s).await;
            Json(serde_json::json!({ "ok": true, "browser": browser })).into_response()
        }
        Err(e) => (StatusCode::BAD_GATEWAY, e).into_response(),
    }
}

/// JSON API for the React frontend.
async fn api_library(State(s): State<AppState>) -> impl IntoResponse {
    let rows: Vec<serde_json::Value> = s
        .db
        .lock()
        .unwrap()
        .prepare("SELECT id, title, artist, album, duration, video_id, COALESCE(cover_url,''), COALESCE(deezer_id,0), COALESCE(album_id,0), COALESCE(album_tracks,0) FROM tracks ORDER BY id")
        .map(|mut st| {
            st.query_map([], |r| {
                let id: i64 = r.get(0)?;
                Ok(serde_json::json!({
                    "id": id,
                    "title": r.get::<_, String>(1)?,
                    "artist": r.get::<_, String>(2)?,
                    "album": r.get::<_, String>(3)?,
                    "duration": r.get::<_, i64>(4)?,
                    "video_id": r.get::<_, String>(5)?,
                    "cover": r.get::<_, String>(6)?,
                    "deezer_id": r.get::<_, i64>(7)?,
                    "album_id": r.get::<_, i64>(8)?,
                    "album_tracks": r.get::<_, i64>(9)?,
                    "stream": format!("/track/{id}"),
                    "cover_url": format!("/cover/{id}"),
                }))
            })
            .unwrap()
            .filter_map(|r| r.ok())
            .collect()
        })
        .unwrap_or_default();
    Json(rows)
}

/// One-time self-heal for rows stored before full artist credits shipped:
/// refreshes library + liked artist strings from the per-track endpoint.
/// Best-effort, concurrent; returns how many rows changed.
async fn api_refresh_artists(State(s): State<AppState>) -> impl IntoResponse {
    // album_id / album_tracks ride along so this same pass backfills album
    // identity for rows downloaded before album tracking existed.
    let tracks: Vec<(i64, String, i64, i64, i64)> = s
        .db
        .lock()
        .unwrap()
        .prepare(
            "SELECT id, artist, deezer_id, COALESCE(album_id,0), COALESCE(album_tracks,0)
             FROM tracks WHERE deezer_id != 0",
        )
        .map(|mut st| {
            st.query_map([], |r| {
                Ok((
                    r.get(0)?,
                    r.get(1)?,
                    r.get(2)?,
                    r.get(3)?,
                    r.get(4)?,
                ))
            })
            .unwrap()
            .filter_map(|r| r.ok())
            .collect()
        })
        .unwrap_or_default();
    let liked: Vec<(String, String)> =
        s.db.lock()
            .unwrap()
            .prepare("SELECT key, artist FROM liked WHERE key LIKE 'dz:%'")
            .map(|mut st| {
                st.query_map([], |r| {
                    let key: String = r.get(0)?;
                    Ok((key, r.get(1)?))
                })
                .unwrap()
                .filter_map(|r| r.ok())
                .collect()
            })
            .unwrap_or_default();
    enum Target {
        Track(i64),
        Like(String),
    }
    let mut set = tokio::task::JoinSet::new();
    for (id, _stored, dz, _album_id, _album_tracks) in &tracks {
        let http = s.http.clone();
        let id = *id;
        let dz = *dz as u64;
        set.spawn(async move {
            let res = http
                .get(format!("https://api.deezer.com/track/{dz}"))
                .timeout(std::time::Duration::from_secs(4))
                .send()
                .await;
            let full = match res {
                Ok(r) => r.json::<DzTrack>().await.ok().map(|t| {
                    let album_id = t.album.id as i64;
                    (display_artists(&t), album_id)
                }),
                Err(_) => None,
            };
            (Target::Track(id), full)
        });
    }
    for (key, _stored) in &liked {
        let http = s.http.clone();
        let key = key.clone();
        let dz = key.strip_prefix("dz:").and_then(|v| v.parse::<u64>().ok());
        let Some(dz) = dz else { continue };
        set.spawn(async move {
            let res = http
                .get(format!("https://api.deezer.com/track/{dz}"))
                .timeout(std::time::Duration::from_secs(4))
                .send()
                .await;
            let full = match res {
                Ok(r) => r.json::<DzTrack>().await.ok().map(|t| display_artists(&t)),
                Err(_) => None,
            };
            (Target::Like(key), full.map(|artist| (artist, 0i64)))
        });
    }
    let mut track_updates: Vec<(i64, String)> = Vec::new();
    let mut like_updates: Vec<(String, String)> = Vec::new();
    // (track id, album id) rows still missing album identity
    let mut album_updates: Vec<(i64, i64)> = Vec::new();
    let stored_of = |t: &Target| -> Option<&str> {
        match t {
            Target::Track(id) => tracks
                .iter()
                .find(|(i, _, _, _, _)| i == id)
                .map(|(_, a, _, _, _)| a.as_str()),
            Target::Like(k) => liked
                .iter()
                .find(|(kk, _)| kk == k)
                .map(|(_, a)| a.as_str()),
        }
    };
    while let Some(res) = set.join_next().await {
        let Ok((target, Some((full, album_id)))) = res else {
            continue;
        };
        if stored_of(&target) != Some(full.as_str()) {
            match &target {
                Target::Track(id) => track_updates.push((*id, full.clone())),
                Target::Like(key) => like_updates.push((key.clone(), full.clone())),
            }
        }
        if let Target::Track(id) = target {
            if album_id > 0 {
                let needs_album = tracks
                    .iter()
                    .find(|(i, _, _, _, _)| *i == id)
                    .is_some_and(|(_, _, _, aid, at)| *aid == 0 || *at == 0);
                if needs_album {
                    album_updates.push((id, album_id));
                }
            }
        }
    }
    // Second pass: learn each missing album's track total, cached per album
    // within this run so a whole album costs one extra Deezer call.
    let mut album_counts: HashMap<i64, i64> = HashMap::new();
    for (_, _, _, aid, at) in &tracks {
        if *aid > 0 && *at > 0 {
            album_counts.entry(*aid).or_insert(*at);
        }
    }
    let needed: std::collections::HashSet<i64> = album_updates
        .iter()
        .map(|(_, aid)| *aid)
        .filter(|aid| !album_counts.contains_key(aid))
        .collect();
    let mut count_set = tokio::task::JoinSet::new();
    for aid in needed {
        let http = s.http.clone();
        count_set.spawn(async move { (aid, album_track_count(&http, aid as u64).await) });
    }
    while let Some(res) = count_set.join_next().await {
        if let Ok((aid, n)) = res {
            if n > 0 {
                album_counts.insert(aid, n);
            }
        }
    }
    let mut albums_updated = 0usize;
    {
        let db = s.db.lock().unwrap();
        for (id, artist) in &track_updates {
            db.execute(
                "UPDATE tracks SET artist = ?1 WHERE id = ?2",
                rusqlite::params![artist, id],
            )
            .ok();
        }
        for (key, artist) in &like_updates {
            db.execute(
                "UPDATE liked SET artist = ?1 WHERE key = ?2",
                rusqlite::params![artist, key],
            )
            .ok();
        }
        for (id, album_id) in &album_updates {
            if let Some(total) = album_counts.get(album_id) {
                db.execute(
                    "UPDATE tracks SET album_id = ?1, album_tracks = ?2 WHERE id = ?3",
                    rusqlite::params![album_id, total, id],
                )
                .ok();
                albums_updated += 1;
            }
        }
    }
    Json(serde_json::json!({
        "tracks_updated": track_updates.len(),
        "likes_updated": like_updates.len(),
        "albums_updated": albums_updated,
    }))
    .into_response()
}

async fn api_search(
    State(s): State<AppState>,
    Query(q): Query<HashMap<String, String>>,
) -> impl IntoResponse {
    let query = q.get("q").cloned().unwrap_or_default();
    if query.trim().is_empty() {
        return Json(Vec::<serde_json::Value>::new()).into_response();
    }
    let Ok(resp) = s
        .http
        .get("https://api.deezer.com/search")
        .query(&[("q", &query)])
        .send()
        .await
    else {
        return StatusCode::BAD_GATEWAY.into_response();
    };
    let Ok(res): Result<DzSearch, _> = resp.json().await else {
        return StatusCode::BAD_GATEWAY.into_response();
    };
    let tracks = with_contributors(&s.http, res.data.into_iter().take(10).collect()).await;
    Json(
        tracks
            .iter()
            .map(|t| {
                serde_json::json!({
                    "dz": t.id,
                    "title": t.title,
                    "artist": display_artists(t),
                    "album": t.album.title,
                    "duration": t.duration,
                    "cover": t.album.cover_big,
                })
            })
            .collect::<Vec<_>>(),
    )
    .into_response()
}

/// GET /api/search-albums?q=... — Deezer album search, returns up to 6 albums.
async fn api_search_albums(
    State(s): State<AppState>,
    Query(q): Query<HashMap<String, String>>,
) -> impl IntoResponse {
    let query = q.get("q").cloned().unwrap_or_default();
    if query.trim().is_empty() {
        return Json(Vec::<serde_json::Value>::new()).into_response();
    }
    let Ok(resp) = s
        .http
        .get("https://api.deezer.com/search/album")
        .query(&[("q", &query), ("limit", &"6".to_string())])
        .send()
        .await
    else {
        return StatusCode::BAD_GATEWAY.into_response();
    };
    let Ok(body): Result<serde_json::Value, _> = resp.json().await else {
        return StatusCode::BAD_GATEWAY.into_response();
    };
    let albums = body["data"].as_array().cloned().unwrap_or_default();
    Json(
        albums
            .into_iter()
            .take(6)
            .map(|a| {
                let cover = a["cover_big"]
                    .as_str()
                    .or_else(|| a["cover_medium"].as_str())
                    .or_else(|| a["cover"].as_str())
                    .unwrap_or("")
                    .to_string();
                let artist = a["artist"]["name"].as_str().unwrap_or("").to_string();
                serde_json::json!({
                    "id": a["id"].as_u64().unwrap_or(0),
                    "title": a["title"].as_str().unwrap_or(""),
                    "artist": artist,
                    "cover": cover,
                    "nb_tracks": a["nb_tracks"].as_u64().unwrap_or(0),
                })
            })
            .collect::<Vec<_>>(),
    )
    .into_response()
}

/// GET /api/album-tracks/:id — Deezer album tracks as search-hit shapes (for preview).
async fn api_album_tracks(
    Path(id): Path<u64>,
    State(s): State<AppState>,
) -> impl IntoResponse {
    let Ok(resp) = s
        .http
        .get(format!("https://api.deezer.com/album/{id}"))
        .send()
        .await
    else {
        return StatusCode::BAD_GATEWAY.into_response();
    };
    let Ok(body): Result<serde_json::Value, _> = resp.json().await else {
        return StatusCode::BAD_GATEWAY.into_response();
    };
    let album_title = body["title"].as_str().unwrap_or("");
    let album_cover = body["cover_big"]
        .as_str()
        .or_else(|| body["cover_medium"].as_str())
        .unwrap_or("");
    let album_artist = body["artist"]["name"].as_str().unwrap_or("");
    let tracks = body["tracks"]["data"].as_array().cloned().unwrap_or_default();
    Json(
        tracks
            .into_iter()
            .map(|t| {
                let artist = t["artist"]["name"].as_str().unwrap_or(album_artist);
                serde_json::json!({
                    "dz": t["id"].as_u64().unwrap_or(0),
                    "title": t["title"].as_str().unwrap_or(""),
                    "artist": artist,
                    "album": album_title,
                    "duration": t["duration"].as_u64().unwrap_or(0),
                    "cover": album_cover,
                })
            })
            .collect::<Vec<_>>(),
    )
    .into_response()
}

/// Lightweight typeahead for the search bar: single Deezer `/search`
/// request capped to 6 rows and no per-track contributor enrichment
/// (unlike `/api/search`), so it's cheap enough to call per keystroke
/// (debounced, min 2 chars). NOTE: Deezer has no `/suggest` endpoint —
/// it answers 600 "Unknown path components", hence `/search` here.
async fn api_autocomplete(
    State(s): State<AppState>,
    Query(q): Query<HashMap<String, String>>,
) -> impl IntoResponse {
    let query = q.get("q").cloned().unwrap_or_default();
    if query.trim().chars().count() < 2 {
        return Json(Vec::<serde_json::Value>::new()).into_response();
    }
    let Ok(resp) = s
        .http
        .get("https://api.deezer.com/search")
        .query(&[("q", &query), ("limit", &"6".to_string())])
        .send()
        .await
    else {
        return StatusCode::BAD_GATEWAY.into_response();
    };
    let Ok(res): Result<DzSearch, _> = resp.json().await else {
        return StatusCode::BAD_GATEWAY.into_response();
    };
    Json(
        res.data
            .into_iter()
            .take(6)
            .map(|t| {
                serde_json::json!({
                    "dz": t.id,
                    "title": if t.title_short.is_empty() { t.title } else { t.title_short },
                    "artist": t.artist.name,
                    "album": t.album.title,
                    "duration": t.duration,
                    "cover": t.album.cover_big,
                })
            })
            .collect::<Vec<_>>(),
    )
    .into_response()
}

/// Resolve one exact Deezer track to playable audio (cached match first).
async fn api_resolve(
    State(s): State<AppState>,
    Query(q): Query<HashMap<String, String>>,
) -> impl IntoResponse {
    let dzid: u64 = match q.get("dz").and_then(|v| v.parse().ok()) {
        Some(id) => id,
        None => return StatusCode::BAD_REQUEST.into_response(),
    };
    let cooling = cooled_down(&s);
    if cooling.is_some() {
        return (
            StatusCode::SERVICE_UNAVAILABLE,
            "YouTube cooling down — retry shortly",
        )
            .into_response();
    }
    let Ok(resp) = s
        .http
        .get(format!("https://api.deezer.com/track/{dzid}"))
        .send()
        .await
    else {
        return StatusCode::BAD_GATEWAY.into_response();
    };
    let Ok(t): Result<DzTrack, _> = resp.json().await else {
        return StatusCode::BAD_GATEWAY.into_response();
    };
    let fresh = q.get("fresh").map(|v| v == "1").unwrap_or(false);
    // Full song only: when YouTube has no match we 404 instead of handing
    // out the 30s Deezer preview. Previews don't play in the Android
    // WebView and the app promises full tracks, so never fall back to them.
    match youtube_match(&s.downloader, &s.backend, &s.db, &t, fresh).await {
        Some((video_id, _)) => {
            // Warm the stream-URL cache now so the <audio> element's first
            // /stream request hits cache instead of spawning its own yt-dlp
            // `-g` (that second spawn was the slow-start users felt).
            let warm = s.clone();
            let warm_id = video_id.clone();
            tokio::spawn(async move {
                let _ = resolve_url(&warm, &warm_id, false).await;
            });
            Json(serde_json::json!({
                "dz": t.id,
                "title": t.title,
                "artist": display_artists(&t),
                "album": t.album.title,
                "duration": t.duration,
                "cover": t.album.cover_big,
                "video_id": video_id,
                "stream": format!("/stream/{video_id}"),
            }))
            .into_response()
        }
        None => StatusCode::NOT_FOUND.into_response(),
    }
}

/// GET /api/downloader — full downloader status for diagnostics.
async fn api_downloader(State(s): State<AppState>) -> impl IntoResponse {
    Json(downloader_json(&s, None))
}

/// Shared status payload. `update_outcome` is only set by the update
/// endpoint so the UI can report what the update actually did.
fn downloader_json(s: &AppState, update_outcome: Option<&str>) -> serde_json::Value {
    s.downloader.read(|d| {
        serde_json::json!({
            "backend": s.backend.name(),
            "binary_source": d.binary_source,
            "path": d.binary_path,
            "version": d.version,
            "latest_known_version": d.latest,
            "update_available": d.update_available,
            "last_check_at": d.last_check_at,
            "last_update_at": d.last_update_at,
            "health": d.health,
            "last_error": d.last_error,
            "ffmpeg": d.ffmpeg,
            "js_runtimes": d.runtimes,
            "js_runtime_in_use": d.runtime_in_use,
            "js_runtime_setting": d.runtime_setting,
            "ejs_available": d.ejs_available,
            "ejs_note": d.ejs_note,
            "update_outcome": update_outcome,
        })
    })
}

/// POST /api/downloader/recheck — run one health probe now, no update.
async fn api_downloader_recheck(State(s): State<AppState>) -> impl IntoResponse {
    health_check_once(&s).await;
    api_downloader(State(s)).await.into_response()
}

/// POST /api/downloader/update — run the update flow now.
async fn api_downloader_update(State(s): State<AppState>) -> impl IntoResponse {
    if !matches!(s.backend, Backend::YtDlp) {
        return (
            StatusCode::CONFLICT,
            "songnestpy backend: no binary to update",
        )
            .into_response();
    }
    let outcome = run_update(&s).await;
    // refresh health once after the attempt (no further side effects)
    health_check_once(&s).await;
    // Surface the update result: without this a failed update looked like
    // success ("Downloader updated") and the real reason was lost when the
    // re-check overwrote last_error. "already on the latest version" is a
    // benign no-op, not an error.
    if !outcome.starts_with("updated") && !outcome.starts_with("already on") {
        let mut d = s.downloader.inner.write().unwrap();
        if d.last_error.is_empty() {
            d.last_error = outcome.clone();
        } else if !outcome.starts_with("offline") {
            d.last_error = format!("{} (update: {})", d.last_error, outcome);
        }
    }
    Json(downloader_json(&s, Some(&outcome))).into_response()
}

#[derive(Deserialize)]
struct RuntimeSettingBody {
    setting: String,
}

/// POST /api/downloader/runtime {"setting": "auto|deno|node|bun|quickjs[":/path]"}
async fn api_downloader_runtime(
    State(s): State<AppState>,
    Json(b): Json<RuntimeSettingBody>,
) -> impl IntoResponse {
    let (setting, setting_path) = parse_runtime_setting(&b.setting);
    if setting != "auto" && !["deno", "node", "bun", "quickjs"].contains(&setting.as_str()) {
        return (
            StatusCode::BAD_REQUEST,
            "setting must be auto|deno|node|bun|quickjs",
        )
            .into_response();
    }
    if std::fs::write("js_runtime.txt", &b.setting).is_err() {
        return (
            StatusCode::INTERNAL_SERVER_ERROR,
            "could not persist setting",
        )
            .into_response();
    }
    {
        let mut d = s.downloader.inner.write().unwrap();
        d.runtime_setting = setting;
        d.setting_path = setting_path;
    }
    // re-detect against the new setting (cheap, local probes only)
    let runtimes = {
        let (setting, path) = s
            .downloader
            .read(|d| (d.runtime_setting.clone(), d.setting_path.clone()));
        detect_runtimes(
            path.map(|(_, p)| (setting.split(':').next().unwrap_or("auto").to_string(), p)),
        )
        .await
    };
    s.downloader.inner.write().unwrap().runtimes = runtimes;
    api_downloader(State(s)).await.into_response()
}

async fn health(State(s): State<AppState>) -> impl IntoResponse {
    let d = s
        .downloader
        .read(|d| (d.version.clone(), d.latest.clone(), d.update_available));
    let (ver, latest, update_available) = d;
    let depth: i64 =
        s.db.lock()
            .unwrap()
            .query_row(
                "SELECT COUNT(*) FROM downloads WHERE status IN ('queued','active')",
                [],
                |r| r.get(0),
            )
            .unwrap_or(0);
    // "Signed in" == a cookies.txt is present (songnestpy hands it to
    // yt-dlp); desktop yt-dlp reads its own cookie args the same way.
    #[cfg(feature = "songnestpy")]
    let authed = matches!(&s.backend, Backend::SongnestPy(ex) if ex.is_logged_in());
    #[cfg(not(feature = "songnestpy"))]
    let authed = false;
    Json(serde_json::json!({
        "backend": s.backend.name(),
        "authed": authed,
        "yt_dlp": ver,
        "latest_release": latest,
        "update_available": update_available,
        "queue_depth": depth,
        "cooldown_secs": cooled_down(&s).unwrap_or(0),
    }))
}

/// Wait for zero in-flight calls, up to 10 minutes. False = timed out
/// (updater skips the cycle and tries again in 24h).
async fn wait_idle(dl: &DownloaderState) -> bool {
    let start = Instant::now();
    loop {
        let n = dl.read(|d| d.active);
        if n == 0 {
            return true;
        }
        if start.elapsed() > Duration::from_secs(600) {
            return false;
        }
        tokio::time::sleep(Duration::from_secs(5)).await;
    }
}

/// Verify downloaded bytes against a SHA2-256SUMS-style listing.
/// Refuses (Err) on missing entry or mismatch.
fn verify_checksum(bytes: &[u8], sums_text: &str, asset_name: &str) -> Result<(), String> {
    let expect = sums_text.lines().find_map(|l| {
        let mut it = l.split_whitespace();
        let (hash, name) = (it.next()?, it.next()?);
        (name.trim_start_matches('*') == asset_name).then(|| hash.to_string())
    });
    match expect {
        None => Err("checksum file has no entry for the asset; refusing to install".to_string()),
        Some(expect) => {
            use sha2::{Digest, Sha256};
            let mut h = Sha256::new();
            h.update(bytes);
            if hex::encode(h.finalize()) == expect.to_lowercase() {
                Ok(())
            } else {
                Err("checksum mismatch; refusing to install".to_string())
            }
        }
    }
}

/// Atomically swap tmp into dest (keeping .bak), with rollback.
/// `probe` answers whether a file is a working binary.
fn swap_binary(
    tmp: &std::path::Path,
    dest: &std::path::Path,
    probe: &dyn Fn(&std::path::Path) -> bool,
) -> Result<(), String> {
    if !probe(tmp) {
        let _ = std::fs::remove_file(tmp);
        return Err("downloaded binary failed --version; discarded".to_string());
    }
    let had_previous = dest.exists();
    let bak = dest.with_extension("bak");
    if had_previous {
        let _ = std::fs::remove_file(&bak);
        if std::fs::rename(dest, &bak).is_err() {
            let _ = std::fs::remove_file(tmp);
            return Err("could not stage previous binary".to_string());
        }
    }
    if std::fs::rename(tmp, dest).is_err() {
        if had_previous {
            let _ = std::fs::rename(&bak, dest);
        }
        return Err("install rename failed; previous copy restored".to_string());
    }
    if !probe(dest) {
        let _ = std::fs::remove_file(dest);
        if had_previous {
            let _ = std::fs::rename(&bak, dest);
        }
        return Err("installed binary failed --version; rolled back".to_string());
    }
    Ok(())
}

fn install_path() -> std::path::PathBuf {
    managed_bin_path()
}

/// Download + verify + atomically install a managed yt-dlp copy.
/// Returns a human-readable outcome. Never touches PATH installs.
async fn run_update(s: &AppState) -> String {
    let http = &s.http;
    let dl = &s.downloader;
    let rel: serde_json::Value = match tokio::time::timeout(
        Duration::from_secs(15),
        http.get("https://api.github.com/repos/yt-dlp/yt-dlp/releases/latest")
            .header("User-Agent", "songnest")
            .send(),
    )
    .await
    {
        Ok(Ok(r)) => match r.json().await {
            Ok(j) => j,
            Err(e) => return format!("release metadata unreadable: {e}"),
        },
        _ => {
            return "offline or GitHub unreachable".to_string();
        }
    };
    // Nothing to do when the managed copy already matches the release:
    // without this every manual "Update" re-downloaded + reinstalled the
    // same binary and looked like it did nothing.
    if let Some(tag) = rel.get("tag_name").and_then(|v| v.as_str()) {
        let current = dl.read(|d| d.version.clone());
        if !current.is_empty()
            && cmp_date_version(
                tag.trim_start_matches(|c: char| !c.is_ascii_alphanumeric()),
                &current,
            ) != std::cmp::Ordering::Greater
        {
            return format!("already on the latest version ({current})");
        }
    }
    let assets = rel
        .get("assets")
        .and_then(|a| a.as_array())
        .cloned()
        .unwrap_or_default();
    let by_name = |n: &str| {
        assets.iter().find_map(|a| {
            (a.get("name").and_then(|v| v.as_str()) == Some(n))
                .then(|| a.get("browser_download_url").and_then(|u| u.as_str()))
                .flatten()
                .map(|u| u.to_string())
        })
    };
    // asset names verified against the live release asset list
    let want_asset = if cfg!(windows) {
        "yt-dlp.exe"
    } else if cfg!(target_os = "macos") {
        if cfg!(target_arch = "aarch64") {
            "yt-dlp_macos"
        } else {
            "yt-dlp_macos_legacy"
        }
    } else if cfg!(target_arch = "aarch64") {
        "yt-dlp_linux_aarch64"
    } else {
        "yt-dlp_linux"
    };
    let Some(asset_url) = by_name(want_asset) else {
        return format!("release has no asset named {want_asset}");
    };
    let Some(sums_url) = by_name("SHA2-256SUMS") else {
        return "release is missing SHA2-256SUMS; refusing to install".to_string();
    };
    async fn get_bytes(http: &reqwest::Client, url: &str) -> Option<Vec<u8>> {
        let resp = tokio::time::timeout(
            Duration::from_secs(300),
            http.get(url).header("User-Agent", "songnest").send(),
        )
        .await
        .ok()?
        .ok()?;
        let resp = resp.error_for_status().ok()?;
        resp.bytes().await.ok().map(|b| b.to_vec())
    }
    let (sums, bytes) = tokio::join!(get_bytes(http, &sums_url), get_bytes(http, &asset_url));
    let (Some(sums), Some(bytes)) = (sums, bytes) else {
        return "download failed".to_string();
    };
    let sums = String::from_utf8_lossy(&sums);
    if let Err(e) = verify_checksum(&bytes, &sums, want_asset) {
        return e;
    }
    let dest = install_path();
    if let Some(parent) = dest.parent() {
        let _ = std::fs::create_dir_all(parent);
    }
    // never swap under running jobs
    if !wait_idle(dl).await {
        return "downloads in progress; update skipped, will retry in 24h".to_string();
    }
    let tmp = dest.with_extension("new");
    if std::fs::write(&tmp, &bytes).is_err() {
        return "could not write temp file".to_string();
    }
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = std::fs::set_permissions(&tmp, std::fs::Permissions::from_mode(0o755));
    }
    // Windows: cannot overwrite a running exe -> rename aside first
    #[cfg(windows)]
    {
        if dest.exists() {
            let _ = std::fs::rename(&dest, dest.with_extension("old"));
        }
    }
    let probe = |p: &std::path::Path| {
        std::process::Command::new(p)
            .arg("--version")
            .output()
            .map(|o| o.status.success())
            .unwrap_or(false)
    };
    if let Err(e) = swap_binary(&tmp, &dest, &probe) {
        return e;
    }
    // re-detect against the fresh binary
    let fresh = init_downloader().await;
    let (version, ejs, note) =
        fresh.read(|d| (d.version.clone(), d.ejs_available, d.ejs_note.clone()));
    {
        let mut d = dl.inner.write().unwrap();
        d.binary_path = dest.to_string_lossy().into_owned();
        d.binary_source = "managed".to_string();
        d.version = version;
        d.ejs_available = ejs;
        d.ejs_note = note;
        d.latest = None;
        d.update_available = false;
        d.last_check_at = now_unix();
        d.last_update_at = Some(now_unix());
        d.health = Health::Unknown;
        d.last_error.clear();
    }
    "updated to the managed copy".to_string()
}

fn now_unix() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0)
}

/// One update-check cycle: compare installed vs latest, update when a
/// managed copy exists and something newer is out.
async fn update_cycle(s: &AppState) {
    let (has_managed, current) = s.downloader.read(|d| {
        (
            d.binary_source == "managed" && !d.binary_path.is_empty(),
            d.version.clone(),
        )
    });
    let latest: Option<String> = fetch_latest_tag(&s.http).await;
    {
        let mut d = s.downloader.inner.write().unwrap();
        d.latest = latest.clone();
        d.last_check_at = now_unix();
        d.update_available = match (&latest, current.is_empty()) {
            (Some(l), false) => {
                cmp_date_version(
                    l.trim_start_matches(|c: char| !c.is_ascii_alphanumeric()),
                    &current,
                ) == std::cmp::Ordering::Greater
            }
            _ => false,
        };
    }
    if has_managed && s.downloader.read(|d| d.update_available) {
        let outcome = run_update(s).await;
        s.downloader.inner.write().unwrap().last_error = outcome;
    }
}

async fn fetch_latest_tag(http: &reqwest::Client) -> Option<String> {
    let r = tokio::time::timeout(
        Duration::from_secs(15),
        http.get("https://api.github.com/repos/yt-dlp/yt-dlp/releases/latest")
            .header("User-Agent", "songnest")
            .send(),
    )
    .await
    .ok()?
    .ok()?;
    let j: serde_json::Value = r.json().await.ok()?;
    j.get("tag_name")
        .and_then(|v| v.as_str())
        .map(|t| t.to_string())
}

/// Health probe: resolve the stable test video, classify the failure.
/// Order: offline -> rate_limited -> js_runtime_missing -> outdated.
/// Only Outdated triggers an update attempt (then exactly one re-check).
/// Backend-agnostic health probe: fetch a playable URL for the stable test
/// video. yt-dlp runs `-g`; SongnestPy resolves on-device.
async fn probe_fetch(s: &AppState) -> anyhow::Result<String> {
    match &s.backend {
        Backend::YtDlp => {
            let YtDlpCall { mut cmd, _guard } = ytdlp_command(&s.downloader)?;
            let out = cmd
                .args(cookie_args())
                .args(["-g", "https://youtube.com/watch?v=jNQXAC9IVRw"])
                .output()
                .await?;
            if !out.status.success() {
                // Keep stderr: classification (rate-limit vs outdated) depends
                // on it. Without this every failure looked "outdated" and the
                // UI offered an update that could never help.
                let stderr = String::from_utf8_lossy(&out.stderr);
                let tail: Vec<&str> = stderr.lines().rev().take(6).collect();
                let tail: Vec<&str> = tail.into_iter().rev().collect();
                let tail = tail.join("\n").trim().to_string();
                if tail.is_empty() {
                    anyhow::bail!("yt-dlp probe failed");
                } else {
                    anyhow::bail!("yt-dlp probe failed: {tail}");
                }
            }
            let url = String::from_utf8(out.stdout)?
                .lines()
                .next()
                .unwrap_or("")
                .trim()
                .to_string();
            anyhow::ensure!(!url.is_empty(), "yt-dlp probe returned empty url");
            Ok(url)
        }
        #[cfg(feature = "songnestpy")]
        Backend::SongnestPy(ex) => {
            let st = ex
                .resolve("jNQXAC9IVRw")
                .await
                .map_err(|e| anyhow::anyhow!("{e}"))?;
            anyhow::ensure!(!st.url.is_empty(), "songnestpy probe returned empty url");
            Ok(st.url)
        }
    }
}

async fn health_check(s: &AppState) {
    // fast path: no runtime at all and none configured (yt-dlp only —
    // songnestpy runs yt-dlp on-device and needs no JS runtime)
    let runtimes_empty = matches!(s.backend, Backend::YtDlp)
        && s.downloader
            .read(|d| d.runtimes.iter().all(|r| !r.supported));
    let probe = tokio::time::timeout(Duration::from_secs(60), probe_fetch(s)).await;
    let (health, err) = match probe {
        Err(_) => (Health::Offline, "probe timed out (offline?)".to_string()),
        Ok(Err(e)) => {
            let msg = e.to_string();
            if msg.contains("no yt-dlp binary") {
                (Health::Outdated, msg)
            } else if youtube_blocked(&msg) {
                (Health::RateLimited, msg)
            } else if matches!(s.backend, Backend::YtDlp) {
                (classify_failure(&msg, false), msg)
            } else {
                (Health::Offline, msg)
            }
        }
        Ok(Ok(_)) => (Health::Ok, String::new()),
    };
    // no supported runtime + failing probe that smells like it -> that state
    let health = if runtimes_empty && health != Health::Ok {
        Health::JsRuntimeMissing
    } else {
        health
    };
    {
        let mut d = s.downloader.inner.write().unwrap();
        d.health = health;
        d.last_error = err;
    }
    if health == Health::Outdated {
        let outcome = run_update(s).await;
        let failed = !outcome.starts_with("updated")
            && !outcome.starts_with("already on")
            && !outcome.starts_with("offline");
        // exactly one re-check after the attempt
        health_check_once(s).await;
        if failed {
            // keep the update failure visible: the re-check above overwrote
            // last_error with the fresh probe error alone.
            let mut d = s.downloader.inner.write().unwrap();
            if d.last_error.is_empty() {
                d.last_error = outcome;
            } else {
                d.last_error = format!("{} (update: {})", d.last_error, outcome);
            }
        }
    }
}

/// Single health probe without update side effects (used for re-check).
async fn health_check_once(s: &AppState) {
    let probe = tokio::time::timeout(Duration::from_secs(60), probe_fetch(s)).await;
    let (health, err) = match probe {
        Err(_) => (Health::Offline, "probe timed out (offline?)".to_string()),
        Ok(Err(e)) => {
            let msg = e.to_string();
            if youtube_blocked(&msg) {
                (Health::RateLimited, msg)
            } else if matches!(s.backend, Backend::YtDlp) {
                (classify_failure(&msg, false), msg)
            } else {
                (Health::Offline, msg)
            }
        }
        Ok(Ok(_)) => (Health::Ok, String::new()),
    };
    let mut d = s.downloader.inner.write().unwrap();
    d.health = health;
    d.last_error = err;
}

async fn run_downloader_tasks(s: AppState) {
    // startup: check, then health
    // (self-update only makes sense for the yt-dlp binary backend)
    // Fresh device first: import cookies before the first probe so it
    // already runs authenticated. The old parallel order let the anonymous
    // probe lose the race and report rate_limited for 24h while a working
    // jar sat on disk.
    ensure_cookies(s.clone()).await;
    if matches!(s.backend, Backend::YtDlp) {
        update_cycle(&s).await;
    }
    health_check(&s).await;
    // 24h loop
    loop {
        tokio::time::sleep(Duration::from_secs(24 * 3600)).await;
        if matches!(s.backend, Backend::YtDlp) {
            update_cycle(&s).await;
        }
        health_check(&s).await;
    }
}

/// Port for the HTTP server. SONGNEST_PORT overrides the default 8787
/// (lets two backends run side by side for comparison).
pub fn port_from_env() -> u16 {
    std::env::var("SONGNEST_PORT")
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or(8787)
}

/// Run the full server: library DB, queue workers, downloader tasks, HTTP
/// routes. `data_dir` (library.db/music/cookies.txt/backend caches) becomes
/// the process cwd first — same as `serve --data-dir`. Callable from the
/// CLI or embedded (Tauri mobile runs this in-process on localhost).
pub async fn run(data_dir: Option<String>, backend: Backend, port: u16) -> anyhow::Result<()> {
    if let Some(dir) = data_dir {
        std::fs::create_dir_all(&dir)?;
        std::env::set_current_dir(&dir)?;
        eprintln!("songnest data dir: {dir}");
    }
    serve(backend, port).await
}

/// Bind the API port, retrying briefly while a previous process releases it.
/// An in-place Android update can overlap the old and new server, and the
/// old process may take a moment to die on slower phones.
async fn bind_api(port: u16) -> anyhow::Result<tokio::net::TcpListener> {
    let addr = format!("0.0.0.0:{port}");
    let mut wait = std::time::Duration::from_millis(100);
    let mut attempt = 0;
    loop {
        match tokio::net::TcpListener::bind(&addr).await {
            Ok(listener) => {
                // LAN binding so phones on the same WiFi can reach the API/QrReader
                // (localhost-only would refuse them). Loopback still works locally.
                eprintln!("songnest listening on {addr}");
                return Ok(listener);
            }
            Err(e) if attempt < 9 && e.kind() == std::io::ErrorKind::AddrInUse => {
                eprintln!(
                    "songnest: {addr} busy ({e}); retrying in {}ms",
                    wait.as_millis()
                );
                tokio::time::sleep(wait).await;
                wait = (wait * 2).min(std::time::Duration::from_secs(2));
                attempt += 1;
            }
            Err(e) => return Err(e.into()),
        }
    }
}

async fn serve(backend: Backend, port: u16) -> anyhow::Result<()> {
    // Reserve the port before the slower startup work: the WebView can start
    // fetching health before the downloader probe and workers are ready, and
    // a bound listener lets that request wait instead of failing outright.
    let listener = bind_api(port).await?;
    let conn = rusqlite::Connection::open("library.db")?;
    ensure_schema(&conn)?;
    let db: Db = Arc::new(Mutex::new(conn));
    let downloader = init_downloader().await;
    // cwd is the data dir here (run() chdirs first): backend caches land
    // next to library.db.
    eprintln!("songnest backend: {}", backend.name());
    let state = AppState {
        db,
        http: reqwest::Client::new(),
        backend,
        urls: Arc::new(Mutex::new(HashMap::new())),
        resolve_lock: Arc::new(tokio::sync::Mutex::new(())),
        dl_sem: Arc::new(tokio::sync::Semaphore::new(2)),
        yt_cooldown_until: Arc::new(Mutex::new(None)),
        last_media: Arc::new(tokio::sync::Mutex::new(None)),
        downloader,
    };
    // two queue workers = max 2 concurrent downloads, ever
    tokio::spawn(download_worker(state.clone()));
    tokio::spawn(download_worker(state.clone()));
    // scratch dirs from killed jobs must not accumulate (or confuse a
    // future /stream into serving a half-written file)
    clean_stale_tmp_dirs();
    // cookies.txt (when pushed to the data dir) flips yt-dlp to
    // authenticated requests — log it so logcat shows the mode.
    #[cfg(feature = "songnestpy")]
    if let Backend::SongnestPy(ex) = &state.backend {
        if ex.is_logged_in() {
            eprintln!("songnest: cookies.txt active, yt-dlp runs authenticated");
        }
    }
    // downloader updater loop + health checks are spawned by run_downloader_tasks()
    tokio::spawn(run_downloader_tasks(state.clone()));
    let app = Router::new()
        .route("/", get(index))
        .route("/track/:id", get(track))
        .route("/stream/:id", get(stream))
        .route("/cover/:id", get(cover))
        .route("/player/:id", get(player))
        .route("/s/:id", get(stream_player))
        .route("/d", get(dplayer))
        .route("/dplay", get(dplay))
        .route("/queue", get(queue_page))
        .route("/api/enqueue", post(enqueue))
        .route("/api/downloads", get(downloads_list))
        .route("/api/health", get(health))
        .route("/api/downloader", get(api_downloader))
        .route("/api/downloader/update", post(api_downloader_update))
        .route("/api/downloader/recheck", post(api_downloader_recheck))
        .route("/api/downloader/runtime", post(api_downloader_runtime))
        .route("/api/suggest", get(api_suggest))
        .route("/api/trending-playlists", get(api_trending_playlists))
        .route("/api/trending-albums", get(api_trending_albums))
        .route("/api/enqueue-album/:id", post(api_enqueue_album))
        .route("/api/deezer-playlist/:id", get(api_deezer_playlist))
        .route("/api/likes", get(api_likes))
        .route("/api/like", post(api_like).delete(api_unlike))
        .route("/api/playlists", get(api_playlists).post(api_playlist_create))
        .route(
            "/api/playlists/:id",
            get(api_playlist_get)
                .patch(api_playlist_rename)
                .delete(api_playlist_delete),
        )
        .route(
            "/api/playlists/:id/tracks",
            post(api_playlist_add_track).delete(api_playlist_remove_track),
        )
        .route("/api/track/:id", delete(api_delete_track))
        .route("/api/auth/device", post(api_auth_device))
        .route("/api/auth/status", get(api_auth_status))
        .route("/api/auth/logout", post(api_auth_logout))
        .route(
            "/api/cookies",
            get(api_cookies_status).post(api_cookies_install),
        )
        .route("/api/cookies/import", post(api_cookies_import))
        .route("/api/library", get(api_library))
        .route("/api/library/refresh-artists", post(api_refresh_artists))
        .route("/api/search", get(api_search))
        .route("/api/search-albums", get(api_search_albums))
        .route("/api/album-tracks/:id", get(api_album_tracks))
        .route("/api/autocomplete", get(api_autocomplete))
        .route("/api/resolve", get(api_resolve))
        .route("/api/lyrics", get(api_lyrics))
        .route("/api/lyrics/offset", post(api_lyrics_offset))
        .layer(CorsLayer::very_permissive())
        .with_state(state);
    axum::serve(listener, app).await?;
    Ok(())
}

fn esc(s: &str) -> String {
    s.replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('"', "&quot;")
}

async fn index(State(s): State<AppState>) -> impl IntoResponse {
    let rows: Vec<(i64, String, String, String, String)> = s
        .db
        .lock()
        .unwrap()
        .prepare(
            "SELECT id, title, artist, video_id, COALESCE(cover_url,'') FROM tracks ORDER BY id",
        )
        .map(|mut st| {
            st.query_map([], |r| {
                Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?))
            })
            .unwrap()
            .filter_map(|r| r.ok())
            .collect()
        })
        .unwrap_or_default();
    let mut items = String::new();
    for (id, title, artist, _vid, cover) in &rows {
        // Deezer cover only: embedded art first, stored Deezer CDN url as fallback
        let fallback = if cover.is_empty() {
            "this.style.display='none'".to_string()
        } else {
            format!("this.src='{}'", esc(cover))
        };
        items.push_str(&format!(
            "<li><img src=\"/cover/{id}\" width=\"64\" height=\"64\" style=\"vertical-align:middle\" \
             onerror=\"{fallback}\"> \
             <a href=\"/player/{id}\">{artist} - {title}</a></li>",
            id = id,
            fallback = fallback,
            artist = esc(artist),
            title = esc(title),
        ));
    }
    if items.is_empty() {
        items = "<li>(empty library)</li>".to_string();
    }
    axum::response::Html(format!(
        "<h1>songnest</h1>\
         <form action=\"/d\"><input name=\"q\" placeholder=\"artist title\" size=\"30\"><button>stream from Deezer</button></form>\
         <ul>{items}</ul>\
         <p>Undownloaded test: <a href=\"/s/jNQXAC9IVRw\">/s/jNQXAC9IVRw</a> (19s, remote proxy)</p>"
    ))
}

async fn player(State(s): State<AppState>, Path(id): Path<i64>) -> impl IntoResponse {
    let row: Option<(String, String, String, String, String)> = s
        .db
        .lock()
        .unwrap()
        .query_row(
            "SELECT title, artist, album, video_id, COALESCE(cover_url,'') FROM tracks WHERE id = ?1",
            [id],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?)),
        )
        .ok();
    let Some((title, artist, album, vid, cover)) = row else {
        return StatusCode::NOT_FOUND.into_response();
    };
    // Deezer cover only: embedded art first, stored Deezer CDN url as fallback
    let fallback = if cover.is_empty() {
        "this.style.display='none'".to_string()
    } else {
        format!("this.src='{}'", esc(&cover))
    };
    axum::response::Html(format!(
        r#"\
<h1>{artist} - {title}</h1>
<p>{album} (db id {id}, yt {vid})</p>
<img src="/cover/{id}" width="300" onerror="{fallback}">
<br><br>
<audio controls preload="metadata" src="/track/{id}" style="width:300px"></audio>
<br>
<button onclick="document.querySelector('audio').currentTime=0">seek 0%</button>
<button onclick="let a=document.querySelector('audio');a.currentTime=a.duration*0.5">seek 50%</button>
<button onclick="let a=document.querySelector('audio');a.currentTime=Math.max(0,a.duration-5)">seek end-5s</button>
<pre id="log"></pre>
<script>
const a=document.querySelector('audio'),l=document.getElementById('log');
for(const e of ['seeking','seeked','timeupdate','loadedmetadata','error'])
  a.addEventListener(e,()=>l.textContent+=e+' t='+a.currentTime.toFixed(1)+'/'+(isNaN(a.duration)?'?':a.duration.toFixed(1))+'\n');
</script>
<p><a href="/">back</a></p>"#,
        artist = esc(&artist),
        title = esc(&title),
        album = esc(&album),
        vid = esc(&vid),
        id = id,
        fallback = fallback,
    ))
    .into_response()
}

/// Best-effort Deezer cover for a bare YouTube id: yt title -> Deezer search.
/// Returns None when the video has no Deezer match (e.g. non-music videos).
async fn deezer_cover_for_youtube(s: &AppState, video_id: &str) -> Option<String> {
    let YtDlpCall { mut cmd, _guard } = ytdlp_command(&s.downloader).ok()?;
    let out = cmd
        .args(cookie_args())
        .args([
            "--get-title",
            "--no-playlist",
            &format!("https://youtube.com/watch?v={video_id}"),
        ])
        .output()
        .await
        .ok()?;
    if !out.status.success() {
        return None;
    }
    let title = String::from_utf8(out.stdout)
        .ok()?
        .lines()
        .next()
        .unwrap_or("")
        .trim()
        .to_string();
    if title.is_empty() {
        return None;
    }
    let res: DzSearch = s
        .http
        .get("https://api.deezer.com/search")
        .query(&[("q", &title)])
        .send()
        .await
        .ok()?
        .json()
        .await
        .ok()?;
    Some(res.data.first()?.album.cover_big.clone())
}

async fn stream_player(State(s): State<AppState>, Path(id): Path<String>) -> impl IntoResponse {
    let vid = esc(&id);
    // 1. song metadata first: exact Deezer cover stored at download time
    let db_cover: Option<String> =
        s.db.lock()
            .unwrap()
            .query_row(
                "SELECT cover_url FROM tracks WHERE video_id = ?1",
                [&id],
                |r| r.get(0),
            )
            .ok()
            .flatten();
    // 2. fallback: YouTube title -> Deezer search
    let cover = match db_cover.filter(|c| !c.is_empty()) {
        Some(c) => Some(c),
        None => deezer_cover_for_youtube(&s, &id).await,
    };
    let img = match cover {
        Some(url) => format!("<img src=\"{}\" width=\"300\">", esc(&url)),
        None => "<div style=\"width:300px;height:300px;background:#222;color:#fff;display:flex;align-items:center;justify-content:center\">no Deezer cover</div>".to_string(),
    };
    axum::response::Html(format!(
        r#"\
<h1>stream {vid}</h1>
{img}
<br><br>
<audio controls preload="metadata" src="/stream/{vid}" style="width:300px"></audio>
<br>
<button onclick="document.querySelector('audio').currentTime=0">seek 0%</button>
<button onclick="let a=document.querySelector('audio');a.currentTime=(a.duration||10)*0.5">seek 50%</button>
<pre id="log"></pre>
<script>
const a=document.querySelector('audio'),l=document.getElementById('log');
for(const e of ['seeking','seeked','timeupdate','loadedmetadata','error'])
  a.addEventListener(e,()=>l.textContent+=e+' t='+a.currentTime.toFixed(1)+'/'+(isNaN(a.duration)?'?':a.duration.toFixed(1))+'\n');
</script>"#,
        vid = vid,
        img = img,
    ))
}

/// Deezer-first search: same-name songs need a human pick, so list the
/// top candidates with their exact metadata instead of auto-playing #1.
async fn dplayer(
    State(s): State<AppState>,
    Query(q): Query<HashMap<String, String>>,
) -> impl IntoResponse {
    let query = q.get("q").cloned().unwrap_or_default();
    if query.trim().is_empty() {
        return axum::response::Html(
            "<form action=\"/d\"><input name=\"q\" placeholder=\"artist title\" size=\"30\"><button>stream from Deezer</button></form>"
                .to_string(),
        )
        .into_response();
    }
    let Ok(resp) = s
        .http
        .get("https://api.deezer.com/search")
        .query(&[("q", &query)])
        .send()
        .await
    else {
        return StatusCode::BAD_GATEWAY.into_response();
    };
    let Ok(res): Result<DzSearch, _> = resp.json().await else {
        return StatusCode::BAD_GATEWAY.into_response();
    };
    if res.data.is_empty() {
        return StatusCode::NOT_FOUND.into_response();
    }
    let mut items = String::new();
    for t in res.data.iter().take(5) {
        items.push_str(&format!(
            "<li><img src=\"{cover}\" width=\"64\" height=\"64\" style=\"vertical-align:middle\"> \
             <a href=\"/dplay?dz={id}\">{artist} - {title}</a> \
             <small>{album} ({dur}s)</small></li>",
            id = t.id,
            cover = esc(&t.album.cover_big),
            artist = esc(&t.artist.name),
            title = esc(&t.title),
            album = esc(&t.album.title),
            dur = t.duration,
        ));
    }
    axum::response::Html(format!(
        "<h1>pick the song for \"{q}\"</h1><ul>{items}</ul><p><a href=\"/\">back</a></p>",
        q = esc(&query),
        items = items,
    ))
    .into_response()
}

/// Play one exact Deezer track: its metadata + cover, YouTube audio
/// matched with artist-aware scoring. Nothing is downloaded or stored.
async fn dplay(
    State(s): State<AppState>,
    Query(q): Query<HashMap<String, String>>,
) -> impl IntoResponse {
    let dzid: u64 = match q.get("dz").and_then(|v| v.parse().ok()) {
        Some(id) => id,
        None => return StatusCode::BAD_REQUEST.into_response(),
    };
    let Ok(resp) = s
        .http
        .get(format!("https://api.deezer.com/track/{dzid}"))
        .send()
        .await
    else {
        return StatusCode::BAD_GATEWAY.into_response();
    };
    let Ok(t): Result<DzTrack, _> = resp.json().await else {
        return StatusCode::BAD_GATEWAY.into_response();
    };
    // Cached match first (`?fresh=1` forces a new YouTube search).
    // Cooling down -> preview with a cooldown note, no burnt calls.
    // No match (or YouTube unreachable) -> 30s preview fallback.
    let fresh = q.get("fresh").map(|v| v == "1").unwrap_or(false);
    let cooling = cooled_down(&s);
    let vid: Option<String> = if cooling.is_some() {
        None
    } else {
        youtube_match(&s.downloader, &s.backend, &s.db, &t, fresh)
            .await
            .map(|(v, _)| v)
    };
    let (audio_src, note) = match (vid, cooling) {
        (Some(v), _) => (
            format!("/stream/{v}"),
            "Deezer match, not downloaded".to_string(),
        ),
        (None, Some(secs)) => (
            t.preview.clone(),
            format!("YouTube cooling down ({secs}s) — 30s preview meanwhile"),
        ),
        (None, None) => (
            t.preview.clone(),
            "30-second preview — full track not found on YouTube".to_string(),
        ),
    };
    if audio_src.is_empty() {
        return StatusCode::NOT_FOUND.into_response();
    }
    axum::response::Html(format!(
        r#"\
<h1>{artist} - {title}</h1>
<p>{album} ({note})</p>
<img src="{cover}" width="300">
<br><br>
<audio controls preload="metadata" src="{audio_src}" style="width:300px"></audio>
<br>
<button onclick="document.querySelector('audio').currentTime=0">seek 0%</button>
<button onclick="let a=document.querySelector('audio');a.currentTime=(a.duration||10)*0.5">seek 50%</button>
<pre id="log"></pre>
<script>
const a=document.querySelector('audio'),l=document.getElementById('log');
for(const e of ['seeking','seeked','timeupdate','loadedmetadata','error'])
  a.addEventListener(e,()=>l.textContent+=e+' t='+a.currentTime.toFixed(1)+'/'+(isNaN(a.duration)?'?':a.duration.toFixed(1))+'\n');
</script>
<p><a href="/">back</a></p>"#,
        artist = esc(&t.artist.name),
        title = esc(&t.title),
        album = esc(&t.album.title),
        cover = esc(&t.album.cover_big),
        audio_src = esc(&audio_src),
        note = esc(&note),
    ))
    .into_response()
}

async fn cover(State(s): State<AppState>, Path(id): Path<i64>) -> impl IntoResponse {
    let path: Option<String> =
        s.db.lock()
            .unwrap()
            .query_row("SELECT path FROM tracks WHERE id = ?1", [id], |r| r.get(0))
            .ok();
    let Some(path) = path else {
        return StatusCode::NOT_FOUND.into_response();
    };
    let data = tokio::task::spawn_blocking(move || {
        let f = Probe::open(&path).ok()?.read().ok()?;
        let tag = f.primary_tag()?;
        let pic = tag.pictures().first()?;
        let mime = match pic.mime_type() {
            Some(MimeType::Jpeg) | None => "image/jpeg",
            Some(MimeType::Png) => "image/png",
            Some(MimeType::Gif) => "image/gif",
            Some(MimeType::Bmp) => "image/bmp",
            _ => "image/jpeg",
        };
        Some((mime.to_string(), pic.data().to_vec()))
    })
    .await
    .ok()
    .flatten();
    let Some((mime, bytes)) = data else {
        return StatusCode::NOT_FOUND.into_response();
    };
    ([(header::CONTENT_TYPE, mime)], bytes).into_response()
}

use axum::http::{StatusCode, header};
use axum::response::Response;
use std::collections::HashMap;
use std::time::{Duration, Instant};

/// File extension for a resolved audio mime. yt-dlp always yields m4a
/// (transcoded); SongnestPy yields m4a (AAC) or webm (opus) depending on
/// what the client offers.
#[cfg(feature = "songnestpy")]
fn audio_ext(mime: &str) -> &'static str {
    if mime.contains("mp4") { "m4a" } else { "webm" }
}

/// Resolved stream: playable URL + mime. yt-dlp prints a `-g` URL (always
/// m4a); SongnestPy resolves on-device (m4a or opus/webm, no transcode).
struct FetchedStream {
    url: String,
    mime: String,
}

async fn fetch_stream(s: &AppState, id: &str) -> anyhow::Result<FetchedStream> {
    trace(
        "resolve",
        format!("id={id} yt-dlp -g start (backend={})", s.backend.name()),
    );
    match &s.backend {
        Backend::YtDlp => {
            let YtDlpCall { mut cmd, _guard } = ytdlp_command(&s.downloader)?;
            let out = cmd
                .args(cookie_args())
                .args([
                    "-f",
                    "ba[ext=m4a]/ba",
                    "-g",
                    &format!("https://youtube.com/watch?v={id}"),
                ])
                .output()
                .await?;
            anyhow::ensure!(out.status.success(), "yt-dlp failed");
            let url = String::from_utf8(out.stdout)?
                .lines()
                .next()
                .unwrap_or("")
                .trim()
                .to_string();
            anyhow::ensure!(!url.is_empty(), "yt-dlp returned empty url");
            Ok(FetchedStream {
                url,
                mime: "audio/mp4".to_string(),
            })
        }
        #[cfg(feature = "songnestpy")]
        Backend::SongnestPy(ex) => {
            // yt-dlp on device can spend minutes trying player clients when
            // YouTube is unhappy; cap it so a job fails instead of hanging.
            let st = tokio::time::timeout(Duration::from_secs(90), ex.resolve(id))
                .await
                .map_err(|_| anyhow::anyhow!("songnestpy resolve timed out"))?
                .map_err(|e| anyhow::anyhow!("{e}"))?;
            anyhow::ensure!(!st.url.is_empty(), "songnestpy returned empty url");
            Ok(FetchedStream {
                url: st.url,
                mime: st.mime,
            })
        }
    }
}

async fn resolve_url(s: &AppState, id: &str, fresh: bool) -> anyhow::Result<String> {
    let cached = |s: &AppState| {
        s.urls
            .lock()
            .unwrap()
            .get(id)
            .filter(|(_, _, at)| at.elapsed() < Duration::from_secs(3600))
            .map(|(u, _, _)| u.clone())
    };
    if !fresh {
        if let Some(u) = cached(s) {
            trace("resolve", format!("id={id} url-cache hit"));
            return Ok(u);
        }
    }
    // cooling down: don't burn calls, fail fast (stream() -> 502)
    if cooled_down(s).is_some() {
        trace("resolve", format!("id={id} refused: cooling down"));
        anyhow::bail!("youtube cooling down");
    }
    trace("resolve", format!("id={id} waiting for resolve lock"));
    let _guard = s.resolve_lock.lock().await; // one resolver at a time
    trace("resolve", format!("id={id} resolve lock acquired"));
    if let Some(u) = cached(s) {
        return Ok(u); // someone else may have finished while we waited
    }

    trace("resolve", format!("id={id} fetch start"));
    let FetchedStream { url, mime } = fetch_stream(s, id).await?;
    trace("resolve", format!("id={id} fetch done, caching url"));
    s.urls
        .lock()
        .unwrap()
        .insert(id.to_string(), (url.clone(), mime, Instant::now()));
    Ok(url)
}

/// Mime of the cached resolve, if any (set by resolve_url).
#[cfg(feature = "songnestpy")]
fn cached_mime(s: &AppState, id: &str) -> Option<String> {
    s.urls.lock().unwrap().get(id).map(|(_, m, _)| m.clone())
}

async fn stream(State(s): State<AppState>, Path(id): Path<String>, req: Request<Body>) -> Response {
    trace("stream", format!("id={id} request"));
    // downloaded file first (extension depends on backend mime), else proxy
    for ext in ["m4a", "webm"] {
        let local = format!("music/{id}.{ext}");
        if std::path::Path::new(&local).exists() {
            trace("stream", format!("id={id} serving local file"));
            return ServeFile::new(local)
                .oneshot(req)
                .await
                .unwrap()
                .map(Body::new);
        }
    }
    let Ok(url) = resolve_url(&s, &id, false).await else {
        trace("stream", format!("id={id} resolve failed -> 502"));
        return StatusCode::BAD_GATEWAY.into_response();
    };
    let range = req
        .headers()
        .get(header::RANGE)
        .and_then(|v| v.to_str().ok())
        .map(|v| v.to_string());
    let mut up = match paced_media_get(&s, &url, range.clone()).await {
        Ok(up) => {
            trace(
                "stream",
                format!("id={id} first byte (upstream {})", up.status()),
            );
            up
        }
        Err(_) => {
            trace("stream", format!("id={id} upstream fetch failed -> 502"));
            return StatusCode::BAD_GATEWAY.into_response();
        }
    };
    // YouTube 403s dead/flagged media URLs: drop the cached URL, resolve
    // once more, retry once. (Per-URL issue — not a global cooldown.)
    if up.status() == StatusCode::FORBIDDEN {
        s.urls.lock().unwrap().remove(&id);
        if let Ok(fresh_url) = resolve_url(&s, &id, true).await {
            if let Ok(retry) = paced_media_get(&s, &fresh_url, range).await {
                up = retry;
            }
        }
    }

    let mut out = Response::builder().status(up.status());
    for h in [
        header::CONTENT_TYPE,
        header::CONTENT_LENGTH,
        header::CONTENT_RANGE,
        header::ACCEPT_RANGES,
    ] {
        if let Some(v) = up.headers().get(&h) {
            out = out.header(&h, v);
        }
    }
    out.body(Body::from_stream(up.bytes_stream())).unwrap()
}

/// Single-shot CLI download: Deezer search -> cached YouTube match ->
/// yt-dlp download -> cover -> tag -> library insert. Always yt-dlp (dev
/// tool); serve honors the backend flag instead.
pub async fn single_shot(query: &str) -> anyhow::Result<()> {
    let res: DzSearch = reqwest::Client::new()
        .get("https://api.deezer.com/search")
        .query(&[("q", &query)])
        .send()
        .await?
        .json()
        .await?;
    let t = res.data.first().expect("no results");
    println!(
        "{} - {} [{}] ({}s)",
        t.artist.name, t.title, t.album.title, t.duration
    );
    // same-name transparency: show what else Deezer found
    for other in res.data.iter().skip(1).take(3) {
        println!(
            "  also: {} - {} [{}] ({}s)",
            other.artist.name, other.title, other.album.title, other.duration
        );
    }

    let conn = rusqlite::Connection::open("library.db")?;
    ensure_schema(&conn)?;
    let db: Db = Arc::new(Mutex::new(conn));
    let dl = init_downloader().await;

    // cached Deezer->YouTube match: each song is searched once
    let Some((best_id, best_score)) = youtube_match(&dl, &Backend::YtDlp, &db, t, false).await
    else {
        // yt-dlp exits 0 with entries:[] when YouTube throttles search
        anyhow::bail!(
            "YouTube search returned no candidates (throttled?) — retry later or add cookies.txt"
        );
    };
    println!("best: https://youtube.com/watch?v={best_id} (score {best_score})");

    std::fs::create_dir_all("music")?;
    let path = download(&dl, &best_id, "music")?;

    let cover = reqwest::get(&t.album.cover_big).await?.bytes().await?;
    tag_file(&path, t, &cover)?;

    let album_id = t.album.id as i64;
    let album_tracks = album_track_count(&reqwest::Client::new(), t.album.id).await;
    db.lock().unwrap().execute(
        "INSERT INTO tracks (title, artist, album, duration, video_id, path, cover_url, deezer_id, album_id, album_tracks)
         VALUES (?1,?2,?3,?4,?5,?6,?7,?8,?9,?10)
         ON CONFLICT(video_id) DO UPDATE SET
           title=excluded.title, artist=excluded.artist, album=excluded.album,
           duration=excluded.duration, path=excluded.path,
           cover_url=excluded.cover_url, deezer_id=excluded.deezer_id,
           album_id=excluded.album_id, album_tracks=excluded.album_tracks",
        (
            &t.title,
            &t.artist.name,
            &t.album.title,
            t.duration,
            &best_id,
            &path,
            &t.album.cover_big,
            t.id as i64,
            album_id,
            album_tracks,
        ),
    )?;

    Ok(())
}

#[cfg(test)]
mod downloader_tests {
    use super::*;
    use std::cmp::Ordering;

    #[test]
    fn date_versions_compare_numerically() {
        assert_eq!(
            cmp_date_version("2025.01.26", "2025.01.26"),
            Ordering::Equal
        );
        assert_eq!(
            cmp_date_version("2026.08.19", "2025.01.26"),
            Ordering::Greater
        );
        assert_eq!(cmp_date_version("2025.01.9", "2025.01.26"), Ordering::Less);
        assert_eq!(
            cmp_date_version("2026.08.19", "2026.08.19.1"),
            Ordering::Less
        );
    }

    #[test]
    fn version_triples_parse() {
        assert_eq!(parse_triple("deno 2.9.6 (stable)"), Some((2, 9, 6)));
        assert_eq!(parse_triple("v26.8.2"), Some((26, 8, 2)));
        assert_eq!(parse_triple("1.3.14"), Some((1, 3, 14)));
        assert_eq!(parse_triple("nope"), None);
        assert_eq!(parse_qjs_date("QuickJS v2025-04-26"), Some((2025, 4, 26)));
        assert_eq!(parse_qjs_date("qjs 1.0"), None);
    }

    #[test]
    fn runtime_support_decisions() {
        assert_eq!(classify_runtime("deno", "deno 2.9.6").1, true);
        assert_eq!(classify_runtime("deno", "deno 2.2.0").1, false);
        assert_eq!(classify_runtime("node", "v26.8.2").1, true);
        assert_eq!(classify_runtime("node", "v20.0.0").1, false);
        assert_eq!(classify_runtime("bun", "1.3.0").1, true);
        assert_eq!(classify_runtime("bun", "1.4.0").1, false); // past wiki max
        assert_eq!(classify_runtime("bun", "1.2.0").1, false); // below wiki min
        assert_eq!(classify_runtime("qjs", "QuickJS v2025-04-26").1, true);
        assert_eq!(classify_runtime("qjs", "QuickJS v2020-01-01").1, false);
    }

    #[test]
    fn runtime_pick_order_and_setting() {
        let mk = |name: &str, supported: bool| RuntimeInfo {
            name: name.to_string(),
            version: "x".to_string(),
            supported,
            path: name.to_string(),
        };
        let all = vec![
            mk("bun", true),
            mk("quickjs", true),
            mk("node", true),
            mk("deno", true),
        ];
        // auto follows wiki order regardless of probe order
        assert_eq!(
            pick_runtime(&all, "auto", None).map(|v| v.0),
            Some("deno".to_string())
        );
        let no_deno: Vec<RuntimeInfo> = all.into_iter().filter(|r| r.name != "deno").collect();
        assert_eq!(
            pick_runtime(&no_deno, "auto", None).map(|v| v.0),
            Some("node".to_string())
        );
        // explicit setting respected, unsupported explicit choice = None
        assert!(pick_runtime(&no_deno, "deno", None).is_none());
        let only_bun = vec![mk("bun", true)];
        assert_eq!(
            pick_runtime(&only_bun, "bun", None).map(|v| v.0),
            Some("bun".to_string())
        );
        // unsupported runtimes never picked
        let old = vec![mk("deno", false)];
        assert!(pick_runtime(&old, "auto", None).is_none());
    }

    #[test]
    fn checksum_match_mismatch_missing() {
        let data = b"fake-binary-bytes";
        let good = {
            use sha2::{Digest, Sha256};
            let mut h = Sha256::new();
            h.update(data);
            hex::encode(h.finalize())
        };
        let sums = format!("{good}  yt-dlp_linux\ndeadbeef  other\n");
        assert!(verify_checksum(data, &sums, "yt-dlp_linux").is_ok());
        assert!(verify_checksum(b"tampered", &sums, "yt-dlp_linux").is_err());
        assert!(verify_checksum(data, &sums, "yt-dlp.exe").is_err());
        assert!(verify_checksum(data, "", "yt-dlp_linux").is_err());
    }

    #[test]
    fn swap_rejects_bad_binary_and_keeps_old() {
        let dir = std::env::temp_dir().join(format!("songnest-test-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let dest = dir.join("yt-dlp");
        let tmp = dir.join("yt-dlp.new");
        std::fs::write(&dest, b"old-good").unwrap();
        std::fs::write(&tmp, b"new-bad").unwrap();
        let bad_probe = |_: &std::path::Path| false;
        assert!(swap_binary(&tmp, &dest, &bad_probe).is_err());
        // tmp discarded, live copy untouched
        assert_eq!(std::fs::read(&dest).unwrap(), b"old-good");
        assert!(!tmp.exists());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn swap_installs_and_rolls_back() {
        let dir = std::env::temp_dir().join(format!("songnest-test2-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let dest = dir.join("yt-dlp");
        // fresh install (no previous copy)
        let tmp = dir.join("yt-dlp.new");
        std::fs::write(&tmp, b"v2").unwrap();
        let good_probe = |_: &std::path::Path| true;
        assert!(swap_binary(&tmp, &dest, &good_probe).is_ok());
        assert_eq!(std::fs::read(&dest).unwrap(), b"v2");
        // post-install probe fails -> previous copy restored
        let tmp2 = dir.join("yt-dlp.new");
        std::fs::write(&tmp2, b"v3").unwrap();
        let flaky = {
            let n = std::cell::Cell::new(0);
            move |_: &std::path::Path| {
                n.set(n.get() + 1);
                n.get() > 1 // tmp passes, dest fails
            }
        };
        assert!(swap_binary(&tmp2, &dest, &flaky).is_err());
        assert_eq!(std::fs::read(&dest).unwrap(), b"v2");
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn guard_always_releases() {
        let dl = DownloaderState::default();
        assert_eq!(dl.read(|d| d.active), 0);
        {
            let _g1 = dl.hold();
            assert_eq!(dl.read(|d| d.active), 1);
            {
                let _g2 = dl.hold();
                assert_eq!(dl.read(|d| d.active), 2);
            }
            assert_eq!(dl.read(|d| d.active), 1);
        }
        assert_eq!(dl.read(|d| d.active), 0);
    }

    fn dz_track(artist: &str, title: &str, duration: u32) -> DzTrack {
        DzTrack {
            id: 1,
            title: title.to_string(),
            duration,
            artist: DzArtist {
                name: artist.to_string(),
            },
            album: DzAlbum {
                id: 1,
                title: "Album".to_string(),
                cover_big: String::new(),
            },
            preview: String::new(),
            contributors: vec![],
            title_short: String::new(),
            title_version: String::new(),
        }
    }

    #[test]
    fn right_song_beats_same_artist_wrong_song() {
        let t = dz_track("Fola", "Treat U Right", 180);
        let good = YtEntry {
            id: "a".to_string(),
            title: "Fola - Treat U Right (Official Audio)".to_string(),
            duration: Some(182.0),
            channel: Some("Fola - Topic".to_string()),
        };
        let wrong = YtEntry {
            id: "b".to_string(),
            title: "Fola - Alone (Official Audio)".to_string(),
            duration: Some(178.0),
            channel: Some("Fola - Topic".to_string()),
        };
        assert!(score(&good, &t) > score(&wrong, &t));
        assert!(is_confident(&good, &t, score(&good, &t)));
        assert!(!is_confident(&wrong, &t, score(&wrong, &t)));
    }

    #[test]
    fn title_coverage_gates_wrong_titles() {
        let t = dz_track("Fola", "Treat U Right", 180);
        assert!(title_coverage("Fola - Treat U Right", &t) >= 0.5);
        assert!(title_coverage("Fola - Alone", &t) < 0.5);
    }

    #[test]
    fn remix_beats_original_and_original_is_rejected() {
        // Deezer names the remix; title_short drops it — the plain
        // original must lose and fail the version gate.
        let mut t = dz_track("Ayo", "Something (Remix)", 200);
        t.title_short = "Something".to_string();
        let remix = YtEntry {
            id: "r".to_string(),
            title: "Ayo - Something (Remix)".to_string(),
            duration: Some(200.0),
            channel: Some("Ayo - Topic".to_string()),
        };
        let original = YtEntry {
            id: "o".to_string(),
            title: "Ayo - Something (Official Audio)".to_string(),
            duration: Some(180.0),
            channel: Some("Ayo - Topic".to_string()),
        };
        assert!(score(&remix, &t) > score(&original, &t));
        assert!(is_confident(&remix, &t, score(&remix, &t)));
        assert!(!is_confident(&original, &t, score(&original, &t)));
    }

    #[test]
    fn separate_deezer_title_version_requires_and_searches_for_remix() {
        let mut t = dz_track("Ayo", "Something", 200);
        t.title_short = "Something".to_string();
        t.title_version = "(Remix)".to_string();
        let remix = YtEntry {
            id: "r".to_string(),
            title: "Ayo - Something (Remix)".to_string(),
            duration: Some(200.0),
            channel: Some("Ayo - Topic".to_string()),
        };
        let original = YtEntry {
            id: "o".to_string(),
            title: "Ayo - Something (Official Audio)".to_string(),
            duration: Some(180.0),
            channel: Some("Ayo - Topic".to_string()),
        };

        assert!(search_queries(&t)[0].contains("Something (Remix)"));
        assert!(deezer_versions(&t).contains(&"remix"));
        assert!(is_confident(&remix, &t, score(&remix, &t)));
        assert!(!is_confident(&original, &t, score(&original, &t)));
    }

    #[test]
    fn studio_track_still_prefers_studio_over_live() {
        // The version penalty is one-directional: an untagged Deezer
        // track must keep rejecting live/bootleg uploads as before.
        let t = dz_track("Ayo", "Something", 200);
        let studio = YtEntry {
            id: "s".to_string(),
            title: "Ayo - Something (Official Audio)".to_string(),
            duration: Some(202.0),
            channel: Some("Ayo - Topic".to_string()),
        };
        let live = YtEntry {
            id: "l".to_string(),
            title: "Ayo - Something (Live)".to_string(),
            duration: Some(200.0),
            channel: Some("Ayo - Topic".to_string()),
        };
        assert!(score(&studio, &t) > score(&live, &t));
        assert!(is_confident(&studio, &t, score(&studio, &t)));
        // ...and now the veto makes the certainty explicit: the live cut
        // is never the plain studio recording, however well it scores.
        assert!(variant_suspect(&live.title, &t));
        assert!(is_confident(&live, &t, score(&live, &t)));
    }

    #[test]
    fn undemanded_rerecordings_are_vetoed() {
        // Regression: "One Dance" resolved to the SNL performance, "Love To
        // Lose" to the acoustic cut, "Beauty And A Beat" to a Spanish
        // re-upload. All of them pass coverage/duration/artist checks and
        // used to win on score alone.
        let one_dance = dz_track("Drake", "One Dance", 174);
        for bad in [
            "Drake - One Dance (Live On SNL) ft. Wizkid, Kyla",
            "Sandro Cavazza, Georgia Ku - Love To Lose (Acoustic)",
            "Sing King - Beauty And A Beat (Karaoke Version)",
            "Ayo - Something (Cover)",
            "Ayo - Something (Nightcore)",
            "Ayo - Something (Traducción al Español)",
            "Ayo - Something (1 hour loop)",
            "Ayo - Something (The Circle° Sessions)",
        ] {
            assert!(variant_suspect(bad, &one_dance), "should veto: {bad}");
        }
        for good in [
            "Drake - One Dance (Official Audio)",
            "Drake - One Dance ft. Wizkid & Kyla",
            // "Alive" is not a live recording
            "Ayo - Alive (Official Audio)",
            // remastered is the same recording, just retagged
            "Ayo - Something - Remastered",
        ] {
            assert!(!variant_suspect(good, &one_dance), "must keep: {good}");
        }
    }

    #[test]
    fn demanded_version_still_wins_over_the_veto() {
        // A Deezer remix/live track wants exactly the tag that disqualifies
        // a studio track — the veto follows Deezer, it does not blanket-ban.
        let t = dz_track("Ayo", "Something (Remix)", 200);
        assert!(!variant_suspect("Ayo - Something (Remix)", &t));
        let live = dz_track("Ayo", "Something (Live)", 200);
        assert!(!variant_suspect("Ayo - Something (Live at Coachella)", &live));
        // ...but a remix upload can't pass off as the plain original
        assert!(variant_suspect("Ayo - Something (Remix)", &live));
    }

    #[test]
    fn album_single_versions_match_everything_else() {
        // "One Dance" exists as both an album and a single master; the
        // richer candidate must not be vetoed for naming the release.
        let t = dz_track("Drake", "One Dance", 174);
        for ok in [
            "Drake - One Dance (Official Audio)",
            "Drake - One Dance ft. Wizkid & Kyla",
            "One Dance (feat. WizKid & Kyla) - Drake (Official Audio)",
        ] {
            assert!(!variant_suspect(ok, &t));
        }
    }

    #[test]
    fn lyric_videos_are_not_the_studio_audio() {
        // Regression: "STAY" played the "Official Lyric Video", which is a
        // produced video release (different mix, drifting on-screen lyrics),
        // not the studio master. A lyric/video-letra upload must be vetoed
        // just like a live or cover cut.
        let t = dz_track("The Kid LAROI", "STAY", 140);
        assert!(variant_suspect(
            "The Kid LAROI, Justin Bieber - Stay (Official Lyric Video)",
            &t
        ));
        assert!(variant_suspect(
            "The Kid LAROI, Justin Bieber - Stay (Lyrics Video)",
            &t
        ));
        // genuine audio uploads stay
        assert!(!variant_suspect(
            "The Kid LAROI, Justin Bieber - Stay (Official Audio)",
            &t
        ));
        assert!(!variant_suspect("STAY", &t));
    }

    #[test]
    fn bare_title_upload_is_the_canonical_audio() {
        // Streams on an artist's own channel are titled "Artist - Title" or
        // just "Title" because they *are* the release; a qualified
        // "(Official Video)"-style upload is a user-facing video of it.
        let t = dz_track("The Kid LAROI", "STAY", 140);
        assert!(is_bare_title_upload("STAY", &t));
        assert!(is_bare_title_upload("The Kid LAROI - STAY", &t));
        assert!(is_bare_title_upload("STAY - The Kid LAROI", &t));
        for qualified in [
            "The Kid LAROI, Justin Bieber - Stay (Official Lyric Video)",
            "The Kid LAROI, Justin Bieber - Stay (Official Video)",
            "The Kid LAROI - STAY (Live)",
        ] {
            assert!(
                !is_bare_title_upload(qualified, &t),
                "not bare: {qualified}"
            );
        }
    }

    #[test]
    fn canonical_audio_is_the_artist_channel_audio_only() {
        let mut t = dz_track("The Kid LAROI", "STAY", 140);
        t.contributors = vec![DzContributor {
            name: "Justin Bieber".to_string(),
        }];
        let bare = YtEntry {
            id: "bare".to_string(),
            title: "STAY".to_string(),
            duration: Some(142.0),
            channel: Some("The Kid LAROI.".to_string()),
        };
        let official_video = YtEntry {
            id: "ov".to_string(),
            title: "The Kid LAROI, Justin Bieber - STAY (Official Video)".to_string(),
            duration: Some(158.0),
            channel: Some("The Kid LAROI.".to_string()),
        };
        let third_party_audio = YtEntry {
            id: "tp".to_string(),
            title: "The Kid LAROI, Justin Bieber - Stay (Official Audio)".to_string(),
            duration: Some(142.0),
            channel: Some("Ace Khalifa Music".to_string()),
        };
        assert!(is_canonical_audio(&bare, &t));
        // a music video is not a reason to stop searching
        assert!(!is_canonical_audio(&official_video, &t));
        // nor is a stranger's "Official Audio" re-upload
        assert!(!is_canonical_audio(&third_party_audio, &t));
    }

    #[test]
    fn bare_title_beats_qualified_video_on_artist_channel() {
        // The exact STAY regression: the artist's own "Official Lyric
        // Video" outranked the plain master "STAY" on title text alone.
        let mut t = dz_track("The Kid LAROI", "STAY", 140);
        t.contributors = vec![DzContributor {
            name: "Justin Bieber".to_string(),
        }];
        let bare = YtEntry {
            id: "bare".to_string(),
            title: "STAY".to_string(),
            duration: Some(142.0),
            channel: Some("The Kid LAROI.".to_string()),
        };
        let lyric_video = YtEntry {
            id: "lv".to_string(),
            title: "The Kid LAROI, Justin Bieber - Stay (Official Lyric Video)".to_string(),
            duration: Some(142.0),
            channel: Some("The Kid LAROI.".to_string()),
        };
        let official_video = YtEntry {
            id: "ov".to_string(),
            title: "The Kid LAROI, Justin Bieber - STAY (Official Video)".to_string(),
            duration: Some(158.0),
            channel: Some("The Kid LAROI.".to_string()),
        };
        // the lyric video is vetoed outright...
        assert!(variant_suspect(&lyric_video.title, &t));
        // ...and the surviving master is a confident match
        assert!(!variant_suspect(&bare.title, &t));
        assert!(is_confident(&bare, &t, score(&bare, &t)));
        // The music video is a different edit, not the audio: the master
        // must outrank it so the app downloads the studio recording.
        assert!(score(&bare, &t) > score(&official_video, &t));
    }

    #[test]
    fn best_acceptable_skips_a_higher_scoring_vetoed_top_hit() {
        // Regression: a vetoed top hit (the "Official Lyric Video") used to
        // occupy the best slot, so selection returned None and the track
        // 404'd even though a perfectly good studio upload sat right below
        // it in the same result list.
        let mut t = dz_track("The Kid LAROI", "STAY", 140);
        t.contributors = vec![DzContributor {
            name: "Justin Bieber".to_string(),
        }];
        let entries = vec![
            YtEntry {
                id: "lyric-video".to_string(),
                title: "The Kid LAROI, Justin Bieber - Stay (Official Lyric Video)".to_string(),
                duration: Some(142.0),
                channel: Some("The Kid LAROI.".to_string()),
            },
            YtEntry {
                id: "master".to_string(),
                title: "STAY".to_string(),
                duration: Some(142.0),
                channel: Some("The Kid LAROI.".to_string()),
            },
        ];
        // the lyric video really does outscore the bare master...
        let lv = &entries[0];
        let bare = &entries[1];
        assert!(score(lv, &t) > score(bare, &t));
        assert!(variant_suspect(&lv.title, &t));
        // ...yet selection must fall through to the master, not give up.
        let picked = best_acceptable(entries, &t);
        assert_eq!(picked.map(|(e, _)| e.id).as_deref(), Some("master"));
    }

    #[test]
    fn delete_purges_match_and_history_but_not_lyrics() {
        // Deleting a song must clear the cached match + download history so
        // the next download re-searches YouTube, and drop the in-memory
        // stream URL for that video. Lyrics are keyed to the recording and
        // must survive (they are not wrong, just the file was removed).
        let conn = rusqlite::Connection::open_in_memory().unwrap();
        ensure_schema(&conn).unwrap();
        let db: Db = Arc::new(Mutex::new(conn));
        let s = AppState {
            db: db.clone(),
            http: reqwest::Client::new(),
            backend: Backend::YtDlp,
            urls: Arc::new(Mutex::new(HashMap::new())),
            resolve_lock: Arc::new(tokio::sync::Mutex::new(())),
            dl_sem: Arc::new(tokio::sync::Semaphore::new(2)),
            yt_cooldown_until: Arc::new(Mutex::new(None)),
            last_media: Arc::new(tokio::sync::Mutex::new(None)),
            downloader: DownloaderState::default(),
        };
        db.lock()
            .unwrap()
            .execute(
                "INSERT INTO yt_match (deezer_id, video_id, score, matched_at, algo)
                 VALUES (900, 'wrong-vid', 60, strftime('%s','now'), 5)",
                [],
            )
            .unwrap();
        db.lock()
            .unwrap()
            .execute(
                "INSERT INTO downloads (deezer_id, video_id, status, progress, queued_at, updated_at)
                 VALUES (900, 'wrong-vid', 'done', 100, 0, 0)",
                [],
            )
            .unwrap();
        db.lock()
            .unwrap()
            .execute(
                "INSERT INTO lyrics (key, plain, fetched_at) VALUES ('dz:900', 'la la', 0)",
                [],
            )
            .unwrap();
        s.urls
            .lock()
            .unwrap()
            .insert("wrong-vid".to_string(), ("http://x".into(), "audio/mp4".into(), Instant::now()));

        purge_track_caches(&s, 900);

        assert!(get_match(&db, 900).is_none(), "match must be purged");
        let jobs: i64 = db
            .lock()
            .unwrap()
            .query_row("SELECT COUNT(*) FROM downloads WHERE deezer_id = 900", [], |r| r.get(0))
            .unwrap();
        assert_eq!(jobs, 0, "download history must be purged");
        assert!(s.urls.lock().unwrap().get("wrong-vid").is_none(), "stream URL must be dropped");
        let lyrics: i64 = db
            .lock()
            .unwrap()
            .query_row("SELECT COUNT(*) FROM lyrics WHERE key = 'dz:900'", [], |r| r.get(0))
            .unwrap();
        assert_eq!(lyrics, 1, "lyrics must survive a delete");
    }

    #[test]
    fn version_demand_needs_whole_words() {
        // "Alive" is not a live recording; "Remastered" is the same one.
        let t = dz_track("Ayo", "Alive", 200);
        assert!(deezer_versions(&t).is_empty());
        let t = dz_track("Ayo", "Something - Remastered", 200);
        assert!(deezer_versions(&t).is_empty());
        let t = dz_track("Ayo", "Something (Sped Up)", 200);
        assert!(deezer_versions(&t).contains(&"sped up"));
    }

    #[test]
    fn featured_version_beats_solo_original() {
        // Two credited artists: the video naming both must outscore the
        // solo cut naming only the main artist.
        let mut t = dz_track("Fola", "Treat U Right (feat. Young Jonn)", 180);
        t.title_short = "Treat U Right".to_string();
        t.contributors = vec![
            DzContributor {
                name: "Fola".to_string(),
            },
            DzContributor {
                name: "Young Jonn".to_string(),
            },
        ];
        let feat = YtEntry {
            id: "f".to_string(),
            title: "Fola - Treat U Right (feat. Young Jonn)".to_string(),
            duration: Some(184.0),
            channel: Some("Fola - Topic".to_string()),
        };
        let solo = YtEntry {
            id: "s".to_string(),
            title: "Fola - Treat U Right (Official Audio)".to_string(),
            duration: Some(182.0),
            channel: Some("Fola - Topic".to_string()),
        };
        assert!(score(&feat, &t) > score(&solo, &t));
        assert!(is_confident(&feat, &t, score(&feat, &t)));
    }

    #[test]
    fn feat_names_parse_from_title_without_contributors() {
        let t = dz_track("Fola", "Treat U Right (feat. Young Jonn)", 180);
        assert_eq!(featured_names(&t), vec!["young jonn".to_string()]);
        // ordinary words never count, even containing "feat" letters
        let t = dz_track("Ayo", "Defeat (Remix)", 200);
        assert!(featured_names(&t).is_empty());
    }

    #[test]
    fn qualified_full_title_leads_queries() {
        // The full title must be searched too, or candidates are all
        // plain originals before scoring ever runs.
        let mut t = dz_track("Ayo", "Something (Remix)", 200);
        t.title_short = "Something".to_string();
        let qs = search_queries(&t);
        assert!(qs[0].contains("Something (Remix)"));
        // unqualified tracks keep the old order (short title first)
        let t = dz_track("Fola", "Treat U Right", 180);
        assert!(search_queries(&t)[0].contains("Treat U Right"));
    }

    #[test]
    fn display_artists_lists_every_credited_name() {
        let mut t = dz_track("Fola", "Treat U Right", 180);
        t.contributors = vec![
            DzContributor {
                name: "Fola".to_string(),
            },
            DzContributor {
                name: "Young Jonn".to_string(),
            },
        ];
        assert_eq!(display_artists(&t), "Fola, Young Jonn");
        // no contributors: falls back to the main artist
        let solo = dz_track("Asake", "Lonely At The Top", 180);
        assert_eq!(display_artists(&solo), "Asake");
    }

    #[test]
    fn queries_lead_with_all_artists_and_title() {
        let mut t = dz_track("Fola", "Treat U Right", 180);
        t.contributors = vec![
            DzContributor {
                name: "Fola".to_string(),
            },
            DzContributor {
                name: "Young Jonn".to_string(),
            },
        ];
        let qs = search_queries(&t);
        assert!(qs.len() >= 2);
        assert!(qs[0].contains("Young Jonn") && qs[0].contains("Treat U Right"));
    }

    #[test]
    fn stale_match_rows_are_ignored_until_researched() {
        let conn = rusqlite::Connection::open_in_memory().unwrap();
        ensure_schema(&conn).unwrap();
        let db: Db = Arc::new(Mutex::new(conn));
        // row written by the old scorer (no algo stamp -> 0): must miss
        db.lock()
            .unwrap()
            .execute(
                "INSERT INTO yt_match (deezer_id, video_id, score, matched_at)
                 VALUES (123, 'wrong-video', 60, strftime('%s','now'))",
                [],
            )
            .unwrap();
        db.lock()
            .unwrap()
            .execute(
                "INSERT INTO yt_match (deezer_id, video_id, score, matched_at, algo)
                 VALUES (124, 'old-match', 60, strftime('%s','now'), 3)",
                [],
            )
            .unwrap();
        assert!(get_match(&db, 123).is_none());
        assert!(get_match(&db, 124).is_none());
        // fresh match with the current algo: hits
        put_match(&db, 123, "right-video", 80);
        assert_eq!(get_match(&db, 123), Some(("right-video".to_string(), 80)));
    }

    #[test]
    fn failure_classification_order() {
        // offline wins over everything
        assert_eq!(
            classify_failure("HTTP Error 429 plus DNS failure", true),
            Health::Offline
        );
        assert_eq!(
            classify_failure("nodename nor servname provided", true),
            Health::Offline
        );
        // rate limit next
        assert_eq!(
            classify_failure("ERROR: HTTP Error 429 Too Many Requests", false),
            Health::RateLimited
        );
        assert_eq!(
            classify_failure("Sign in to confirm you're not a bot", false),
            Health::RateLimited
        );
        // then JS runtime
        assert_eq!(
            classify_failure("No JS runtime available for challenge solving", false),
            Health::JsRuntimeMissing
        );
        assert_eq!(
            classify_failure("could not solve the challenge", false),
            Health::JsRuntimeMissing
        );
        // everything else is outdated
        assert_eq!(
            classify_failure("ERROR: Unsupported URL", false),
            Health::Outdated
        );
        assert_eq!(classify_failure("", false), Health::Outdated);
    }

    #[test]
    fn progress_parses_stdout_style_lines() {
        // exact yt-dlp --newline --progress shape (stdout, not stderr)
        assert_eq!(
            parse_progress("[download]  42.0% of  3.29MiB at  322.00KiB/s ETA 00:00"),
            Some(42)
        );
        assert_eq!(
            parse_progress("[download] 100% of 3.29MiB in 00:11"),
            Some(100)
        );
        assert_eq!(parse_progress("[download] 100.0% of ~ 5.00MiB"), Some(100));
        // over-100 clamps, non-progress lines miss
        assert_eq!(parse_progress("[download] 100.5% of 1MiB"), Some(100));
        assert_eq!(parse_progress("[youtube] Downloading webpage"), None);
        assert_eq!(
            parse_progress("ERROR: Sign in to confirm you're not a bot"),
            None
        );
        assert_eq!(parse_progress(""), None);
    }

    #[test]
    fn scratch_dirs_promote_and_clean() {
        let base = std::env::temp_dir().join(format!("songnest-scratch-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&base);
        std::fs::create_dir_all(&base).unwrap();
        let base = base.to_string_lossy().into_owned();
        // promote moves the file up and removes the scratch dir
        let tmp = job_tmp_dir(&base, 7);
        std::fs::create_dir_all(&tmp).unwrap();
        std::fs::write(format!("{tmp}/vid9.m4a"), b"audio").unwrap();
        assert_eq!(
            promote_download(&base, 7, &format!("{tmp}/vid9.m4a")),
            format!("{base}/vid9.m4a")
        );
        assert!(std::path::Path::new(&format!("{base}/vid9.m4a")).exists());
        assert!(!std::path::Path::new(&tmp).exists());
        // stale sweep removes .tmp-* dirs only
        std::fs::create_dir_all(format!("{base}/.tmp-8")).unwrap();
        std::fs::create_dir_all(format!("{base}/keep")).unwrap();
        clean_stale_tmp_dirs_in(&base);
        assert!(!std::path::Path::new(&format!("{base}/.tmp-8")).exists());
        assert!(std::path::Path::new(&format!("{base}/keep")).is_dir());
        let _ = std::fs::remove_dir_all(&base);
    }

    /// Fake yt-dlp: prints progress to stdout (like the real one), noise to
    /// stderr, then exits. Proves progress is read from the right stream.
    #[cfg(unix)]
    fn fake_ytdlp(dir: &std::path::Path, exit_code: i32) -> String {
        let bin = dir.join("fake-ytdlp.sh");
        std::fs::write(
            &bin,
            format!(
                "#!/bin/sh\necho '[download]   5.0% of  1.00MiB at  1.00MiB/s ETA 00:01'\nsleep 1\necho '[download]  55.0% of  1.00MiB' >&2\necho '[download] 100.0% of  1.00MiB at  1.00MiB/s'\necho 'ERROR: something broke' >&2\nexit {exit_code}\n"
            ),
        )
        .unwrap();
        use std::os::unix::fs::PermissionsExt;
        std::fs::set_permissions(&bin, std::fs::Permissions::from_mode(0o755)).unwrap();
        bin.to_string_lossy().into_owned()
    }

    #[cfg(unix)]
    fn test_downloader(bin: &str) -> DownloaderState {
        let dl = DownloaderState::default();
        dl.inner.write().unwrap().binary_path = bin.to_string();
        dl
    }

    /// Progress must come from stdout (stderr lookalikes ignored); on
    /// failure the error must carry the stderr tail (previously always
    /// empty because stderr was consumed before wait_with_output).
    #[cfg(unix)]
    #[test]
    fn download_job_uses_stdout_progress_and_stderr_errors() {
        let dir = std::env::temp_dir().join(format!("songnest-fake-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let out = dir.join("out");
        std::fs::create_dir_all(&out).unwrap();
        let out = out.to_string_lossy().into_owned();

        let dl = test_downloader(&fake_ytdlp(&dir, 0));
        let seen = std::sync::Arc::new(std::sync::Mutex::new(Vec::<u8>::new()));
        let seen2 = seen.clone();
        let r = download_job(&dl, "vid1", &out, &|p| seen2.lock().unwrap().push(p));
        assert!(r.is_ok());
        // 5 and 100 from stdout; the 55 on stderr must NOT surface as progress
        assert_eq!(*seen.lock().unwrap(), vec![5, 100, 100]);

        let dl = test_downloader(&fake_ytdlp(&dir, 1));
        let seen = std::sync::Arc::new(std::sync::Mutex::new(Vec::<u8>::new()));
        let seen2 = seen.clone();
        let r = download_job(&dl, "vid1", &out, &|p| seen2.lock().unwrap().push(p));
        let err = r.expect_err("exit 1 must fail");
        assert!(err.contains("ERROR: something broke"), "tail was: {err:?}");
        assert_eq!(*seen.lock().unwrap(), vec![5, 100]);
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// Two concurrent downloads for the SAME video (different songs can
    /// match one video) must both make progress through per-job scratch
    /// dirs and promote without colliding — the reported stall shape.
    #[cfg(unix)]
    #[tokio::test]
    async fn concurrent_same_video_downloads_both_progress() {
        let dir = std::env::temp_dir().join(format!("songnest-conc-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let base = dir.join("music");
        std::fs::create_dir_all(&base).unwrap();
        let base = base.to_string_lossy().into_owned();
        let bin = fake_ytdlp(&dir, 0);

        async fn one_job(base: String, bin: String, job_id: i64) -> (Vec<u8>, String) {
            let tmp = job_tmp_dir(&base, job_id);
            std::fs::create_dir_all(&tmp).unwrap();
            let dl = DownloaderState::default();
            dl.inner.write().unwrap().binary_path = bin;
            let seen = std::sync::Arc::new(std::sync::Mutex::new(Vec::<u8>::new()));
            let seen2 = seen.clone();
            let tmp2 = tmp.clone();
            let r = tokio::task::spawn_blocking(move || {
                download_job(&dl, "samevid", &tmp2, &|p| seen2.lock().unwrap().push(p))
            })
            .await
            .expect("join");
            assert!(r.is_ok());
            // the fake binary writes no media file; plant one like -x would,
            // then promote exactly as run_job does
            std::fs::write(format!("{tmp}/samevid.m4a"), b"audio").unwrap();
            let final_path = promote_download(&base, job_id, &format!("{tmp}/samevid.m4a"));
            (seen.lock().unwrap().clone(), final_path)
        }

        let start = std::time::Instant::now();
        let ((seen_a, final_a), (seen_b, final_b)) = tokio::join!(
            one_job(base.clone(), bin.clone(), 101),
            one_job(base.clone(), bin.clone(), 102),
        );
        let elapsed = start.elapsed();
        assert_eq!(seen_a, vec![5, 100, 100]);
        assert_eq!(seen_b, vec![5, 100, 100]);
        // each fake run sleeps ~1s: true overlap finishes well under 2x
        assert!(
            elapsed < std::time::Duration::from_secs(4),
            "took {elapsed:?}"
        );
        assert!(std::path::Path::new(&final_a).exists());
        assert!(std::path::Path::new(&final_b).exists());
        assert!(!std::path::Path::new(&job_tmp_dir(&base, 101)).exists());
        assert!(!std::path::Path::new(&job_tmp_dir(&base, 102)).exists());
        let _ = std::fs::remove_dir_all(&dir);
    }
}

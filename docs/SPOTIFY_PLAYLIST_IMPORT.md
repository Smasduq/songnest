# Spotify Playlist Import — Research & Architecture

> **Status:** Researched & Ready for Implementation  
> **Scope:** `crates/server` (Rust/Axum backend) + `web/` (React/Tauri frontend)

---

## 1. How Songnest Works Today

Songnest's catalog and playback pipeline is centered around **Deezer track IDs (`dz`)**:

1. **Search / Metadata:** `crates/server/src/lib.rs` queries `https://api.deezer.com/search` and `https://api.deezer.com/track/{id}` for clean metadata (title, artist credits, album, duration, cover art).
2. **Resolution & Playback:** `/api/resolve?dz=<id>` matches a Deezer track to a playable audio source (cached in `yt_match`), proxies `/stream/:video_id` with HTTP range support, and caches the stream URL for 1 hour.
3. **Downloads & Library:** `POST /api/enqueue?dz=<id>` queues a download (max 2 concurrent workers), saves + tags the audio file into `music/`, and inserts a row into `tracks` (`library.db`).
4. **Likes:** `liked` table stores `dz:<id>` or `db:<id>` keys.
5. **Playlists:** Currently, `library.db` has `tracks`, `yt_match`, `downloads`, `liked`, and `lyrics` — there is **no `playlists` table yet** in `crates/server`.

To bring a Spotify playlist into Songnest, we need two things:
1. **Playlist Extraction:** Read the track list (title, artist(s), duration, playlist name/cover) from Spotify.
2. **Catalog Matching & Persistence:** Match each Spotify track to a Songnest/Deezer `dz` ID, store the playlist in `library.db` (`playlists` + `playlist_tracks`), and let the user **play**, **like**, or **download** the imported tracks.

---

## 2. Research: Ways to Extract a Spotify Playlist

| Approach | Requires Spotify API Keys? | Supports Public Playlists | Supports >100 Tracks | Supports Private / Liked Songs | Reliability / Maintenance |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **A. Spotify Embed `__NEXT_DATA__` Scraping** | **No** | Yes | Up to 100 tracks | No | **High** (public embed endpoint, verified live) |
| **B. Official Spotify Web API (Client Credentials)** | Yes (`CLIENT_ID` + `CLIENT_SECRET`) | Yes | Yes (paginated) | No (needs OAuth PKCE) | High, but bad UX for self-hosted/local apps |
| **C. Anonymous Web Player Token (`get_access_token`)** | No | Broken / Blocked | N/A | No | **Broken** (deprecated/challenge-gated by Spotify) |
| **D. CSV / Plain-Text Import (Exportify, Spotlistr, etc.)** | **No** | Yes | **Unlimited** | **Yes** | **High** (standard CSV / `Artist - Title` text) |

### Empirical Verification of Approach A (Spotify Embed)
Testing `https://open.spotify.com/embed/playlist/37i9dQZF1DXcBWIGoYBM5M` with a standard browser `User-Agent` returns HTML (~87 KB) containing:

```html
<script id="__NEXT_DATA__" type="application/json">...</script>
```

Inside `props.pageProps.state.data.entity`:
- `name`: Playlist title (e.g. `"Today’s Top Hits"`)
- `subtitle`: Creator / curator name
- `coverArt.sources`: Array of `{ url, width, height }`
- `trackList`: Array of up to **100** items, each with:
  - `title`: Track name
  - `subtitle`: Artist(s) string (e.g. `"Ashe"` or `"Artist 1, Artist 2"`)
  - `duration`: Duration in milliseconds (e.g. `198840`)
  - `uri`: `spotify:track:<id>`

### Why Combine Approach A + Approach D?
- **Zero-config URL paste (Approach A)** handles 90% of use cases instantly: paste any `https://open.spotify.com/playlist/...`, `spotify:playlist:...`, or `https://spotify.link/...` URL and import without creating a Spotify Developer account.
- **CSV / Text fallback (Approach D)** solves the two inherent limits of Spotify's embed page:
  1. Playlists with **more than 100 tracks** (Spotify embed truncates at 100).
  2. **Private playlists** or **Liked Songs** (which users can export via free tools like Exportify as CSV, or paste as `Artist - Title` lines).

---

## 3. Track Matching Strategy (Spotify -> Deezer)

Once we have `(title, artist, duration_ms)` for each Spotify track:
1. **Normalize strings:** lowercase, strip parenthetical suffixes like `(feat. ...)`, `(Remastered ...)`, `[Radio Edit]` for a clean fallback query, and strip punctuation.
2. **Query Deezer Search API:** `GET https://api.deezer.com/search?q=<artist> <title>&limit=5` (with bounded concurrency, e.g. 5 in-flight requests, so we don't trigger Deezer rate limits).
3. **Score candidates:**
   - **Title match:** exact normalized match (+50), substring/token overlap (+0..30).
   - **Artist match:** primary artist token match (+30), partial overlap (+0..15).
   - **Duration closeness** (when Spotify duration is known):
     - `|dz_sec - sp_sec| <= 3s`: `+25`
     - `|dz_sec - sp_sec| <= 10s`: `+10`
     - `|dz_sec - sp_sec| > 30s`: `-20` (avoids live/sped-up/remix mismatches)
4. Pick the highest-scoring candidate above a minimum confidence threshold; otherwise mark as unmatched so the user can see what didn't match.

---

## 4. Implementation Plan

### Backend (`crates/server/src/lib.rs`)
1. **SQLite Schema (`ensure_schema`):**
   - `playlists (id INTEGER PRIMARY KEY, name TEXT NOT NULL, source_url TEXT, cover_url TEXT, created_at INTEGER NOT NULL)`
   - `playlist_tracks (playlist_id INTEGER NOT NULL, position INTEGER NOT NULL, deezer_id INTEGER NOT NULL, title TEXT NOT NULL, artist TEXT NOT NULL, album TEXT NOT NULL DEFAULT '', duration INTEGER NOT NULL DEFAULT 0, cover TEXT NOT NULL DEFAULT '', PRIMARY KEY (playlist_id, deezer_id))`
2. **Playlist Endpoints:**
   - `GET /api/playlists` — list playlists with track count.
   - `POST /api/playlists` — create playlist with optional initial tracks.
   - `GET /api/playlists/:id` — get playlist metadata + ordered tracks.
   - `DELETE /api/playlists/:id` — delete playlist and its tracks.
   - `POST /api/playlists/:id/tracks` — add track(s) to an existing playlist.
   - `DELETE /api/playlists/:id/tracks/:dz` — remove a track from a playlist.
3. **Spotify Import Preview Endpoint:**
   - `POST /api/import/spotify/preview`
   - Accepts `{ url?: string, csv?: string }`
   - Parses Spotify URL (`open.spotify.com/playlist/...`, `spotify:playlist:...`, `spotify.link/...`) OR Exportify CSV / `Artist - Title` text.
   - Matches tracks concurrently against Deezer and returns matched + unmatched summary, playlist metadata, and `truncated` flag (if embed hit the 100-track cap).

### Frontend (`web/src/`)
1. **API Client (`web/src/lib/api.ts`):**
   - Types and functions for playlists (`fetchPlaylists`, `fetchPlaylist`, `createPlaylist`, `deletePlaylist`, `addPlaylistTracks`, `removePlaylistTrack`) and `previewSpotifyImport`.
2. **UI (`web/src/components/playlists-view.tsx` + `sidebar.tsx` + `App.tsx`):**
   - Add **Playlists** to the sidebar (and mobile nav) with an **"Import from Spotify"** action.
   - Import modal/panel supporting:
     - **Spotify Playlist URL** tab (paste link -> Preview & Match)
     - **CSV / Text** tab (upload Exportify `.csv` or paste `Artist - Title` lines -> Preview & Match)
   - Preview screen showing matched tracks (with confidence/unmatched badges), editable playlist name, and actions:
     - **Save Playlist** (creates the playlist in Songnest)
     - Optional checkboxes: **Also add to Liked Songs** and **Download all tracks** (queues via existing 2-at-a-time `/api/enqueue`).
   - Playlist detail view: Play All, Shuffle, Download All, Like/Unlike individual tracks, or remove tracks.

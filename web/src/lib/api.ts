// Overridable for phone testing over LAN:
//   VITE_API_URL=http://<pc-lan-ip>:8787 npm run dev
// In-app Server URL setting (localStorage) wins over the build default,
// so the app can follow the PC across networks without a rebuild.
const SERVER_KEY = "songnest-server-url";
const BUILD_DEFAULT =
  (import.meta.env.VITE_API_URL as string | undefined) ??
  "http://127.0.0.1:8787";

export function getServerUrl(): string {
  try {
    return localStorage.getItem(SERVER_KEY) ?? BUILD_DEFAULT;
  } catch {
    return BUILD_DEFAULT;
  }
}

export function setServerUrl(url: string): void {
  try {
    localStorage.setItem(SERVER_KEY, url.replace(/\/+$/, ""));
  } catch {
    // ignore
  }
}

function apiBase(): string {
  return getServerUrl();
}

export interface Song {
  id: string;
  title: string;
  artist: string;
  album: string;
  /** seconds */
  duration: number;
  coverUrl: string;
  streamUrl: string;
  /** Deezer id when known (search hits, library rows); null otherwise. */
  deezerId?: number | null;
  /** Deezer album id + total track count (library rows); albums only count
   *  as downloaded once every track is present. */
  albumId?: number | null;
  albumTracks?: number;
}

interface LibraryRow {
  id: number;
  title: string;
  artist: string;
  album: string;
  duration: number;
  cover: string;
  stream: string;
  cover_url: string;
  deezer_id: number;
  album_id: number;
  album_tracks: number;
}

export interface SearchHit {
  dz: number;
  title: string;
  artist: string;
  album: string;
  duration: number;
  cover: string;
}

interface ResolveHit extends SearchHit {
  video_id: string;
  stream: string;
  /** Present on older backends that fell back to a 30s Deezer clip. */
  preview?: boolean;
}

function toSong(
  id: string,
  title: string,
  artist: string,
  album: string,
  duration: number,
  coverUrl: string,
  streamUrl: string
): Song {
  return { id, title, artist, album, duration, coverUrl, streamUrl };
}

/** Downloaded library tracks. */
export async function fetchLibrary(): Promise<Song[]> {
  const r = await fetch(`${apiBase()}/api/library`);
  if (!r.ok) throw new Error(`library: ${r.status}`);
  const rows = (await r.json()) as LibraryRow[];
  return rows.map((t) => ({
    ...toSong(
      `db-${t.id}`,
      t.title,
      t.artist,
      t.album,
      t.duration,
      t.cover_url ? `${apiBase()}${t.cover_url}` : t.cover,
      `${apiBase()}${t.stream}`
    ),
    deezerId: t.deezer_id || null,
    albumId: t.album_id || null,
    albumTracks: t.album_tracks || 0,
  }));
}

/** Delete a downloaded track (library row `db-<id>` + audio file). */
export async function deleteTrack(dbId: number): Promise<void> {
  const r = await fetch(`${apiBase()}/api/track/${dbId}`, {
    method: "DELETE",
  });
  if (r.status === 404) throw new Error("already gone");
  if (!r.ok) throw new Error(`delete: ${r.status}`);
}

/** Deezer candidates for a query (same-name songs stay distinguishable). */
export async function searchSongs(q: string): Promise<SearchHit[]> {
  const r = await fetch(`${apiBase()}/api/search?q=${encodeURIComponent(q)}`);
  if (!r.ok) throw new Error(`search: ${r.status}`);
  return (await r.json()) as SearchHit[];
}

export interface AlbumSearchHit {
  id: number;
  title: string;
  artist: string;
  cover: string;
  nb_tracks: number;
}

export async function searchAlbums(q: string): Promise<AlbumSearchHit[]> {
  const r = await fetch(`${apiBase()}/api/search-albums?q=${encodeURIComponent(q)}`);
  if (!r.ok) throw new Error(`search-albums: ${r.status}`);
  return (await r.json()) as AlbumSearchHit[];
}

export async function fetchAlbumTracks(id: number): Promise<SearchHit[]> {
  const r = await fetch(`${apiBase()}/api/album-tracks/${id}`);
  if (!r.ok) throw new Error(`album-tracks: ${r.status}`);
  return (await r.json()) as SearchHit[];
}

/** Lightweight typeahead for the search bar (cheap per keystroke).
 *  Same shape as `searchSongs` but capped to ~6 hits, no contributor
 *  enrichment. Aborts via `signal` when the user keeps typing. */
export async function fetchAutocomplete(
  q: string,
  signal?: AbortSignal
): Promise<SearchHit[]> {
  const r = await fetch(
    `${apiBase()}/api/autocomplete?q=${encodeURIComponent(q)}`,
    { signal }
  );
  if (!r.ok) throw new Error(`autocomplete: ${r.status}`);
  return (await r.json()) as SearchHit[];
}

/** Resolve one exact Deezer track to playable audio (full song only). */
export async function resolveTrack(dz: number, fresh = false): Promise<Song> {
  const r = await fetch(
    `${apiBase()}/api/resolve?dz=${dz}${fresh ? "&fresh=1" : ""}`
  );
  if (r.status === 404)
    throw new Error("full track not found — try another song");
  if (r.status === 503)
    throw new Error("source is cooling down — retry shortly");
  if (!r.ok) throw new Error(`resolve: ${r.status}`);
  const t = (await r.json()) as ResolveHit;
  // Older LAN backends may still answer with a 30s Deezer preview
  // (`preview: true`, empty video_id). Refuse it: the app streams full
  // songs, and those clips don't play in the Android WebView anyway.
  if (t.preview === true || t.video_id === "") {
    throw new Error("full track not found — try another song");
  }
  return toSong(
    `dz-${t.dz}`,
    t.title,
    t.artist,
    t.album,
    t.duration,
    t.cover,
    `${apiBase()}${t.stream}`
  );
}

/** Song identity for likes: "dz:<id>" for Deezer tracks, "db:<id>" for library rows. */
export function likeKeyFor(song: Song): string | null {
  if (song.id.startsWith("dz-")) return `dz:${song.id.slice(3)}`;
  if (song.id.startsWith("db-")) return `db:${song.id.slice(3)}`;
  return null;
}

/** Chart suggestions. */
export async function fetchSuggestions(): Promise<SearchHit[]> {
  const r = await fetch(`${apiBase()}/api/suggest`);
  if (!r.ok) throw new Error(`suggest: ${r.status}`);
  return (await r.json()) as SearchHit[];
}

export interface TrendingPlaylist {
  id: number;
  title: string;
  creator: string;
  cover: string;
  track_count: number;
  link: string;
}

/** Deezer chart playlists for the home recommendations. */
export async function fetchTrendingPlaylists(): Promise<TrendingPlaylist[]> {
  const r = await fetch(`${apiBase()}/api/trending-playlists`);
  if (!r.ok) throw new Error(`trending playlists: ${r.status}`);
  return (await r.json()) as TrendingPlaylist[];
}

/** Tracks of one Deezer playlist, shaped like search hits. */
export async function fetchDeezerPlaylistTracks(
  id: number
): Promise<SearchHit[]> {
  const r = await fetch(`${apiBase()}/api/deezer-playlist/${id}`);
  if (!r.ok) throw new Error(`playlist tracks: ${r.status}`);
  return (await r.json()) as SearchHit[];
}

export interface TrendingAlbum {
  id: number;
  title: string;
  artist: string;
  cover: string;
}

/** Deezer chart albums for the home page's "New albums" suggestions. */
export async function fetchTrendingAlbums(): Promise<TrendingAlbum[]> {
  const r = await fetch(`${apiBase()}/api/trending-albums`);
  if (!r.ok) throw new Error(`trending albums: ${r.status}`);
  return (await r.json()) as TrendingAlbum[];
}

/** Queue every track of a Deezer album that isn't already downloaded. */
export async function enqueueAlbum(
  id: number
): Promise<{ enqueued: number; total: number }> {
  const r = await fetch(`${apiBase()}/api/enqueue-album/${id}`, {
    method: "POST",
  });
  if (!r.ok) throw new Error(`enqueue album: ${r.status}`);
  return (await r.json()) as { enqueued: number; total: number };
}

export async function fetchLikes(): Promise<Set<string>> {
  const r = await fetch(`${apiBase()}/api/likes`);
  if (!r.ok) throw new Error(`likes: ${r.status}`);
  const rows = (await r.json()) as { key: string }[];
  return new Set(rows.map((x) => x.key));
}

export interface LikedRow {
  key: string;
  title: string;
  artist: string;
  album: string;
  cover: string;
}

export async function fetchLikedRows(): Promise<LikedRow[]> {
  const r = await fetch(`${apiBase()}/api/likes`);
  if (!r.ok) throw new Error(`likes: ${r.status}`);
  return (await r.json()) as LikedRow[];
}

/** One-time self-heal: refresh stale single-artist rows to full credits and
 *  backfill album identity for rows downloaded before album tracking. */
export async function refreshArtists(): Promise<{
  tracks_updated: number;
  likes_updated: number;
  albums_updated: number;
}> {
  const r = await fetch(`${apiBase()}/api/library/refresh-artists`, {
    method: "POST",
  });
  if (!r.ok) throw new Error(`refresh-artists: ${r.status}`);
  return (await r.json()) as {
    tracks_updated: number;
    likes_updated: number;
    albums_updated: number;
  };
}

export async function setLiked(
  song: Song,
  liked: boolean
): Promise<void> {
  const key = likeKeyFor(song);
  if (key === null) throw new Error("unlikeable song");
  if (liked) {
    const r = await fetch(`${apiBase()}/api/like`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        key,
        title: song.title,
        artist: song.artist,
        album: song.album,
        cover: song.coverUrl,
      }),
    });
    if (!r.ok) throw new Error(`like: ${r.status}`);
  } else {
    const r = await fetch(
      `${apiBase()}/api/like?key=${encodeURIComponent(key)}`,
      { method: "DELETE" }
    );
    if (!r.ok) throw new Error(`unlike: ${r.status}`);
  }
}

export interface PlaylistSummary {
  id: number;
  name: string;
  track_count: number;
  cover: string;
  created_at: number;
}

export interface PlaylistTrack {
  key: string;
  title: string;
  artist: string;
  album: string;
  cover: string;
  duration: number;
}

export interface Playlist extends PlaylistSummary {
  tracks: PlaylistTrack[];
}

export async function fetchPlaylists(): Promise<PlaylistSummary[]> {
  const r = await fetch(`${apiBase()}/api/playlists`);
  if (!r.ok) throw new Error(`playlists: ${r.status}`);
  return (await r.json()) as PlaylistSummary[];
}

export async function fetchPlaylist(id: number): Promise<Playlist> {
  const r = await fetch(`${apiBase()}/api/playlists/${id}`);
  if (!r.ok) throw new Error(`playlist: ${r.status}`);
  return (await r.json()) as Playlist;
}

export async function createPlaylist(name: string): Promise<PlaylistSummary> {
  const r = await fetch(`${apiBase()}/api/playlists`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ name }),
  });
  if (!r.ok) throw new Error(`create playlist: ${r.status}`);
  return (await r.json()) as PlaylistSummary;
}

export async function renamePlaylist(id: number, name: string): Promise<void> {
  const r = await fetch(`${apiBase()}/api/playlists/${id}`, {
    method: "PATCH",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ name }),
  });
  if (!r.ok) throw new Error(`rename playlist: ${r.status}`);
}

export async function deletePlaylist(id: number): Promise<void> {
  const r = await fetch(`${apiBase()}/api/playlists/${id}`, {
    method: "DELETE",
  });
  if (!r.ok && r.status !== 404) throw new Error(`delete playlist: ${r.status}`);
}

/** Append a song to a playlist. False when it was already there. */
export async function addSongToPlaylist(
  playlistId: number,
  song: Song
): Promise<boolean> {
  const key = likeKeyFor(song);
  if (key === null) throw new Error("song has no identity");
  const r = await fetch(`${apiBase()}/api/playlists/${playlistId}/tracks`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      key,
      title: song.title,
      artist: song.artist,
      album: song.album,
      cover: song.coverUrl,
      duration: Math.round(song.duration),
    }),
  });
  if (!r.ok) throw new Error(`add to playlist: ${r.status}`);
  return ((await r.json()) as { added: boolean }).added;
}

export async function removeSongFromPlaylist(
  playlistId: number,
  key: string
): Promise<void> {
  const r = await fetch(
    `${apiBase()}/api/playlists/${playlistId}/tracks?key=${encodeURIComponent(key)}`,
    { method: "DELETE" }
  );
  if (!r.ok) throw new Error(`remove from playlist: ${r.status}`);
}

/** Rebuild a playable Song from a stored playlist row. */
export function playlistTrackToSong(t: PlaylistTrack): Song {
  const dz = /^dz:(\d+)$/.exec(t.key);
  if (dz !== null) {
    return {
      id: `dz-${dz[1]}`,
      title: t.title,
      artist: t.artist,
      album: t.album,
      duration: t.duration,
      coverUrl: t.cover,
      streamUrl: "",
      deezerId: Number(dz[1]),
    };
  }
  const db = /^db:(\d+)$/.exec(t.key);
  if (db !== null) {
    return {
      id: `db-${db[1]}`,
      title: t.title,
      artist: t.artist,
      album: t.album,
      duration: t.duration,
      coverUrl: t.cover !== "" ? t.cover : `${apiBase()}/cover/${db[1]}`,
      streamUrl: `${apiBase()}/track/${db[1]}`,
      deezerId: null,
    };
  }
  return {
    id: t.key,
    title: t.title,
    artist: t.artist,
    album: t.album,
    duration: t.duration,
    coverUrl: t.cover,
    streamUrl: "",
  };
}

/**
 * 409 from /api/enqueue meaning the track is already on disk: a previous
 * download finished even though this client gave up (timeout, closed tab).
 * Not a failure — callers treat it as the success it is.
 */
export class AlreadyInLibraryError extends Error {
  constructor() {
    super("already in library");
    this.name = "AlreadyInLibraryError";
  }
}

/**
 * Queue a Deezer track for download.
 *
 * 409 handling is deliberate: "already in library" throws
 * {@link AlreadyInLibraryError} (success), while "already queued/active"
 * resolves to the id of the job the server is already running, so the
 * caller waits on it instead of failing with a bogus "download failed".
 */
export async function enqueueDownload(dz: number): Promise<number> {
  const r = await fetch(`${apiBase()}/api/enqueue?dz=${dz}`, { method: "POST" });
  if (r.status === 409) {
    const body = (await r.text()).trim();
    if (body === "already in library") throw new AlreadyInLibraryError();
    const pending = (await fetchDownloadJobs()).find(
      (j) => j.deezer_id === dz && (j.status === "queued" || j.status === "active")
    );
    if (pending !== undefined) return pending.id;
    throw new Error(body === "" ? "already downloaded or queued" : body);
  }
  if (!r.ok) throw new Error(`enqueue: ${r.status}`);
  const j = (await r.json()) as { job: number };
  return j.job;
}

export interface DownloadJob {
  id: number;
  deezer_id: number;
  video_id: string;
  status: string;
  progress: number;
  error: string;
}

export interface Health {
  backend?: string;
  authed?: boolean;
  yt_dlp: string;
  queue_depth: number;
  cooldown_secs: number;
}

export async function fetchHealth(): Promise<Health> {
  const r = await fetch(`${apiBase()}/api/health`);
  if (!r.ok) throw new Error(`health: ${r.status}`);
  return (await r.json()) as Health;
}

export interface DeviceCode {
  user_code: string;
  verification_url: string;
  expires_in: number;
  interval: number;
}

/** Begin TV device-code sign-in. Show user_code + verification_url. */
export async function requestDeviceCode(): Promise<DeviceCode> {
  const r = await fetch(`${apiBase()}/api/auth/device`, { method: "POST" });
  if (r.status === 409) throw new Error("device sign-in is retired");
  if (!r.ok) throw new Error(`device code: ${r.status}`);
  return (await r.json()) as DeviceCode;
}

export type AuthPoll = "logged_in" | "pending" | "expired";

/** Poll a pending sign-in once. */
export async function pollAuthStatus(): Promise<AuthPoll> {
  const r = await fetch(`${apiBase()}/api/auth/status`);
  if (!r.ok) throw new Error(`auth status: ${r.status}`);
  return ((await r.json()) as { status: AuthPoll }).status;
}

/** Sign out (revoke token, back to anonymous). */
export async function logoutAuth(): Promise<void> {
  const r = await fetch(`${apiBase()}/api/auth/logout`, { method: "POST" });
  if (!r.ok) throw new Error(`logout: ${r.status}`);
}

/** Whether a cookies.txt is installed on the server. */
export async function fetchCookiesStatus(): Promise<boolean> {
  const r = await fetch(`${apiBase()}/api/cookies`);
  if (!r.ok) throw new Error(`cookies: ${r.status}`);
  return ((await r.json()) as { present: boolean }).present;
}

/**
 * One-click cookie setup: the server reads YouTube login cookies from a
 * browser on its own device and validates them with a real fetch.
 * This is the path for non-technical users; paste stays as fallback.
 */
export async function postCookiesImport(): Promise<{ ok: boolean; browser: string }> {
  const r = await fetch(`${apiBase()}/api/cookies/import`, { method: "POST" });
  if (!r.ok) throw new Error((await r.text()) || "import failed");
  return (await r.json()) as { ok: boolean; browser: string };
}

/**
 * Install a cookies.txt on the server (same file the desktop reads from
 * its data dir). Paste a Netscape-format export taken while logged into
 * YouTube — that is what stops the source throttling downloads after a
 * few anonymous fetches. The backend picks it up without a restart.
 */
export async function postCookies(content: string): Promise<void> {
  const r = await fetch(`${apiBase()}/api/cookies`, {
    method: "POST",
    headers: { "Content-Type": "text/plain" },
    body: content,
  });
  if (r.status === 400) {
    const msg = await r.text();
    throw new Error(msg === "" ? "not a cookie export" : msg);
  }
  if (!r.ok) throw new Error(`cookies: ${r.status}`);
}

export interface JsRuntimeInfo {
  name: string;
  version: string;
  supported: boolean;
  path: string;
}

export interface DownloaderStatus {
  backend?: string;
  binary_source: string;
  path: string;
  version: string;
  latest_known_version: string | null;
  update_available: boolean;
  last_check_at: number;
  last_update_at: number | null;
  health: string;
  last_error: string;
  /** Set only on POST /api/downloader/update: what the update did. */
  update_outcome?: string | null;
  ffmpeg: string | null;
  js_runtimes: JsRuntimeInfo[];
  js_runtime_in_use: string | null;
  js_runtime_setting: string;
  ejs_available: boolean | null;
  ejs_note: string;
}

export async function fetchDownloader(): Promise<DownloaderStatus> {
  const r = await fetch(`${apiBase()}/api/downloader`);
  if (!r.ok) throw new Error(`downloader: ${r.status}`);
  return (await r.json()) as DownloaderStatus;
}

export async function postDownloaderUpdate(): Promise<DownloaderStatus> {
  const r = await fetch(`${apiBase()}/api/downloader/update`, {
    method: "POST",
  });
  if (!r.ok) throw new Error(`update: ${r.status}`);
  return (await r.json()) as DownloaderStatus;
}

export async function postDownloaderRecheck(): Promise<DownloaderStatus> {
  const r = await fetch(`${apiBase()}/api/downloader/recheck`, {
    method: "POST",
  });
  if (!r.ok) throw new Error(`recheck: ${r.status}`);
  return (await r.json()) as DownloaderStatus;
}

export async function postDownloaderRuntime(
  setting: string
): Promise<DownloaderStatus> {
  const r = await fetch(`${apiBase()}/api/downloader/runtime`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ setting }),
  });
  if (!r.ok) throw new Error(`runtime setting: ${r.status}`);
  return (await r.json()) as DownloaderStatus;
}

/** Every download job, newest first (server caps the list at 50). */
async function fetchDownloadJobs(): Promise<DownloadJob[]> {
  const r = await fetch(`${apiBase()}/api/downloads`);
  if (!r.ok) throw new Error(`downloads: ${r.status}`);
  return (await r.json()) as DownloadJob[];
}

/**
 * Wait until the given job finishes (or fails).
 *
 * Matched by job id first: every retry inserts another row for the same
 * track and `queued_at` only has second resolution, so a dz-only lookup
 * could surface a stale `error` row and instantly re-throw the OLD failure
 * while the new attempt is running fine. The dz lookup remains as a
 * fallback for rows that fell out of the server's 50-row window — but only
 * for still-pending jobs, never for old errors.
 */
export async function waitForDownload(
  jobId: number,
  dz: number,
  onProgress: (pct: number) => void,
  timeoutMs = 10 * 60 * 1000
): Promise<void> {
  const start = Date.now();
  for (;;) {
    const jobs = await fetchDownloadJobs();
    const job =
      jobs.find((j) => j.id === jobId) ??
      jobs.find(
        (j) => j.deezer_id === dz && (j.status === "queued" || j.status === "active")
      );
    if (job === undefined) throw new Error("job vanished");
    onProgress(job.progress);
    if (job.status === "done") return;
    if (job.status === "error")
      throw new Error(job.error === "" ? "download failed" : job.error);
    if (Date.now() - start > timeoutMs) throw new Error("download timed out");
    await new Promise((res) => setTimeout(res, 2000));
  }
}

/** Extract dz id from a dz:-prefixed song, else null. */
export function dzOf(song: Song): number | null {
  if (!song.id.startsWith("dz-")) return null;
  const n = Number(song.id.slice(3));
  return Number.isInteger(n) ? n : null;
}

/** Time-synced lyrics for one track (LRCLIB via the on-device server). */
export interface LyricLine {
  ms: number;
  text: string;
}

export interface LyricsResponse {
  synced: LyricLine[] | null;
  plain: string | null;
  instrumental: boolean;
  offset_ms: number;
  from_cache?: boolean;
}

function lyricsQuery(song: Song): string {
  const p = new URLSearchParams({
    key: song.id,
    artist: song.artist,
    title: song.title,
    album: song.album,
    duration: String(Math.round(song.duration)),
  });
  const dz = song.deezerId ?? dzOf(song);
  if (dz !== null && dz !== undefined) p.set("dz", String(dz));
  return p.toString();
}

/** Last line with ms <= position (binary search). -1 when none yet. */
export function activeLyricIndex(
  lines: LyricLine[],
  positionMs: number
): number {
  let lo = 0;
  let hi = lines.length - 1;
  let ans = -1;
  while (lo <= hi) {
    const mid = (lo + hi) >> 1;
    if (lines[mid].ms <= positionMs) {
      ans = mid;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  return ans;
}

export async function fetchLyrics(song: Song): Promise<LyricsResponse> {
  // Tauri shell first (one get_lyrics entry point; same Rust path on
  // Android since the server runs in-process there), plain HTTP fallback.
  // A genuine miss is final (no second request); anything else falls
  // through in case the proxy and HTTP point at different servers.
  try {
    if (typeof window !== "undefined" && "__TAURI__" in window) {
      const { invoke } = await import("@tauri-apps/api/core");
      const dz = song.deezerId ?? dzOf(song);
      return (await invoke("get_lyrics", {
        trackId: song.id,
        artist: song.artist,
        title: song.title,
        album: song.album,
        duration: song.duration,
        dz: dz ?? null,
      })) as LyricsResponse;
    }
  } catch (e: unknown) {
    // Tauri rejects with the command's Err string directly.
    const msg = e instanceof Error ? e.message : typeof e === "string" ? e : "";
    if (msg.includes("No lyrics found")) throw new Error("No lyrics found");
    // fall through to HTTP
  }
  const r = await fetch(`${apiBase()}/api/lyrics?${lyricsQuery(song)}`);
  if (r.status === 404) {
    const body: unknown = await r.json().catch(() => null);
    if (
      typeof body === "object" &&
      body !== null &&
      (body as { error?: unknown }).error === "lyrics_not_found"
    ) {
      throw new Error("No lyrics found");
    }
    throw new Error(
      "lyrics endpoint missing on this server — update the app backend"
    );
  }
  if (r.status === 502 || r.status === 503)
    throw new Error("lyrics service unavailable — retry later");
  if (!r.ok) throw new Error(`lyrics: ${r.status}`);
  return (await r.json()) as LyricsResponse;
}

export async function setLyricOffset(
  key: string,
  offsetMs: number
): Promise<number> {
  try {
    if (typeof window !== "undefined" && "__TAURI__" in window) {
      const { invoke } = await import("@tauri-apps/api/core");
      const j = (await invoke("set_lyric_offset", {
        trackId: key,
        offsetMs,
      })) as { offset_ms: number };
      return j.offset_ms;
    }
  } catch {
    // fall through to HTTP
  }
  const r = await fetch(`${apiBase()}/api/lyrics/offset`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ key, offset_ms: offsetMs }),
  });
  if (!r.ok) throw new Error(`offset: ${r.status}`);
  return ((await r.json()) as { offset_ms: number }).offset_ms;
}

export function formatTime(totalSeconds: number): string {
  if (!Number.isFinite(totalSeconds) || totalSeconds < 0) return "0:00";
  const m = Math.floor(totalSeconds / 60);
  const s = Math.floor(totalSeconds % 60);
  return `${m}:${s.toString().padStart(2, "0")}`;
}

export interface PlaylistSummary {
  id: number;
  name: string;
  source_url: string;
  cover_url: string;
  created_at: number;
  track_count: number;
}

export interface PlaylistDetail {
  id: number;
  name: string;
  source_url: string;
  cover_url: string;
  created_at: number;
  tracks: SearchHit[];
}

export interface SpotifyTrackPreview {
  title: string;
  artist: string;
  duration: number;
  uri: string;
}

export interface SpotifyMatchedTrack extends SearchHit {
  confidence: number;
}

export interface SpotifyPreviewItem {
  spotify: SpotifyTrackPreview;
  match: SpotifyMatchedTrack | null;
}

export interface SpotifyPreviewResponse {
  playlist_name: string;
  cover_url: string;
  source_url: string;
  total_tracks: number;
  matched_count: number;
  truncated: boolean;
  tracks: SpotifyPreviewItem[];
}

export async function fetchPlaylists(): Promise<PlaylistSummary[]> {
  const r = await fetch(`${apiBase()}/api/playlists`);
  if (!r.ok) throw new Error(`playlists: ${r.status}`);
  return (await r.json()) as PlaylistSummary[];
}

export async function fetchPlaylist(id: number): Promise<PlaylistDetail> {
  const r = await fetch(`${apiBase()}/api/playlists/${id}`);
  if (!r.ok) throw new Error(`playlist: ${r.status}`);
  return (await r.json()) as PlaylistDetail;
}

export async function createPlaylist(payload: {
  name: string;
  source_url?: string;
  cover_url?: string;
  tracks?: SearchHit[];
}): Promise<{ id: number; name: string; cover_url: string; track_count: number }> {
  const r = await fetch(`${apiBase()}/api/playlists`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(payload),
  });
  if (!r.ok) {
    const msg = await r.text().catch(() => "");
    throw new Error(msg || `create playlist: ${r.status}`);
  }
  return (await r.json()) as {
    id: number;
    name: string;
    cover_url: string;
    track_count: number;
  };
}

export async function deletePlaylist(id: number): Promise<void> {
  const r = await fetch(`${apiBase()}/api/playlists/${id}`, {
    method: "DELETE",
  });
  if (!r.ok && r.status !== 404) throw new Error(`delete playlist: ${r.status}`);
}

export async function removePlaylistTrack(
  playlistId: number,
  dz: number
): Promise<void> {
  const r = await fetch(`${apiBase()}/api/playlists/${playlistId}/tracks/${dz}`, {
    method: "DELETE",
  });
  if (!r.ok && r.status !== 404)
    throw new Error(`remove playlist track: ${r.status}`);
}

export async function previewSpotifyImport(payload: {
  url?: string;
  csv?: string;
  name?: string;
}): Promise<SpotifyPreviewResponse> {
  const r = await fetch(`${apiBase()}/api/import/spotify/preview`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(payload),
  });
  if (!r.ok) {
    const msg = await r.text().catch(() => "");
    throw new Error(msg || `spotify preview: ${r.status}`);
  }
  return (await r.json()) as SpotifyPreviewResponse;
}

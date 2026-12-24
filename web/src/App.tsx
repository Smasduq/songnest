import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import type { ReactNode } from "react";
import { AnimatePresence, motion, MotionConfig, useReducedMotion } from "framer-motion";

import { NowPlaying } from "@/components/now-playing";
import { NowPlayingSheet } from "@/components/now-playing-sheet";
import { SettingsSheet } from "@/components/settings-sheet";
import { MiniPlayer } from "@/components/mini-player";
import { MobileSeekBar } from "@/components/mobile-seek-bar";
import { Diagnostics } from "@/components/diagnostics";
import ProfilePage from "@/pages/profile";
import LyricsPage from "@/pages/lyrics";
import AuthPage from "@/pages/auth";
import UpdatePage from "@/pages/update";
import { UpdateBanner } from "@/components/update-banner";
import {
  AccountsError,
  dropPushed,
  enqueueChange,
  getCursor,
  isLocalOnly,
  loadOutbox,
  loadSession,
  logout,
  pullLikes,
  pushLikes,
  setCursor,
  toChange,
  type RemoteLike,
  type Session,
  updateStoredEmail,
} from "@/lib/accounts";
import {
  startLikesSync,
  type LikesSyncHandle,
} from "@/lib/likes-sync-worker";
import { Sidebar, type Page } from "@/components/sidebar";
import { PlaylistPicker } from "@/components/playlist-picker";
import { CreatePlaylistSheet } from "@/components/create-playlist-sheet";
import { SpotifyImportSheet } from "@/components/spotify-import-sheet";
import { LibraryRow } from "@/components/library-row";
import { PlaylistsPage } from "@/pages/playlists";
import { Header, useTheme } from "@/components/header";
import { MobileHeader } from "@/components/mobile-header";
import { MobileNav } from "@/components/mobile-nav";
import { PlayerBar } from "@/components/player-bar";
import { CustomScroller } from "@/components/custom-scroller";
import { EmptyState, OfflineState } from "@/components/empty-state";
import {
  ArrowLeft,
  Disc3,
  Download,
  Grid2x2,
  Heart,
  Library,
  List,
  ListMusic,
  Loader2,
  Play,
  Plus,
  SearchX,
  Shuffle,
} from "lucide-react";
import { SongCard, type DlState, type SwipeLeftKind } from "@/components/song-card";
import { useCurrentTrack, usePlayer } from "@/player/store";
import { initBackgroundPlayer } from "@/native/background-player";
import { registerAndroidBackHandler } from "@/native/android-back";
import {
  fetchBackendIssue,
  subscribeBackendIssue,
  type BackendIssue,
} from "@/lib/backend";
import {
  AlreadyInLibraryError,
  deleteTrack,
  dzOf,
  enqueueDownload,
  enqueueAlbum,
  fetchDownloader,
  fetchHealth,
  postDownloaderUpdate,
  fetchLibrary,
  fetchLikedRows,
  fetchLikes,
  fetchPlaylist,
  fetchPlaylists,
  fetchSuggestions,
  fetchTrendingAlbums,
  fetchTrendingPlaylists,
  fetchDeezerPlaylistTracks,
  refreshArtists,
  addSongToPlaylist,
  createPlaylist,
  deletePlaylist,
  removeSongFromPlaylist,
  playlistTrackToSong,
  likeKeyFor,
  resolveTrack,
  fetchAlbumTracks,
  searchAlbums,
  searchSongs,
  setLiked,
  waitForDownload,
  type AlbumSearchHit,
  type DownloaderStatus,
  type Health,
  type LikedRow,
  type Playlist,
  type PlaylistSummary,
  type SearchHit,
  type Song,
  type TrendingAlbum,
  type TrendingPlaylist,
} from "@/lib/api";
import type { AlbumGroup } from "@/pages/albums";

function hitToSong(h: SearchHit): Song {
  return {
    id: `dz-${h.dz}`,
    title: h.title,
    artist: h.artist,
    album: h.album,
    duration: h.duration,
    coverUrl: h.cover,
    streamUrl: "",
    deezerId: h.dz,
  };
}

/** Slide/fade wrapper so lists animate in and out (mobile feel).
 *  Exit mirrors the queue rows (slide right + fade) so deletes and
 *  unlikes leave the list the same way queue removals do. */
function Anim({ id, children }: { id: string; children: ReactNode }) {
  return (
    <motion.div
      key={id}
      layout
      initial={{ opacity: 0, y: 12 }}
      animate={{ opacity: 1, y: 0 }}
      exit={{ opacity: 0, x: 24 }}
      transition={{ type: "spring", stiffness: 400, damping: 35 }}
    >
      {children}
    </motion.div>
  );
}

function ViewToggle({
  view,
  onToggle,
}: {
  view: "list" | "grid";
  onToggle: () => void;
}) {
  return (
    <button
      type="button"
      onClick={onToggle}
      aria-label={view === "list" ? "Switch to grid view" : "Switch to list view"}
      className="flex h-9 w-9 items-center justify-center rounded-full text-muted-foreground hover:bg-foreground/5 hover:text-foreground"
    >
      {view === "list" ? (
        <Grid2x2 className="h-5 w-5" />
      ) : (
        <List className="h-5 w-5" />
      )}
    </button>
  );
}

/** How long a deleted song stays recoverable before the real removal runs.
 *  Long enough to notice and tap Undo, short enough that it never feels
 *  like the delete "didn't work". */
const DELETE_UNDO_MS = 6000;

export default function App() {
  const [history, setHistory] = useState<Page[]>(["home"]);
  const page = history[history.length - 1];
  function go(p: Page) {
    setHistory((h) => (h[h.length - 1] === p ? h : [...h, p]));
  }
  function back() {
    setHistory((h) => (h.length > 1 ? h.slice(0, -1) : h));
  }

  function onOpenAlbum(_album: AlbumGroup) {
    go("albums");
  }

  type SongView = "list" | "grid";
  const [songView, setSongView] = useState<SongView>(() =>
    (localStorage.getItem("songnest:songView") as SongView) || "list"
  );
  function toggleSongView() {
    setSongView((v) => {
      const next = v === "list" ? "grid" : "list";
      localStorage.setItem("songnest:songView", next);
      return next;
    });
  }
  const songListClass =
    songView === "grid"
      ? "grid grid-cols-[minmax(0,1fr)] gap-3 2xl:grid-cols-[repeat(2,minmax(0,1fr))]"
      : "space-y-1";

  const [_loading, setLoading] = useState(true);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [query, setQuery] = useState("");
  const [hits, setHits] = useState<SearchHit[]>([]);
  const [searching, setSearching] = useState(false);
  const [searchFailed, setSearchFailed] = useState(false);
  const [albumHits, setAlbumHits] = useState<AlbumSearchHit[]>([]);
  const [previewAlbum, setPreviewAlbum] = useState<AlbumSearchHit | null>(null);
  const [previewTracks, setPreviewTracks] = useState<SearchHit[]>([]);
  const [previewLoading, setPreviewLoading] = useState(false);
  const [suggestions, setSuggestions] = useState<SearchHit[]>([]);
  const [trendingPlaylists, setTrendingPlaylists] = useState<TrendingPlaylist[]>([]);
  const [trendingAlbums, setTrendingAlbums] = useState<TrendingAlbum[]>([]);
  const [albumDl, setAlbumDl] = useState<Record<number, "working" | "done">>({});
  const [likes, setLikes] = useState<Set<string>>(new Set());
  const [likedRows, setLikedRows] = useState<LikedRow[]>([]);
  const [playlists, setPlaylists] = useState<PlaylistSummary[]>([]);
  const [openPlaylist, setOpenPlaylist] = useState<Playlist | null>(null);
  const [playlistLoading, setPlaylistLoading] = useState(false);
  const [playlistPickerSong, setPlaylistPickerSong] = useState<Song | null>(null);
  const [showCreatePlaylist, setShowCreatePlaylist] = useState(false);
  const [showSpotifyImport, setShowSpotifyImport] = useState(false);
  const [libraryPlusOpen, setLibraryPlusOpen] = useState(false);
  const [dl, setDl] = useState<Record<string, { state: DlState; progress: number; title?: string; artist?: string; cover?: string }>>({});
  const [pending, setPending] = useState<Set<string>>(() => new Set());
  const [toast, setToast] = useState<{
    id: number;
    msg: string;
    undo?: () => void;
    timeoutMs?: number;
  } | null>(null);
  const toastTimer = useRef<number | undefined>(undefined);
  /** Deferred real-deletes, keyed by song id, so Undo can cancel one that is
   *  still counting down. */
  const deleteTimers = useRef<Map<string, number>>(new Map());
  // frontend download gate: max 2 at once, ~2s between starts,
  // 5-minute pause after a rate-limit style failure
  const dlActive = useRef(0);
  const dlLastStart = useRef(0);
  const dlCooldownUntil = useRef(0);

  function showToast(
    msg: string,
    opts?: { undo?: () => void; timeoutMs?: number }
  ) {
    window.clearTimeout(toastTimer.current);
    setToast({ id: Date.now(), msg, ...opts });
    toastTimer.current = window.setTimeout(
      () => setToast(null),
      opts?.timeoutMs ?? 2500
    );
  }
  const [sheetOpen, setSheetOpen] = useState(false);
  const [settingsOpen, setSettingsOpen] = useState(false);
  useEffect(() => {
    if (page !== "playlists") setOpenPlaylist(null);
  }, [page]);
  const [health, setHealth] = useState<Health | null>(null);
  const [backendIssue, setBackendIssue] = useState<BackendIssue | null>(null);
  const { theme, setTheme } = useTheme();
  const mainRef = useRef<HTMLElement>(null);
  const edgeRef = useRef<{
    x: number;
    t0: number;
    lx: number;
    lt: number;
  } | null>(null);

  // edge-swipe-back: touch starting within 20px of main's left edge pops
  // the page history (commits past 40% width or on a fast flick)
  function onTouchStart(e: React.TouchEvent) {
    const r = mainRef.current?.getBoundingClientRect();
    const t = e.touches[0];
    if (r !== undefined && t.clientX - r.left <= 20 && history.length > 1) {
      const now = performance.now();
      edgeRef.current = { x: t.clientX, t0: now, lx: t.clientX, lt: now };
    }
  }
  function onTouchMove(e: React.TouchEvent) {
    const cur = edgeRef.current;
    if (cur === null) return;
    cur.lx = e.touches[0].clientX;
    cur.lt = performance.now();
  }
  function onTouchEnd() {
    const cur = edgeRef.current;
    edgeRef.current = null;
    if (cur === null) return;
    const width = mainRef.current?.getBoundingClientRect().width ?? 0;
    if (width === 0) return;
    const dx = cur.lx - cur.x;
    const velocity = dx / Math.max(1, cur.lt - cur.t0); // px per ms
    if (dx > width * 0.4 || velocity > 0.5) back();
  }
  const reduceMotion = useReducedMotion();

  // playback state lives in the zustand store (audio element is module-level)
  const queue = usePlayer((s) => s.queue);
  const library = usePlayer((s) => s.library);

  const albumGroups = useMemo(() => {
    const groups = new Map<string, AlbumGroup>();
    for (const song of library) {
      if (!song.album) continue;
      const artist = song.artist || "Unknown artist";
      const albumId = song.albumId ?? 0;
      const key =
        albumId > 0 ? `album-${albumId}` : `album-${song.album}-${artist}`;
      if (!groups.has(key)) {
        groups.set(key, {
          key,
          id: albumId > 0 ? albumId : null,
          name: song.album,
          artist,
          cover: song.coverUrl || "",
          songs: [],
          totalTracks: song.albumTracks ?? 0,
        });
      }
      const group = groups.get(key)!;
      if (group.totalTracks === 0 && (song.albumTracks ?? 0) > 0) {
        group.totalTracks = song.albumTracks ?? 0;
      }
      if (!group.songs.some((s) => s.id === song.id)) {
        group.songs.push(song);
      }
    }
    return Array.from(groups.values())
      .filter((g) => g.totalTracks > 1 && g.songs.length >= g.totalTracks)
      .sort((a, b) => {
        if (b.songs.length !== a.songs.length)
          return b.songs.length - a.songs.length;
        return a.name.localeCompare(b.name);
      });
  }, [library]);

  const suggestedAlbums = useMemo(
    () =>
      trendingAlbums.filter(
        (album) => !albumGroups.some((group) => group.id === album.id)
      ),
    [trendingAlbums, albumGroups]
  );

  const index = usePlayer((s) => s.index);
  const resolving = usePlayer((s) => s.resolving);
  const buffering = usePlayer((s) => s.buffering);
  const resolvingDz = usePlayer((s) => s.resolvingDz);
  const activeTrack = useCurrentTrack();
  // playback actions (stable refs from the store — safe to call anywhere)
  const store = usePlayer;

  /** Persistently downloaded Deezer IDs (survives list re-renders and
   *  restarts). The per-row `dl` map only tracks live progress; this set
   *  is what the UI reads for "Downloaded". */
  const DOWNLOADED_KEY = "songnest-downloaded-dz";
  const [downloadedDz, setDownloadedDz] = useState<Set<number>>(() => {
    try {
      const raw = window.localStorage.getItem(DOWNLOADED_KEY);
      const parsed: unknown = raw === null ? [] : JSON.parse(raw);
      return new Set(Array.isArray(parsed) ? parsed.filter((n): n is number => typeof n === "number") : []);
    } catch {
      return new Set<number>();
    }
  });

  function persistDownloaded(next: Set<number>): void {
    try {
      window.localStorage.setItem(DOWNLOADED_KEY, JSON.stringify([...next]));
    } catch {
      // Storage full/blocked: in-memory state still works this session.
    }
  }

  function markDownloaded(dz: number): void {
    // Functional update: success handlers run after awaits, so the
    // rendered closure may be stale (concurrent downloads must not drop
    // each other's marks). The localStorage write is idempotent.
    setDownloadedDz((prev) => {
      if (prev.has(dz)) return prev;
      const next = new Set(prev).add(dz);
      persistDownloaded(next);
      return next;
    });
  }

  function unmarkDownloaded(dz: number): void {
    setDownloadedDz((prev) => {
      if (!prev.has(dz)) return prev;
      const next = new Set(prev);
      next.delete(dz);
      persistDownloaded(next);
      return next;
    });
  }

  const refreshLibrary = useCallback(async () => {
    try {
      const library = await fetchLibrary();
      store.getState().setLibrary(library);
      store.getState().restoreLastPlayback();
      // The registry mirrors what's on disk (covers installs from before
      // it existed; other devices' files are naturally excluded —
      // localStorage is per device). Reconcile BOTH ways: seed ids found
      // in the library, and drop ids no longer backed by a row — deletes
      // made before dz resolution was fixed left stale ids in localStorage
      // that kept songs looking Downloaded (and un-downloadable) forever.
      const ids = library
        .map((t) => t.deezerId)
        .filter((d): d is number => typeof d === "number");
      setDownloadedDz((prev) => {
        const onDisk = new Set(ids);
        const next = new Set([...prev].filter((id) => onDisk.has(id)));
        for (const id of ids) next.add(id);
        if (next.size === prev.size && [...next].every((id) => prev.has(id))) {
          return prev;
        }
        persistDownloaded(next);
        return next;
      });
      setLoadError(null);
    } catch (e: unknown) {
      setLoadError(e instanceof Error ? e.message : "library failed");
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const refreshLikes = useCallback(async () => {
    try {
      const [keys, rows] = await Promise.all([fetchLikes(), fetchLikedRows()]);
      setLikes(keys);
      setLikedRows(rows);
    } catch {
      // backend unreachable — keep previous state
    }
  }, []);

  const refreshPlaylists = useCallback(async () => {
    try {
      const rows = await fetchPlaylists();
      setPlaylists(rows);
    } catch {
      // backend unreachable — keep previous state
    }
  }, []);

  async function addSongToPlaylistById(playlistId: number, song: Song): Promise<void> {
    const added = await addSongToPlaylist(playlistId, song);
    const name = playlists.find((p) => p.id === playlistId)?.name ?? "playlist";
    await refreshPlaylists();
    setPlaylistPickerSong(null);
    showToast(added ? `Added to ${name}` : `Already in ${name}`);
  }

  async function createPlaylistWithSong(name: string, song: Song): Promise<void> {
    const p = await createPlaylist({ name });
    await addSongToPlaylist(p.id, song);
    await refreshPlaylists();
    setPlaylistPickerSong(null);
    showToast(`Added to ${p.name}`);
  }

  async function openPlaylistDetail(id: number) {
    setPlaylistLoading(true);
    try {
      const full = await fetchPlaylist(id);
      setOpenPlaylist({
        id: full.id,
        name: full.name,
        source_url: full.source_url,
        cover_url: full.cover_url,
        track_count: full.tracks.length,
        cover: full.cover_url,
        created_at: full.created_at,
        tracks: full.tracks.map((t) => ({
          key: t.key ?? `dz:${t.dz}`,
          title: t.title,
          artist: t.artist,
          album: t.album,
          cover: t.cover,
          duration: t.duration,
        })),
      });
    } catch {
      showToast("Couldn't load playlist");
    } finally {
      setPlaylistLoading(false);
    }
  }

  async function handleDeletePlaylist(id: number) {
    const name = openPlaylist?.name ?? playlists.find((p) => p.id === id)?.name ?? "playlist";
    try {
      await deletePlaylist(id);
      setOpenPlaylist(null);
      await refreshPlaylists();
      showToast(`Deleted ${name}`);
    } catch {
      showToast("Couldn't delete playlist");
    }
  }

  async function handleRemoveFromPlaylist(playlistId: number, key: string) {
    try {
      await removeSongFromPlaylist(playlistId, key);
      const updated = await fetchPlaylist(playlistId);
      setOpenPlaylist({
        id: updated.id,
        name: updated.name,
        source_url: updated.source_url,
        cover_url: updated.cover_url,
        track_count: updated.tracks.length,
        cover: updated.cover_url,
        created_at: updated.created_at,
        tracks: updated.tracks.map((t) => ({
          key: t.key ?? `dz:${t.dz}`,
          title: t.title,
          artist: t.artist,
          album: t.album,
          cover: t.cover,
          duration: t.duration,
        })),
      });
      await refreshPlaylists();
      showToast("Removed from playlist");
    } catch {
      showToast("Couldn't remove song");
    }
  }

  // Background player boot (once): native phone engine when available,
  // desktop tray/MediaSession wiring otherwise. Never blocks first paint.
  useEffect(() => {
    void initBackgroundPlayer();
  }, []);

  // Desktop: explain a failed sidecar launch instead of a bare "offline".
  // The failure usually happens before the WebView mounts, so read the
  // recorded error first and then listen for later restarts.
  useEffect(() => {
    let alive = true;
    let unlisten: (() => void) | undefined;
    void fetchBackendIssue().then((issue) => {
      if (alive && issue !== null) setBackendIssue(issue);
    });
    void subscribeBackendIssue((issue) => {
      if (alive) setBackendIssue(issue);
    }).then((stop) => {
      if (alive) unlisten = stop;
      else stop();
    });
    return () => {
      alive = false;
      unlisten?.();
    };
  }, []);

  // The on-device API runs in a background thread and can finish binding
  // after the WebView has painted — noticeably on slower 32-bit phones.
  // Retry the boot instead of leaving the UI stuck on "offline" until a
  // manual reload. Once /api/health answers, reload the library so the
  // first failed attempt is repaired too.
  useEffect(() => {
    let cancelled = false;
    let timer: number | undefined;
    let attempts = 0;

    const load = () => {
      refreshLibrary().finally(() => {
        if (!cancelled) setLoading(false);
      });
      void refreshPlaylists();
      fetchSuggestions()
        .then((next) => {
          if (!cancelled) setSuggestions(next);
        })
        .catch(() => {
          if (!cancelled) setSuggestions([]);
        });
      fetchTrendingPlaylists()
        .then((next) => {
          if (!cancelled) setTrendingPlaylists(next);
        })
        .catch(() => {
          if (!cancelled) setTrendingPlaylists([]);
        });
      fetchTrendingAlbums()
        .then((next) => {
          if (!cancelled) setTrendingAlbums(next);
        })
        .catch(() => {
          if (!cancelled) setTrendingAlbums([]);
        });
      refreshLikes();
      refreshArtists()
        .then(({ tracks_updated, likes_updated, albums_updated }) => {
          if (cancelled) return;
          if (tracks_updated > 0 || albums_updated > 0) refreshLibrary();
          if (likes_updated > 0) refreshLikes();
        })
        .catch(() => {});
    };

    const boot = async () => {
      try {
        const next = await fetchHealth();
        if (cancelled) return;
        setHealth(next);
        // The backend answered, so any earlier launch failure is stale.
        setBackendIssue(null);
        // Mount already ran `load`; a retry means those calls failed
        // before the server was listening, so run them again.
        if (attempts > 0) load();
      } catch {
        if (cancelled) return;
        setHealth(null);
        setLoading(false);
        // 1s, 2s, 4s, then every 8s for about a minute. The offline
        // screen's Retry action stays available after that.
        if (attempts >= 9) return;
        const delay = Math.min(1000 * 2 ** attempts, 8000);
        attempts += 1;
        timer = window.setTimeout(() => void boot(), delay);
      }
    };

    load();
    void boot();

    return () => {
      cancelled = true;
      window.clearTimeout(timer);
    };
  }, [refreshLibrary, refreshLikes]);

  // downloader status for the health banner (mount + every 60s)
  const [dlStatus, setDlStatus] = useState<DownloaderStatus | null>(null);
  useEffect(() => {
    let alive = true;
    async function poll() {
      try {
        const s = await fetchDownloader();
        if (alive) setDlStatus(s);
      } catch {
        if (alive) setDlStatus(null);
      }
    }
    poll();
    const t = window.setInterval(poll, 60000);
    return () => {
      alive = false;
      window.clearInterval(t);
    };
  }, []);

  // deep link: #diagnostics opens the diagnostics page,
  // #profile (also #account / #me, or path /profile) opens the profile page,
  // #signin / #signup / #auth opens the sign-in/sign-up page.
  // `?code=` (GitHub OAuth return) also opens it so the callback is exchanged.
  const [isAuthRoute, setIsAuthRoute] = useState(() =>
    ["#signin", "#signup", "#auth"].includes(window.location.hash) ||
    new URLSearchParams(window.location.search).has("code")
  );
  useEffect(() => {
    function applyHash() {
      const hash = window.location.hash;
      if (hash === "#diagnostics") go("diagnostics");
      else if (hash === "#update") go("update");
      else if (
        hash === "#profile" ||
        hash === "#account" ||
        hash === "#me" ||
        window.location.pathname === "/profile"
      )
        go("profile");
      setIsAuthRoute(
        ["#signin", "#signup", "#auth"].includes(hash) ||
          new URLSearchParams(window.location.search).has("code"),
      );
    }
    applyHash();
    window.addEventListener("hashchange", applyHash);
    return () => window.removeEventListener("hashchange", applyHash);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // Android hardware back: close whatever is on top (sheet, auth screen)
  // before popping the in-app page stack, and only then exit. Without this
  // the activity closes on every press because the SPA has no browser
  // history to go back through.
  const backState = useRef({
    sheetOpen,
    settingsOpen,
    isAuthRoute,
    canGoBack: history.length > 1,
  });
  useEffect(() => {
    backState.current = {
      sheetOpen,
      settingsOpen,
      isAuthRoute,
      canGoBack: history.length > 1,
    };
  });
  useEffect(() => {
    let alive = true;
    let unregister: (() => void) | undefined;
    void registerAndroidBackHandler(() => {
      const s = backState.current;
      if (s.settingsOpen) {
        setSettingsOpen(false);
        return "handled";
      }
      if (s.sheetOpen) {
        setSheetOpen(false);
        return "handled";
      }
      if (s.isAuthRoute) {
        window.location.hash = "";
        setIsAuthRoute(false);
        return "handled";
      }
      if (s.canGoBack) {
        back();
        return "handled";
      }
      return "exit";
    }).then((stop) => {
      if (alive) unregister = stop;
      else stop();
    });
    return () => {
      alive = false;
      unregister?.();
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // Publish fixed-bar heights for mobile scroll padding. Desktop header
  // is display:none on mobile (and vice versa), so take whichever is live.
  // Also registers the passive touchstart iOS Safari needs for :active.
  useEffect(() => {
    const root = document.documentElement;
    function apply() {
      const bottom = document.getElementById("bottom-stack");
      const top =
        document.getElementById("mobile-header") ??
        document.getElementById("app-header");
      root.style.setProperty(
        "--bottom-bars-h",
        `${bottom?.offsetHeight ?? 0}px`
      );
      root.style.setProperty("--top-bar-h", `${top?.offsetHeight ?? 0}px`);
    }
    apply();
    const ro = new ResizeObserver(apply);
    const b = document.getElementById("bottom-stack");
    const t =
      document.getElementById("mobile-header") ??
      document.getElementById("app-header");
    if (b) ro.observe(b);
    if (t) ro.observe(t);
    document.addEventListener("touchstart", () => {}, { passive: true });
    return () => {
      ro.disconnect();
      root.style.setProperty("--bottom-bars-h", "0px");
      root.style.setProperty("--top-bar-h", "0px");
    };
  }, []);

  // "/" focuses search from anywhere (except while typing)
  useEffect(() => {
    function onKey(e: KeyboardEvent) {
      const el = e.target as HTMLElement | null;
      if (
        e.key === "/" &&
        (el === null || (el.tagName !== "INPUT" && el.tagName !== "TEXTAREA"))
      ) {
        e.preventDefault();
        document.getElementById("songnest-search")?.focus();
      }
    }
    document.addEventListener("keydown", onKey);
    return () => document.removeEventListener("keydown", onKey);
  }, []);

  const runSearch = useCallback(
    async (qOverride?: string) => {
      const q = (qOverride ?? query).trim();
      if (!q) return;
      setSearching(true);
      try {
        const [songs, albums] = await Promise.all([
          searchSongs(q),
          searchAlbums(q).catch(() => [] as AlbumSearchHit[]),
        ]);
        setHits(songs);
        setAlbumHits(albums);
        setSearchFailed(false);
      } catch {
        setHits([]);
        setAlbumHits([]);
        setSearchFailed(true);
      } finally {
        setSearching(false);
      }
    },
    [query]
  );

  /** Typeahead pick: fill the bar and run the full search for it. */
  function pickSuggest(hit: SearchHit) {
    const label = `${hit.title} ${hit.artist}`;
    setQuery(label);
    go("search");
    void runSearch(label);
  }

  function playHit(hit: SearchHit) {
    // Optimistic: Now Playing updates on the tapped metadata instantly;
    // yt-dlp resolves the stream in the background (see store.playDz).
    // The sheet stays closed — it opens from the mini-player.
    // NOTE: hits/query are intentionally kept so the search results stay
    // visible while the tapped song plays.
    const hint = hitToSong(hit);
    void store.getState().playDz(hit.dz, hint);
  }

  function playSong(song: Song) {
    if (song.streamUrl !== "") {
      store.getState().playTrack(song);
      return;
    }
    const dz = dzOf(song);
    if (dz !== null) {
      void store.getState().playDz(dz, song);
    } else {
      store.getState().playTrack(song);
    }
  }

  /** Wrong song? Force a fresh YouTube search and swap the stream in place. */
  async function retryMatch() {
    const t = store.getState();
    const cur = [...t.queue, ...t.library][t.index];
    const dz = cur !== undefined ? dzOf(cur) : null;
    if (dz === null || cur === undefined) return;
    showToast("Searching for a better match…");
    await store.getState().playDz(dz, cur, true);
  }

  function addToQueue(song: Song) {
    const st = store.getState();
    const already = st.pendingQueueIds.includes(song.id);
    // optimistic: visible in Up next immediately, even from other pages
    // while something else plays; streams resolve in the background
    st.enqueue(song);
    if (!already) showToast("Added to queue");
    const dz = dzOf(song);
    if (dz === null || song.streamUrl !== "") return;
    resolveTrack(dz)
      .then((full) => store.getState().swapQueued(song.id, full))
      .catch(() => {
        if (!already) store.getState().removeFromQueue(song.id);
        showToast("Couldn't add to queue — try again");
      });
  }

  async function playTrendingPlaylist(p: TrendingPlaylist) {
    showToast(`Loading ${p.title}…`);
    let tracks: SearchHit[];
    try {
      tracks = await fetchDeezerPlaylistTracks(p.id);
    } catch {
      showToast("Couldn't load that playlist");
      return;
    }
    const [first, ...rest] = tracks;
    if (first === undefined) {
      showToast("That playlist has no playable tracks");
      return;
    }
    playHit(first);
    showToast(`Playing ${p.title}`);
    void (async () => {
      for (const hit of rest) {
        try {
          const full = await resolveTrack(hit.dz);
          const already = store
            .getState()
            .queue.some((t) => t.id === full.id);
          if (!already) store.getState().enqueue(full);
        } catch {
          // Skip tracks yt-dlp can't match
        }
      }
    })();
  }

  async function openAlbumPreview(album: AlbumSearchHit) {
    setPreviewAlbum(album);
    setPreviewTracks([]);
    setPreviewLoading(true);
    try {
      setPreviewTracks(await fetchAlbumTracks(album.id));
    } catch {
      showToast("Couldn't load album tracks");
    } finally {
      setPreviewLoading(false);
    }
  }

  async function downloadAlbum(album: TrendingAlbum) {
    if (albumDl[album.id] === "working") return;
    setAlbumDl((prev) => ({ ...prev, [album.id]: "working" }));
    let total = 0;
    try {
      const res = await enqueueAlbum(album.id);
      total = res.total;
      if (total === 0) {
        showToast("Couldn't read that album's track list");
      } else if (res.enqueued === 0) {
        showToast("Album is already queued or downloaded");
      } else {
        showToast(
          `Downloading ${album.title} — ${res.enqueued} of ${total} songs`
        );
      }
    } catch {
      showToast("Couldn't start that album download");
    }
    if (total === 0) {
      setAlbumDl((prev) => {
        const next = { ...prev };
        delete next[album.id];
        return next;
      });
      return;
    }
    const deadline = Date.now() + 15 * 60_000;
    while (Date.now() < deadline) {
      await new Promise((r) => window.setTimeout(r, 5000));
      await refreshLibrary();
      const have = store
        .getState()
        .library.filter((s) => (s.albumId ?? 0) === album.id).length;
      if (have >= total) {
        setAlbumDl((prev) => ({ ...prev, [album.id]: "done" }));
        showToast(`${album.title} added to your library`);
        return;
      }
    }
    setAlbumDl((prev) => {
      const next = { ...prev };
      delete next[album.id];
      return next;
    });
  }

  async function toggleLike(song: Song) {
    const key = likeKeyFor(song);
    if (key === null) return;
    const next = !likes.has(key);
    // Optimistic: the heart fills instantly, even offline.
    setLikes((prev) => {
      const n = new Set(prev);
      if (next) n.add(key);
      else n.delete(key);
      return n;
    });
    setLikedRows((prev) =>
      next
        ? [
            ...prev.filter((r) => r.key !== key),
            {
              key,
              title: song.title,
              artist: song.artist,
              album: song.album,
              cover: song.coverUrl,
            },
          ]
        : prev.filter((r) => r.key !== key)
    );
    try {
      await setLiked(song, next);
      await refreshLikes();
    } catch {
      // Music server unreachable (offline): local state already updated;
      // the account sync below still queues the change.
    }
    const session = accountRef.current;
    if (session !== null) {
      const change = toChange(song, next);
      // null → local-only like (library row without a Deezer ID):
      // stays on this device, never uploaded.
      if (change !== null) {
        enqueueChange(session.userId, change);
        scheduleSync();
      }
    }
  }

  // --- Account + liked-songs sync --------------------------------------
  const [account, setAccount] = useState<Session | null>(null);
  const [syncing, setSyncing] = useState(false);
  const [syncError, setSyncError] = useState<string | null>(null);
  const accountRef = useRef<Session | null>(null);
  const syncActive = useRef(false);
  // Background sync engine (see lib/likes-sync-worker.ts). Started once
  // on mount; `scheduleSync` below just nudges it.
  const likesSyncRef = useRef<LikesSyncHandle | null>(null);
  const runSyncRef = useRef<(session: Session) => Promise<void>>(
    () => Promise.resolve()
  );

  // Keep mutable refs fresh every render (no deps array on purpose).
  useEffect(() => {
    accountRef.current = account;
    runSyncRef.current = runSync;
  });

  /** Apply one server change to the music server + local state. Throws
   *  offline so the cursor does not advance past unapplied changes. */
  async function applyRemoteLike(change: RemoteLike): Promise<void> {
    const m = /^dz:(\d+)$/.exec(change.track_id);
    if (m === null) return;
    const dz = Number(m[1]);
    const song: Song = {
      id: `dz-${dz}`,
      title: change.title,
      artist: change.artist,
      album: change.album,
      duration: 0,
      coverUrl: change.cover,
      streamUrl: "",
      deezerId: dz,
    };
    await setLiked(song, change.liked);
    const key = `dz:${dz}`;
    setLikes((prev) => {
      const n = new Set(prev);
      if (change.liked) n.add(key);
      else n.delete(key);
      return n;
    });
    setLikedRows((prev) =>
      change.liked
        ? [
            ...prev.filter((r) => r.key !== key),
            {
              key,
              title: change.title,
              artist: change.artist,
              album: change.album,
              cover: change.cover,
            },
          ]
        : prev.filter((r) => r.key !== key)
    );
  }

  /** Push queued changes, then pull + apply. Merge-safe: push first so
   *  local edits are on the server before remote state is applied. */
  async function runSync(session: Session): Promise<void> {
    if (syncActive.current) return;
    syncActive.current = true;
    setSyncing(true);
    setSyncError(null);
    try {
      for (;;) {
        const batch = loadOutbox(session.userId).slice(0, 500);
        if (batch.length === 0) break;
        await pushLikes(batch);
        dropPushed(session.userId, batch.length);
      }
      let since = getCursor(session.userId);
      for (;;) {
        const { changes, cursor } = await pullLikes(since);
        for (const c of changes) {
          await applyRemoteLike(c);
          since = c.version;
          setCursor(session.userId, since);
        }
        if (changes.length < 500) {
          setCursor(session.userId, Math.max(since, cursor));
          break;
        }
      }
    } catch (e) {
      if (e instanceof AccountsError && e.code === "logged-out") {
        setAccount(null);
      } else {
        setSyncError(
          e instanceof AccountsError ? e.message : "Sync failed — will retry."
        );
      }
      throw e;
    } finally {
      syncActive.current = false;
      setSyncing(false);
    }
  }

  /** Nudge the background sync engine (debounced + coalesced there). */
  function scheduleSync(): void {
    likesSyncRef.current?.requestSync();
  }

  /** First login: seed the outbox from existing local likes so neither
   *  side is overwritten — local and server merge via last-write-wins. */
  function seedOutboxFromLocal(session: Session): void {
    const byDbId = new Map(library.map((t) => [t.id, t]));
    for (const row of likedRows) {
      if (/^dz:\d+$/.test(row.key)) {
        enqueueChange(session.userId, {
          track_id: row.key,
          liked: true,
          updated_at: new Date().toISOString(),
          title: row.title,
          artist: row.artist,
          album: row.album,
          cover: row.cover,
        });
        continue;
      }
      const dbm = /^db:(\d+)$/.exec(row.key);
      if (dbm !== null) {
        const song = byDbId.get(`db-${dbm[1]}`);
        // TODO(resolve): upgrade db-only likes to dz: IDs via Deezer
        // search + match scoring so they can sync; until then they stay
        // local and are never uploaded.
        const change = song !== undefined ? toChange(song, true) : null;
        if (change !== null) enqueueChange(session.userId, change);
      }
    }
  }

  function handleAuthed(session: Session): void {
    seedOutboxFromLocal(session);
    setAccount(session);
    // Clear both the auth hash and any one-time OAuth query (?code=&state=).
    try {
      const clean = new URL(window.location.href);
      clean.hash = "";
      clean.searchParams.delete("code");
      clean.searchParams.delete("state");
      window.history.replaceState(null, "", clean.toString());
    } catch {
      window.location.hash = "";
    }
    setIsAuthRoute(false);
    runSync(session).catch(() => {
      // Error state is set inside runSync; retry is scheduled by callers.
    });
  }

  async function handleSignOut(): Promise<void> {
    likesSyncRef.current?.cancel();
    await logout();
    setAccount(null);
    showToast("Signed out");
  }

  /** Account button: signed-out users go to sign-in, signed-in users
   *  go to their profile page. */
  const handleOpenAccount = useCallback(() => {
    if (accountRef.current !== null) go("profile");
    else window.location.hash = "#signin";
  }, []);
  const handleProfileLoggedOut = useCallback(() => {
    setAccount(null);
  }, []);
  const handleEmailChanged = useCallback((email: string) => {
    setAccount((prev) => (prev !== null ? { ...prev, email } : prev));
    void updateStoredEmail(email);
  }, []);

  useEffect(() => {
    // Background worker: auto-sync likes whenever we're online, plus
    // heartbeat + cross-tab + visibility triggers (see the module docs).
    const handle = startLikesSync({
      isSignedIn: () => accountRef.current !== null,
      hasPending: () => {
        const session = accountRef.current;
        return session !== null && loadOutbox(session.userId).length > 0;
      },
      run: async () => {
        const session = accountRef.current;
        if (session !== null) await runSyncRef.current(session);
      },
    });
    likesSyncRef.current = handle;
    loadSession().then((session) => {
      if (session !== null) {
        setAccount(session);
        runSync(session).catch(() => {});
      }
    });
    return () => {
      handle.stop();
      likesSyncRef.current = null;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  async function downloadSong(dz: number, mapKey: string, meta?: { title?: string; artist?: string; cover?: string }) {
    const now = Date.now();
    if (now < dlCooldownUntil.current) {
      const secs = Math.ceil((dlCooldownUntil.current - now) / 1000);
      showToast(`Downloads paused (rate limited) — retry in ${secs}s`);
      return;
    }
    setDl((prev) => ({ ...prev, [mapKey]: { ...prev[mapKey], state: "working", progress: 0, ...meta } }));
    showToast("Downloading…");
    // wait for a slot (2 max) with ~2s spacing between starts
    let queuedShown = false;
    for (;;) {
      if (dlActive.current < 2) {
        const gap = 2000 - (Date.now() - dlLastStart.current);
        if (gap <= 0) break;
        if (!queuedShown) {
          queuedShown = true;
          setDl((prev) => ({ ...prev, [mapKey]: { ...prev[mapKey], state: "queued", progress: 0 } }));
        }
        await new Promise((r) => setTimeout(r, Math.min(gap, 500)));
        continue;
      }
      if (!queuedShown) {
        queuedShown = true;
        setDl((prev) => ({ ...prev, [mapKey]: { ...prev[mapKey], state: "queued", progress: 0 } }));
      }
      await new Promise((r) => setTimeout(r, 500));
    }
    if (queuedShown) {
      setDl((prev) => ({ ...prev, [mapKey]: { ...prev[mapKey], state: "working", progress: 0 } }));
    }
    dlActive.current++;
    dlLastStart.current = Date.now();
    try {
      const jobId = await enqueueDownload(dz);
      await waitForDownload(jobId, dz, (progress) =>
        setDl((prev) => ({ ...prev, [mapKey]: { ...prev[mapKey], state: "working", progress } }))
      );
      setDl((prev) => ({ ...prev, [mapKey]: { ...prev[mapKey], state: "done", progress: 100 } }));
      markDownloaded(dz);
      showToast("Downloaded");
      await refreshLibrary();
    } catch (e: unknown) {
      if (e instanceof AlreadyInLibraryError) {
        // The server already has this track: a previous attempt finished
        // after this client gave up (timeout, closed tab). That is the
        // success this retry was asking for, not a failure.
        setDl((prev) => ({ ...prev, [mapKey]: { ...prev[mapKey], state: "done", progress: 100 } }));
        markDownloaded(dz);
        showToast("Downloaded");
        await refreshLibrary();
        return;
      }
      const msg = e instanceof Error ? e.message : "download failed";
      if (/429|throttl|rate.?limit|sign.?in|bot/i.test(msg)) {
        dlCooldownUntil.current = Date.now() + 5 * 60 * 1000;
        showToast("The source is rate limiting requests. Pausing for a few minutes.");
      } else if (/extract|unsupported url|ejs|js runtime|challenge/i.test(msg)) {
        showToast("Download failed (extractor) — see Settings → Diagnostics");
      } else {
        showToast("Download failed");
      }
      setDl((prev) => ({ ...prev, [mapKey]: { ...prev[mapKey], state: "error", progress: 0 } }));
    } finally {
      dlActive.current = Math.max(0, dlActive.current - 1);
    }
  }

  function dlFor(mapKey: string): { state: DlState; progress: number } {
    return dl[mapKey] ?? { state: "idle", progress: 0 };
  }

  const libraryDz = useMemo(
    () =>
      new Set(
        library
          .map((t) => t.deezerId)
          .filter((d): d is number => typeof d === "number")
      ),
    [library]
  );

  /** Library rows to render: `pending` rows are inside their undo window —
   *  still on disk and in the DB, just hidden so the delete feels instant.
   *  Undo drops them from `pending` and they reappear untouched. */
  const visibleLibrary = useMemo(
    () => library.filter((t) => !pending.has(t.id)),
    [library, pending]
  );

  /** True when the song exists as a file: a library row, or its Deezer id
   *  is in the on-disk library or the persistent download registry (marks
   *  survive list re-renders and restarts). Deliberately does NOT read the
   *  live `dl` map: per-card "done" entries are never cleared on delete,
   *  so trusting them kept deleted songs looking Downloaded (and blocking
   *  re-download) until a reload. */
  function isDownloaded(song: Song): boolean {
    if (song.id.startsWith("db-")) return true;
    const dz = song.deezerId ?? dzOf(song);
    if (dz === null) return false;
    return libraryDz.has(dz) || downloadedDz.has(dz);
  }

  /** Cancel a song's pending real-delete, if any (Undo, or a re-delete). */
  function cancelDelete(id: string): void {
    const t = deleteTimers.current.get(id);
    if (t !== undefined) {
      window.clearTimeout(t);
      deleteTimers.current.delete(id);
    }
  }

  /** Delete a downloaded song, but only for real once the undo window
   *  closes. Until then the row is merely hidden (`pending`) and un-queued,
   *  so the file, DB row and caches are all still intact and Undo is a pure
   *  state rollback with nothing to re-download. */
  function deleteSong(song: Song) {
    const m = /^db-(\d+)$/.exec(song.id);
    if (m === null) return;
    const dbId = Number(m[1]);
    // Library rows are `db-<id>`, which dzOf never parses (it only reads
    // `dz-` ids) — dz used to be null here, so unmarkDownloaded/Undo's
    // markDownloaded silently no-opped and deleted songs stayed marked
    // Downloaded (localStorage registry) forever.
    const dz = song.deezerId ?? dzOf(song);

    // Re-deleting the same song: drop any earlier countdown first.
    cancelDelete(song.id);
    window.clearTimeout(toastTimer.current);
    setPending((p) => new Set(p).add(song.id));
    const st = store.getState();
    st.removeFromQueue(song.id);
    // deleted while playing: move on (or pause when nothing is left).
    // Re-read state after the removal — the snapshot above is pre-removal.
    if (activeTrack?.id === song.id) {
      const now = store.getState();
      const stillThere =
        now.queue.some((t) => t.id === song.id) ||
        now.library.some((t) => t.id === song.id);
      if (!stillThere) {
        if (now.queue.length + now.library.length === 0) {
          if (now.playing) now.toggle();
        } else {
          now.next(true);
        }
      }
    }

    showToast(`Deleted ${song.title}`, {
      timeoutMs: DELETE_UNDO_MS,
      undo: () => {
        cancelDelete(song.id);
        window.clearTimeout(toastTimer.current);
        setToast(null);
        setPending((p) => {
          const n = new Set(p);
          n.delete(song.id);
          return n;
        });
        if (dz !== null) markDownloaded(dz);
        // The server was never told about the delete, so the row is still
        // there — this refresh only heals any concurrent list change.
        void refreshLibrary();
        void refreshLikes();
      },
    });

    // The real removal is deferred until the undo window lapses. If the app
    // closes first the row simply stays — never a half-delete, never a file
    // removed while an Undo is still on screen.
    deleteTimers.current.set(
      song.id,
      window.setTimeout(() => {
        deleteTimers.current.delete(song.id);
        void hardDelete();
      }, DELETE_UNDO_MS)
    );

    async function hardDelete() {
      try {
        await deleteTrack(dbId);
      } catch (e) {
        // "already gone" is success (double delete). Any other failure means
        // the row survived, so restore it instead of showing a phantom
        // deleted song.
        if (!(e instanceof Error && e.message === "already gone")) {
          setPending((p) => {
            const n = new Set(p);
            n.delete(song.id);
            return n;
          });
          showToast("Delete failed");
          return;
        }
      }
      if (dz !== null) unmarkDownloaded(dz);
      await refreshLibrary();
      await refreshLikes();
      setPending((p) => {
        const n = new Set(p);
        n.delete(song.id);
        return n;
      });
    }
  }

  function cardFor(
    song: Song,
    downloadableDz: number | null,
    mapKey: string,
    onPlay: () => void,
    active = false,
    swipe: SwipeLeftKind = "download"
  ) {
    const key = likeKeyFor(song);
    const d = dlFor(mapKey);
    const downloaded = isDownloaded(song);
    const onDownloadNow = () => {
      if (downloadableDz !== null) downloadSong(downloadableDz, mapKey, { title: song.title, artist: song.artist, cover: song.coverUrl });
    };
    return (
      <SongCard
        key={song.id}
        song={song}
        downloadableDz={downloadableDz}
        liked={key !== null && likes.has(key)}
        dl={d.state}
        dlProgress={d.progress}
        downloaded={downloaded}
        active={active}
        resolving={
          resolving &&
          resolvingDz !== null &&
          song.id === `dz-${resolvingDz}`
        }
        swipeLeft={swipe}
        onToggleLike={() => toggleLike(song)}
        onDownload={onDownloadNow}
        onDelete={swipe === "delete" ? () => void deleteSong(song) : null}
        onSwipeLeft={
          swipe === "delete"
            ? () => void deleteSong(song)
            : swipe === "like"
              ? () => toggleLike(song)
              : onDownloadNow
        }
        onAddToQueue={() => addToQueue(song)}
        onPlay={onPlay}
        localOnly={isLocalOnly(song)}
      />
    );
  }

  const likedSongs: Song[] = likedRows.map((r) =>
    r.key.startsWith("dz:")
      ? {
          id: `dz-${r.key.slice(3)}`,
          title: r.title,
          artist: r.artist,
          album: r.album,
          duration: 0,
          coverUrl: r.cover,
          streamUrl: "",
          deezerId: Number(r.key.slice(3)) || null,
        }
      : (
          library.find((t) => t.id === `db-${r.key.slice(3)}`) ?? {
            id: r.key,
            title: r.title,
            artist: r.artist,
            album: r.album,
            duration: 0,
            coverUrl: r.cover,
            streamUrl: "",
            deezerId: null,
          }
        )
  );

  /** Now-playing download state (sheet + desktop sidebar share it): the
   *  active track has no list row, so derive progress + persistence here.
   *  Membership is checked against the live library, not the `db-` id
   *  prefix: a deleted track keeps its id, and the prefix would keep
   *  claiming "Downloaded" after the row (and file) were removed. */
  const activeDz = activeTrack !== undefined ? dzOf(activeTrack) : null;
  const activeDlKey = activeTrack !== undefined ? `np-${activeTrack.id}` : "";
  const activeDlState = activeTrack !== undefined ? dl[activeDlKey]?.state : undefined;
  const activeDownloading = activeDlState === "working" || activeDlState === "queued";

  const dlEntries = Object.values(dl);
  const dlActiveItems = dlEntries.filter((d) => d.state === "working" || d.state === "queued");
  const downloadCount = dlActiveItems.length;
  const downloadProgress =
    downloadCount > 0
      ? dlActiveItems.reduce((sum, d) => sum + d.progress, 0) / downloadCount
      : 0;
  const activeDownloads = dlActiveItems.map((d) => ({
    title: d.title ?? "Unknown",
    artist: d.artist ?? "",
    cover: d.cover,
    progress: d.progress,
    state: d.state,
  }));

  const activeDownloaded =
    activeTrack !== undefined &&
    (library.some((t) => t.id === activeTrack.id) ||
      (activeDz !== null && (libraryDz.has(activeDz) || downloadedDz.has(activeDz))));

  // A failed desktop sidecar launch is a different problem from being
  // offline, and the fix is different (reinstall/update vs. reconnect).
  const backendOffline =
    backendIssue === null
      ? null
      : {
          title: "The music service didn't start",
          body: "Songnest's local backend isn't running. Reinstall the latest version, then retry.",
          detail: `${backendIssue.message} ${backendIssue.detail}`,
        };

  if (isAuthRoute) {
    return (
      <MotionConfig reducedMotion="user">
        <AuthPage
          onAuthed={handleAuthed}
          onBack={() => {
            window.location.hash = "";
            setIsAuthRoute(false);
          }}
        />
      </MotionConfig>
    );
  }

return (
    <MotionConfig reducedMotion="user">
    <div className="flex h-dvh flex-col overflow-hidden bg-background">
      {/* Desktop header */}
      <Header
        theme={theme}
        onPickTheme={setTheme}
        query={query}
        onQueryChange={setQuery}
        onSubmitSearch={() => {
          runSearch();
          go("search");
        }}
        onPickSuggest={pickSuggest}
        onClearSearch={() => {
          setQuery("");
          setHits([]);
          setSearchFailed(false);
        }}
        onOpenDiagnostics={() => go("diagnostics")}
        accountEmail={account?.email ?? null}
        onOpenAccount={handleOpenAccount}
        className="hidden md:flex"
        page={page}
        downloadCount={downloadCount}
        downloadProgress={downloadProgress}
        activeDownloads={activeDownloads}
      />

      {/* Mobile header */}
      <MobileHeader
        page={page}
        onNavigate={go}
        query={query}
        onQueryChange={setQuery}
        onSubmitSearch={() => {
          runSearch();
          go("search");
        }}
        onPickSuggest={pickSuggest}
        onClearSearch={() => {
          setQuery("");
          setHits([]);
          setSearchFailed(false);
        }}
        onOpenSettings={() => setSettingsOpen(true)}
        onOpenSearch={() => {
          runSearch();
          go("search");
        }}
        downloadCount={downloadCount}
        downloadProgress={downloadProgress}
        activeDownloads={activeDownloads}
        className="md:hidden"
      />

      <div className="flex min-h-0 flex-1">
        {/* Desktop sidebar */}
        <div className="hidden md:block">
          <Sidebar
            page={page}
            onNavigate={go}
            libraryCount={library.length}
            likedCount={likes.size}
            playlistCount={playlists.length}
            accountEmail={account?.email ?? null}
            onOpenAccount={handleOpenAccount}
          />
        </div>

        {/* Main content */}
        <CustomScroller
          scrollRef={mainRef}
          fillet
          onTouchStart={onTouchStart}
          onTouchMove={onTouchMove}
          onTouchEnd={onTouchEnd}
          className="space-y-6 md:p-4 md:sm:p-6 max-md:pt-[var(--top-bar-h,0px)] pb-[calc(var(--bottom-bars-h,0px)+env(safe-area-inset-bottom)+4px)]"
        >
          {dlStatus?.health === "outdated" && (
            <div className="flex items-center gap-3 rounded-2xl border border-border/40 bg-background/60 px-4 py-3 text-sm backdrop-blur-xl md:mx-4">
              <span className="flex-1 text-muted-foreground">
                Downloader needs an update.
              </span>
              <button
                type="button"
                onClick={async () => {
                  try {
                    const s = await postDownloaderUpdate();
                    setDlStatus(s);
                    if (s.update_outcome !== undefined && s.update_outcome !== null) {
                      showToast(s.update_outcome);
                    } else if (s.health === "ok" || s.health === "Ok") {
                      showToast("Downloader updated");
                    } else if (s.last_error !== "") {
                      showToast(s.last_error);
                    } else {
                      showToast(`Update finished — still ${s.health}`);
                    }
                  } catch {
                    showToast("Update failed");
                  }
                }}
                className="rounded-full bg-primary px-3 py-1 text-xs font-medium text-primary-foreground"
              >
                Update
              </button>
            </div>
          )}
          {dlStatus?.health === "rate_limited" && (
            <div className="flex items-center gap-3 rounded-2xl border border-border/40 bg-background/60 px-4 py-3 text-sm backdrop-blur-xl md:mx-4">
              <span className="flex-1 text-muted-foreground">
                The source is rate limiting requests — streaming and downloads may
                fail. Signing in with YouTube usually fixes it.
              </span>
              <button
                type="button"
                onClick={() => go("diagnostics")}
                className="rounded-full bg-primary px-3 py-1 text-xs font-medium text-primary-foreground"
              >
                Fix
              </button>
            </div>
          )}
          {dlStatus?.health === "js_runtime_missing" && (
            <div className="flex items-center gap-3 rounded-2xl border border-border/40 bg-background/60 px-4 py-3 text-sm backdrop-blur-xl md:mx-4">
              <span className="flex-1 text-muted-foreground">
                A JavaScript runtime is needed — install Deno or Node 22+, then
                re-check.
              </span>
              <button
                type="button"
                onClick={() => go("diagnostics")}
                className="rounded-full bg-primary px-3 py-1 text-xs font-medium text-primary-foreground"
              >
                Details
              </button>
            </div>
          )}
          {page === "search" && (
            <section className="space-y-5 md:mx-4">
              {searching ? (
                <div className="space-y-2 motion-reduce:animate-none" aria-hidden>
                  <div className="h-16 animate-pulse rounded-[15px] bg-muted" />
                  <div className="h-16 animate-pulse rounded-[15px] bg-muted" />
                </div>
              ) : hits.length === 0 && albumHits.length === 0 ? (
                searchFailed || health === null ? (
                  <OfflineState
                    title={backendOffline?.title}
                    body={backendOffline?.body}
                    detail={
                      backendOffline?.detail ??
                      (query.trim() === ""
                        ? undefined
                        : `No reply for "${query.trim()}".`)
                    }
                    onRetry={() => runSearch()}
                  />
                ) : query.trim() === "" ? (
                  <EmptyState
                    icon={SearchX}
                    variant="inline"
                    title="Search for a song or artist"
                    body="Results land here — try a title, artist, or album."
                  />
                ) : (
                  <EmptyState
                    icon={SearchX}
                    variant="inline"
                    title="No results"
                    body={`Nothing matched "${query.trim()}" — check the spelling or try another song.`}
                  />
                )
              ) : previewAlbum !== null ? (
                <div className="space-y-5">
                  <div className="flex items-center gap-2">
                    <button
                      type="button"
                      onClick={() => setPreviewAlbum(null)}
                      className="flex h-9 w-9 flex-shrink-0 items-center justify-center rounded-full text-muted-foreground hover:bg-foreground/5 hover:text-foreground"
                      aria-label="Back to search"
                    >
                      <ArrowLeft className="h-5 w-5" />
                    </button>
                    <span className="text-xs font-medium uppercase tracking-[0.2em] text-muted-foreground">
                      Album
                    </span>
                  </div>
                  <div className="flex flex-col gap-4 sm:flex-row sm:items-end">
                    <div className="flex h-36 w-36 flex-shrink-0 items-center justify-center overflow-hidden rounded-2xl bg-gradient-to-br from-foreground/25 via-foreground/10 to-transparent shadow-lg sm:h-48 sm:w-48">
                      {previewAlbum.cover !== "" ? (
                        <img src={previewAlbum.cover} alt={previewAlbum.title} className="h-full w-full object-cover" />
                      ) : (
                        <Disc3 className="h-12 w-12 text-muted-foreground" />
                      )}
                    </div>
                    <div className="min-w-0 flex-1 space-y-1.5">
                      <h2 className="truncate text-2xl font-bold text-foreground sm:text-3xl">
                        {previewAlbum.title}
                      </h2>
                      <p className="text-sm text-muted-foreground">
                        {previewAlbum.artist}
                        {previewAlbum.nb_tracks > 0 && (
                          <> &middot; {previewAlbum.nb_tracks} {previewAlbum.nb_tracks === 1 ? "song" : "songs"}</>
                        )}
                      </p>
                      <div className="flex items-center gap-2 pt-2">
                        <button
                          type="button"
                          disabled={albumDl[previewAlbum.id] === "working" || previewTracks.length === 0}
                          onClick={() => void downloadAlbum(previewAlbum)}
                          className="flex items-center gap-2 rounded-full bg-primary px-5 py-2.5 text-sm font-semibold text-primary-foreground shadow-sm transition-transform active:scale-95 disabled:opacity-40"
                        >
                          {albumDl[previewAlbum.id] === "working" ? (
                            <Loader2 className="h-4 w-4 animate-spin" />
                          ) : (
                            <Download className="h-4 w-4" />
                          )}
                          {albumDl[previewAlbum.id] === "working" ? "Downloading..." : "Download album"}
                        </button>
                        <button
                          type="button"
                          disabled={previewTracks.length === 0}
                          onClick={() => {
                            if (previewTracks.length === 0) return;
                            playHit(previewTracks[0]);
                            for (let i = 1; i < previewTracks.length; i++) {
                              const s = hitToSong(previewTracks[i]);
                              store.getState().enqueue(s);
                            }
                            showToast(`Playing ${previewAlbum.title}`);
                          }}
                          className="flex h-10 w-10 items-center justify-center rounded-full text-muted-foreground transition-colors hover:bg-foreground/5 hover:text-foreground disabled:opacity-40"
                          aria-label="Play album"
                        >
                          <Play className="h-5 w-5 fill-current" />
                        </button>
                      </div>
                    </div>
                  </div>
                  {previewLoading ? (
                    <div className="space-y-2" aria-hidden>
                      <div className="h-16 animate-pulse rounded-[15px] bg-muted" />
                      <div className="h-16 animate-pulse rounded-[15px] bg-muted" />
                      <div className="h-16 animate-pulse rounded-[15px] bg-muted" />
                    </div>
                  ) : (
                    <div className={songListClass}>
                      <AnimatePresence initial={false}>
                        {previewTracks.map((h) => {
                          const s = hitToSong(h);
                          const k = `album-trk-dz:${h.dz}`;
                          return (
                            <Anim key={k} id={k}>
                              {cardFor(
                                s,
                                h.dz,
                                k,
                                () => playHit(h),
                                false,
                                isDownloaded(s) ? "like" : "download"
                              )}
                            </Anim>
                          );
                        })}
                      </AnimatePresence>
                    </div>
                  )}
                </div>
              ) : (
                <>
                  {albumHits.length > 0 && (
                    <div className="space-y-3">
                      <h2 className="text-lg font-semibold text-foreground">Albums</h2>
                      <div className="grid grid-cols-[repeat(auto-fill,minmax(150px,1fr))] gap-3">
                        {albumHits.map((a) => (
                          <button
                            key={`album-${a.id}`}
                            type="button"
                            onClick={() => void openAlbumPreview(a)}
                            className="group flex flex-col overflow-hidden rounded-2xl bg-foreground/[0.04] p-3 text-left transition-colors hover:bg-foreground/[0.08]"
                          >
                            <span className="relative mb-3 flex aspect-square w-full items-center justify-center overflow-hidden rounded-xl bg-gradient-to-br from-foreground/25 via-foreground/10 to-transparent">
                              {a.cover !== "" ? (
                                <img
                                  src={a.cover}
                                  alt=""
                                  className="h-full w-full object-cover"
                                  loading="lazy"
                                />
                              ) : (
                                <Disc3 className="h-8 w-8 text-muted-foreground" />
                              )}
                              <span className="absolute inset-0 flex items-center justify-center bg-background/45 opacity-0 transition-opacity group-hover:opacity-100">
                                <Play className="h-7 w-7 fill-foreground text-foreground" />
                              </span>
                            </span>
                            <span className="truncate text-sm font-semibold text-foreground">
                              {a.title}
                            </span>
                            <span className="text-xs text-muted-foreground">
                              {a.artist}
                            </span>
                            {a.nb_tracks > 0 && (
                              <span className="text-xs text-muted-foreground">
                                {a.nb_tracks} {a.nb_tracks === 1 ? "song" : "songs"}
                              </span>
                            )}
                          </button>
                        ))}
                      </div>
                    </div>
                  )}
                  {hits.length > 0 && (
                    <div className="space-y-3">
                      {albumHits.length > 0 && (
                        <h2 className="text-lg font-semibold text-foreground">Songs</h2>
                      )}
                      <div className={songListClass}>
                        <AnimatePresence initial={false}>
                          {hits.map((h) => {
                            const s = hitToSong(h);
                            const k = `hit-dz:${h.dz}`;
                            return (
                              <Anim key={k} id={k}>
                                {cardFor(
                                  s,
                                  h.dz,
                                  k,
                                  () => playHit(h),
                                  false,
                                  isDownloaded(s) ? "like" : "download"
                                )}
                              </Anim>
                            );
                          })}
                        </AnimatePresence>
                      </div>
                    </div>
                  )}
                </>
              )}
            </section>
          )}

          <AnimatePresence mode="wait" initial={false}>
            <motion.div
              key={page}
              initial={{ opacity: 0, x: reduceMotion ? 0 : 20 }}
              animate={{ opacity: 1, x: 0 }}
              exit={{ opacity: 0, x: reduceMotion ? 0 : -20, transition: { duration: 0.1 } }}
              transition={{ duration: 0.18 }}
              className="space-y-6"
            >
          {page === "home" && (
            <section className="space-y-3 md:mx-4">
              {suggestions.length === 0 ? (
                loadError !== null || health === null ? (
                  <OfflineState
                    title={backendOffline?.title}
                    body={backendOffline?.body}
                    detail={backendOffline?.detail ?? loadError ?? undefined}
                    onRetry={() => {
                      refreshLibrary();
                      fetchHealth()
                        .then(setHealth)
                        .catch(() => setHealth(null));
                    }}
                  />
                ) : (
                  <EmptyState
                    icon={Disc3}
                    variant="inline"
                    title="Nothing suggested yet"
                    body="New picks appear here once the server responds."
                  />
                )
              ) : (
                <>
                  <div className="flex justify-end">
                    <ViewToggle view={songView} onToggle={toggleSongView} />
                  </div>
                  <div className={songListClass}>
                    <AnimatePresence initial={false}>
                      {suggestions.map((h) => {
                        const s = hitToSong(h);
                        const k = `sug-dz:${h.dz}`;
                        return (
                          <Anim key={k} id={k}>
                            {cardFor(
                              s,
                              h.dz,
                              k,
                              () => playHit(h),
                              false,
                              isDownloaded(s) ? "like" : "download"
                            )}
                          </Anim>
                        );
                      })}
                    </AnimatePresence>
                  </div>
                </>
              )}
            </section>
          )}

          {page === "home" && suggestedAlbums.length > 0 && (
            <section className="space-y-3 md:mx-4">
              <div className="flex items-center justify-between">
                <h2 className="text-xl font-semibold text-foreground">
                  New albums
                </h2>
                <button
                  type="button"
                  onClick={() => go("albums")}
                  className="text-sm font-medium text-primary underline hover:text-primary/90"
                >
                  Your albums
                </button>
              </div>
              <div className="grid grid-cols-[repeat(auto-fill,minmax(150px,1fr))] gap-3">
                {suggestedAlbums.map((a) => {
                  const state = albumDl[a.id];
                  return (
                    <button
                      key={a.id}
                      type="button"
                      onClick={() => void downloadAlbum(a)}
                      disabled={state === "working"}
                      className="group flex flex-col overflow-hidden rounded-2xl bg-foreground/[0.04] p-3 text-left transition-colors hover:bg-foreground/[0.08] disabled:opacity-70"
                    >
                      <span className="relative mb-3 flex aspect-square w-full items-center justify-center overflow-hidden rounded-xl bg-gradient-to-br from-foreground/25 via-foreground/10 to-transparent">
                        {a.cover !== "" ? (
                          <img
                            src={a.cover}
                            alt=""
                            className="h-full w-full object-cover"
                            loading="lazy"
                          />
                        ) : (
                          <Disc3 className="h-8 w-8 text-muted-foreground" />
                        )}
                        <span className="absolute inset-0 flex items-center justify-center bg-background/45 opacity-0 transition-opacity group-hover:opacity-100">
                          {state === "working" ? (
                            <Loader2 className="h-7 w-7 animate-spin text-foreground" />
                          ) : (
                            <Download className="h-7 w-7 text-foreground" />
                          )}
                        </span>
                      </span>
                      <span className="truncate text-sm font-semibold text-foreground">
                        {a.title}
                      </span>
                      <span className="truncate text-xs text-muted-foreground">
                        {a.artist}
                      </span>
                      <span className="text-xs text-muted-foreground">
                        {state === "working"
                          ? "Downloading…"
                          : "Tap to download album"}
                      </span>
                    </button>
                  );
                })}
              </div>
            </section>
          )}

          {page === "home" && trendingPlaylists.length > 0 && (
            <section className="space-y-3 md:mx-4">
              <div className="flex items-center justify-between">
                <h2 className="text-xl font-semibold text-foreground">
                  Trending playlists
                </h2>
                <span className="text-sm text-muted-foreground">
                  From Deezer charts
                </span>
              </div>
              <div className="grid grid-cols-[repeat(auto-fill,minmax(150px,1fr))] gap-3">
                {trendingPlaylists.map((p) => (
                  <button
                    key={p.id}
                    type="button"
                    onClick={() => void playTrendingPlaylist(p)}
                    className="group flex flex-col overflow-hidden rounded-2xl bg-foreground/[0.04] p-3 text-left transition-colors hover:bg-foreground/[0.08]"
                  >
                    <span className="relative mb-3 flex aspect-square w-full items-center justify-center overflow-hidden rounded-xl bg-gradient-to-br from-foreground/25 via-foreground/10 to-transparent">
                      {p.cover !== "" ? (
                        <img
                          src={p.cover}
                          alt=""
                          className="h-full w-full object-cover"
                          loading="lazy"
                        />
                      ) : (
                        <ListMusic className="h-8 w-8 text-muted-foreground" />
                      )}
                      <span className="absolute inset-0 flex items-center justify-center bg-background/45 opacity-0 transition-opacity group-hover:opacity-100">
                        <Play className="h-7 w-7 fill-foreground text-foreground" />
                      </span>
                    </span>
                    <span className="truncate text-sm font-semibold text-foreground">
                      {p.title}
                    </span>
                    <span className="truncate text-xs text-muted-foreground">
                      {p.creator !== "" ? p.creator : "Deezer"}
                    </span>
                    <span className="text-xs text-muted-foreground">
                      {p.track_count}{" "}
                      {p.track_count === 1 ? "song" : "songs"}
                    </span>
                  </button>
                ))}
              </div>
            </section>
          )}

          {page === "library" && (
            <section className="space-y-5 md:mx-4">
              <div className="flex items-center justify-between gap-3">
                <h1 className="text-2xl font-bold tracking-tight text-foreground">
                  Your Library
                </h1>
                <ViewToggle view={songView} onToggle={toggleSongView} />
                <div className="relative">
                  <button
                    type="button"
                    onClick={() => setLibraryPlusOpen(!libraryPlusOpen)}
                    aria-label="Add to library"
                    className={
                      "flex h-9 w-9 items-center justify-center rounded-full transition-colors " +
                      (libraryPlusOpen
                        ? "bg-primary text-primary-foreground rotate-45"
                        : "bg-foreground text-background hover:bg-foreground/90")
                    }
                  >
                    <Plus className="h-5 w-5 transition-transform duration-200" />
                  </button>
                  <AnimatePresence>
                    {libraryPlusOpen && (
                      <>
                        <motion.div
                          key="lib-plus-backdrop"
                          initial={{ opacity: 0 }}
                          animate={{ opacity: 1 }}
                          exit={{ opacity: 0 }}
                          className="fixed inset-0 z-[100]"
                          onClick={() => setLibraryPlusOpen(false)}
                        />
                        <motion.div
                          key="lib-plus-menu"
                          initial={{ opacity: 0, y: -8, scale: 0.95 }}
                          animate={{ opacity: 1, y: 0, scale: 1 }}
                          exit={{ opacity: 0, y: -4, scale: 0.97 }}
                          transition={{ type: "spring", stiffness: 500, damping: 30 }}
                          className="absolute right-0 top-full z-[110] mt-2 w-52 overflow-hidden rounded-2xl border border-border/50 bg-background/95 shadow-[0_16px_48px_rgba(0,0,0,0.3)] backdrop-blur-xl"
                        >
                          <button
                            type="button"
                            onClick={() => { setLibraryPlusOpen(false); setShowCreatePlaylist(true); }}
                            className="flex w-full items-center gap-3 px-4 py-3 text-sm font-medium text-foreground hover:bg-foreground/[0.06] active:bg-foreground/10"
                          >
                            <div className="flex h-8 w-8 items-center justify-center rounded-full bg-primary/15 text-primary">
                              <ListMusic className="h-4 w-4" />
                            </div>
                            Create Playlist
                          </button>
                          <div className="mx-3 h-px bg-border/40" />
                          <button
                            type="button"
                            onClick={() => { setLibraryPlusOpen(false); setShowSpotifyImport(true); }}
                            className="flex w-full items-center gap-3 px-4 py-3 text-sm font-medium text-foreground hover:bg-foreground/[0.06] active:bg-foreground/10"
                          >
                            <div className="flex h-8 w-8 items-center justify-center rounded-full bg-emerald-500/15 text-emerald-500">
                              <Download className="h-4 w-4" />
                            </div>
                            Import from Spotify
                          </button>
                        </motion.div>
                      </>
                    )}
                  </AnimatePresence>
                </div>
              </div>

              {loadError !== null ? (
                <OfflineState
                  title={backendOffline?.title}
                  body={backendOffline?.body}
                  detail={backendOffline?.detail ?? loadError}
                  onRetry={() => {
                    refreshLibrary();
                    fetchHealth()
                      .then(setHealth)
                      .catch(() => setHealth(null));
                  }}
                />
              ) : visibleLibrary.length + playlists.length + albumGroups.length + likedSongs.length === 0 ? (
                <EmptyState
                  icon={Library}
                  variant="inline"
                  title="Your library is empty"
                  body="Download songs or create a playlist to fill it up."
                />
              ) : (
                <>
                  {songView === "grid" ? (
                    <div className="grid grid-cols-[repeat(auto-fill,minmax(150px,1fr))] gap-3">
                      {likedSongs.length > 0 && (
                        <button
                          type="button"
                          onClick={() => go("liked")}
                          className="group flex flex-col overflow-hidden rounded-2xl bg-foreground/[0.04] p-3 text-left transition-colors hover:bg-foreground/[0.08]"
                        >
                          <span className="relative mb-3 flex aspect-square w-full items-center justify-center overflow-hidden rounded-xl bg-gradient-to-br from-purple-600 via-blue-500 to-teal-400">
                            <Heart className="h-8 w-8 fill-white text-white" />
                            <span className="absolute inset-0 flex items-center justify-center bg-background/45 opacity-0 transition-opacity group-hover:opacity-100">
                              <Play className="h-7 w-7 fill-foreground text-foreground" />
                            </span>
                          </span>
                          <span className="truncate text-sm font-semibold text-foreground">
                            Liked Songs
                          </span>
                          <span className="text-xs text-muted-foreground">
                            {likedSongs.length} {likedSongs.length === 1 ? "song" : "songs"}
                          </span>
                        </button>
                      )}
                      {playlists.map((p) => (
                        <button
                          key={`pl-${p.id}`}
                          type="button"
                          onClick={() => {
                            go("playlists");
                            void openPlaylistDetail(p.id);
                          }}
                          className="group flex flex-col overflow-hidden rounded-2xl bg-foreground/[0.04] p-3 text-left transition-colors hover:bg-foreground/[0.08]"
                        >
                          <span className="relative mb-3 flex aspect-square w-full items-center justify-center overflow-hidden rounded-xl bg-gradient-to-br from-primary/20 via-foreground/10 to-transparent">
                            {p.cover !== "" ? (
                              <img
                                src={p.cover}
                                alt=""
                                className="h-full w-full object-cover"
                                loading="lazy"
                              />
                            ) : (
                              <ListMusic className="h-8 w-8 text-muted-foreground" />
                            )}
                            <span className="absolute inset-0 flex items-center justify-center bg-background/45 opacity-0 transition-opacity group-hover:opacity-100">
                              <Play className="h-7 w-7 fill-foreground text-foreground" />
                            </span>
                          </span>
                          <span className="truncate text-sm font-semibold text-foreground">
                            {p.name}
                          </span>
                          <span className="text-xs text-muted-foreground">
                            Playlist · {p.track_count} {p.track_count === 1 ? "song" : "songs"}
                          </span>
                        </button>
                      ))}
                      {albumGroups.map((a) => (
                        <button
                          key={a.key}
                          type="button"
                          onClick={() => onOpenAlbum(a)}
                          className="group flex flex-col overflow-hidden rounded-2xl bg-foreground/[0.04] p-3 text-left transition-colors hover:bg-foreground/[0.08]"
                        >
                          <span className="relative mb-3 flex aspect-square w-full items-center justify-center overflow-hidden rounded-xl bg-gradient-to-br from-foreground/25 via-foreground/10 to-transparent">
                            {a.cover !== "" ? (
                              <img
                                src={a.cover}
                                alt=""
                                className="h-full w-full object-cover"
                                loading="lazy"
                              />
                            ) : (
                              <Disc3 className="h-8 w-8 text-muted-foreground" />
                            )}
                            <span className="absolute inset-0 flex items-center justify-center bg-background/45 opacity-0 transition-opacity group-hover:opacity-100">
                              <Play className="h-7 w-7 fill-foreground text-foreground" />
                            </span>
                          </span>
                          <span className="truncate text-sm font-semibold text-foreground">
                            {a.name}
                          </span>
                          <span className="text-xs text-muted-foreground">
                            {a.artist}
                          </span>
                          <span className="text-xs text-muted-foreground">
                            {a.songs.length} {a.songs.length === 1 ? "song" : "songs"}
                          </span>
                        </button>
                      ))}
                    </div>
                  ) : (
                    <div className="space-y-1">
                      {likedSongs.length > 0 && (
                        <button
                          type="button"
                          onClick={() => go("liked")}
                          className="group flex w-full items-center gap-3 rounded-lg p-2 text-left transition-colors hover:bg-foreground/[0.06]"
                        >
                          <span className="relative flex h-12 w-12 flex-shrink-0 items-center justify-center overflow-hidden rounded-md bg-gradient-to-br from-purple-600 via-blue-500 to-teal-400">
                            <Heart className="h-5 w-5 fill-white text-white" />
                          </span>
                          <span className="min-w-0 flex-1">
                            <span className="block truncate text-sm font-medium text-foreground">
                              Liked Songs
                            </span>
                            <span className="mt-0.5 block truncate text-xs text-muted-foreground">
                              {likedSongs.length} {likedSongs.length === 1 ? "song" : "songs"}
                            </span>
                          </span>
                        </button>
                      )}
                      {playlists.map((p) => (
                        <LibraryRow
                          key={`pl-${p.id}`}
                          cover={p.cover}
                          title={p.name}
                          subtitle={`Playlist · ${p.track_count} ${
                            p.track_count === 1 ? "song" : "songs"
                          }`}
                          fallback={
                            <ListMusic className="h-5 w-5 text-muted-foreground" />
                          }
                          onOpen={() => {
                            go("playlists");
                            void openPlaylistDetail(p.id);
                          }}
                        />
                      ))}
                      {albumGroups.map((a) => (
                        <LibraryRow
                          key={a.key}
                          cover={a.cover}
                          title={a.name}
                          subtitle={`Album · ${a.artist} · ${a.songs.length} ${
                            a.songs.length === 1 ? "song" : "songs"
                          }`}
                          fallback={
                            <Disc3 className="h-5 w-5 text-muted-foreground" />
                          }
                          onOpen={() => onOpenAlbum(a)}
                        />
                      ))}
                    </div>
                  )}

                  {visibleLibrary.length > 0 && (
                    <>
                      <div className="flex items-center gap-3 pt-2">
                        <h2 className="min-w-0 flex-1 text-lg font-semibold text-foreground">
                          Downloads
                          <span className="ml-2 text-sm font-normal text-muted-foreground">
                            {visibleLibrary.length}
                          </span>
                        </h2>
                        <ViewToggle view={songView} onToggle={toggleSongView} />
                        <button
                          type="button"
                          onClick={() => {
                            const shuffled = [...visibleLibrary].sort(
                              () => Math.random() - 0.5
                            );
                            if (shuffled.length === 0) return;
                            const [first, ...rest] = shuffled;
                            playSong(first);
                            for (const s of rest) store.getState().enqueue(s);
                            showToast(`Shuffling ${shuffled.length} songs`);
                          }}
                          className="flex h-9 w-9 items-center justify-center rounded-full text-muted-foreground hover:bg-foreground/5 hover:text-foreground"
                          aria-label="Shuffle all"
                        >
                          <Shuffle className="h-5 w-5" />
                        </button>
                        <button
                          type="button"
                          onClick={() => {
                            if (visibleLibrary.length === 0) return;
                            const [first, ...rest] = visibleLibrary;
                            playSong(first);
                            for (const s of rest) store.getState().enqueue(s);
                          }}
                          className="flex items-center gap-2 rounded-full bg-primary px-4 py-2 text-sm font-semibold text-primary-foreground shadow-sm transition-transform active:scale-95"
                        >
                          <Play className="h-4 w-4 fill-current" />
                          Play
                        </button>
                      </div>
                      <div className={songListClass}>
                        <AnimatePresence initial={false}>
                          {visibleLibrary.map((t) => (
                            <Anim key={`lib-${t.id}`} id={`lib-${t.id}`}>
                              {cardFor(
                                t,
                                null,
                                `lib-${t.id}`,
                                () => playSong(t),
                                t.id === activeTrack?.id,
                                "delete"
                              )}
                            </Anim>
                          ))}
                        </AnimatePresence>
                      </div>
                    </>
                  )}
                </>
              )}
            </section>
          )}

          {page === "liked" && (
            <section className="space-y-5 md:mx-4">
              {likedSongs.length === 0 ? (
                <EmptyState
                  icon={Heart}
                  variant="inline"
                  title="Nothing liked yet"
                  body="Use ⋯ → Like on any song and it lands here."
                />
              ) : (
                <>
                  <div className="flex items-center gap-4">
                    <div className="flex h-16 w-16 flex-shrink-0 items-center justify-center rounded-xl bg-gradient-to-br from-purple-600 via-blue-500 to-teal-400 shadow-md">
                      <Heart className="h-7 w-7 fill-white text-white" />
                    </div>
                    <div className="min-w-0 flex-1">
                      <h2 className="text-lg font-bold text-foreground">Liked Songs</h2>
                      <p className="text-sm text-muted-foreground">
                        {likedSongs.length}{" "}
                        {likedSongs.length === 1 ? "song" : "songs"}
                      </p>
                    </div>
                    <ViewToggle view={songView} onToggle={toggleSongView} />
                    <button
                      type="button"
                      onClick={() => {
                        const shuffled = [...likedSongs].sort(
                          () => Math.random() - 0.5
                        );
                        if (shuffled.length === 0) return;
                        const [first, ...rest] = shuffled;
                        playSong(first);
                        for (const s of rest) store.getState().enqueue(s);
                        showToast(`Shuffling ${shuffled.length} liked songs`);
                      }}
                      className="flex h-9 w-9 items-center justify-center rounded-full text-muted-foreground hover:bg-foreground/5 hover:text-foreground"
                      aria-label="Shuffle liked songs"
                    >
                      <Shuffle className="h-5 w-5" />
                    </button>
                    <button
                      type="button"
                      onClick={() => {
                        if (likedSongs.length === 0) return;
                        const [first, ...rest] = likedSongs;
                        playSong(first);
                        for (const s of rest) store.getState().enqueue(s);
                      }}
                      className="flex items-center gap-2 rounded-full bg-primary px-4 py-2 text-sm font-semibold text-primary-foreground shadow-sm transition-transform active:scale-95"
                    >
                      <Play className="h-4 w-4 fill-current" />
                      Play
                    </button>
                  </div>
                  <div className={songListClass}>
                    <AnimatePresence initial={false}>
                      {likedSongs.map((t) => {
                        const k = `liked-${t.id}`;
                        return (
                          <Anim key={k} id={k}>
                            {cardFor(
                              t,
                              dzOf(t),
                              k,
                              () => playSong(t),
                              t.id === activeTrack?.id,
                              isDownloaded(t) ? "like" : "download"
                            )}
                          </Anim>
                        );
                      })}
                    </AnimatePresence>
                  </div>
                </>
              )}
            </section>
          )}

          {page === "playlists" && (
            <div className="md:mx-4">
              <PlaylistsPage
                playlists={playlists}
                playlist={openPlaylist}
                loading={playlistLoading}
                onOpen={(id) => void openPlaylistDetail(id)}
                onBack={() => setOpenPlaylist(null)}
                onCreate={async (name) => {
                  const p = await createPlaylist({ name });
                  await refreshPlaylists();
                  showToast(`Created ${p.name}`);
                }}
                onDelete={(id) => void handleDeletePlaylist(id)}
                onPlayAll={(songs) => {
                  if (songs.length === 0) return;
                  const [first, ...rest] = songs;
                  playSong(first);
                  for (const s of rest) {
                    store.getState().enqueue(s);
                  }
                  if (songs.length > 1) showToast(`Playing ${songs.length} songs`);
                }}
                onRemove={
                  openPlaylist
                    ? (key) => void handleRemoveFromPlaylist(openPlaylist.id, key)
                    : undefined
                }
                songFor={playlistTrackToSong}
                activeId={activeTrack?.id}
                songView={songView}
                onToggleView={toggleSongView}
                renderSong={(song, mapKey, active) =>
                  cardFor(
                    song,
                    dzOf(song),
                    mapKey,
                    () => playSong(song),
                    active,
                    "like"
                  )
                }
              />
            </div>
          )}

          {page === "lyrics" && (
            <div className="md:mx-4">
              <LyricsPage />
            </div>
          )}

          {page === "profile" && (
            <ProfilePage
              account={account}
              syncing={syncing}
              lastError={syncError}
              libraryCount={library.length}
              likedCount={likes.size}
              pendingCount={
                account !== null ? loadOutbox(account.userId).length : 0
              }
              onSignIn={() => {
                window.location.hash = "#signin";
              }}
              onSignOut={() => void handleSignOut()}
              onSyncNow={() => scheduleSync()}
              onLoggedOut={handleProfileLoggedOut}
              onEmailChanged={handleEmailChanged}
            />
          )}

          {page === "diagnostics" && (
            <div className="space-y-3 md:mx-4">
              <Diagnostics onToast={showToast} />
            </div>
          )}

          {page === "update" && <UpdatePage />}
            </motion.div>
          </AnimatePresence>
        </CustomScroller>

        {/* Desktop now playing sidebar */}
        <div className="hidden xl:block">
          <NowPlaying
            track={activeTrack}
            resolving={resolving}
            buffering={buffering}
            liked={
              activeTrack !== undefined &&
              (() => {
                const k = likeKeyFor(activeTrack);
                return k !== null && likes.has(k);
              })()
            }
            downloadable={
              activeTrack !== undefined && dzOf(activeTrack) !== null
            }
            downloading={activeDownloading}
            downloaded={activeDownloaded}
            onToggleLike={() => {
              if (activeTrack !== undefined) toggleLike(activeTrack);
            }}
            onRetryMatch={() => void retryMatch()}
            onDownload={() => {
              if (activeTrack !== undefined) {
                const dz = dzOf(activeTrack);
                if (dz !== null) downloadSong(dz, `np-${activeTrack.id}`, { title: activeTrack.title, artist: activeTrack.artist, cover: activeTrack.coverUrl });
              }
            }}
            queue={queue}
            activeQueueId={
              index < queue.length ? queue[index].id : null
            }
            onRemoveFromQueue={(id) => store.getState().removeFromQueue(id)}
            onPlayQueued={(id) => {
              const state = store.getState();
              const found = state.pendingQueueIds.includes(id)
                ? queue.find((t) => t.id === id)
                : state.upNextIds.includes(id)
                  ? library.find((t) => t.id === id)
                  : queue.find((t) => t.id === id) ??
                    library.find((t) => t.id === id);
              if (found) store.getState().playTrack(found);
            }}
            onNext={() => store.getState().next(true)}
            onPrev={() => store.getState().prev()}
          />
        </div>
      </div>

      {/* Desktop player bar */}
      <PlayerBar
        className="hidden md:flex"
        onOpenLyrics={() => go("lyrics")}
        lyricsActive={page === "lyrics"}
      />

      {/* Mobile bottom stack */}
      <div id="bottom-stack" className="fixed inset-x-0 bottom-0 z-40 md:hidden">
        <div className="glass-bar relative flex flex-col overflow-hidden rounded-t-3xl border-t border-border/40 pb-[env(safe-area-inset-bottom)]">
          {/* ambient: blurred cover glow, track follows now playing */}
          {activeTrack !== undefined && activeTrack.coverUrl !== "" && (
            <div aria-hidden className="pointer-events-none absolute inset-0">
              <img
                key={activeTrack.coverUrl}
                src={activeTrack.coverUrl}
                alt=""
                draggable={false}
                className="h-full w-full scale-125 object-cover opacity-40 blur-2xl saturate-150"
              />
              <div className="absolute inset-0 bg-gradient-to-t from-background/70 via-background/30 to-transparent" />
            </div>
          )}
          <div className="relative z-10 flex flex-col">
            <div className="flex items-center px-3 py-1.5">
              <MiniPlayer onOpen={() => setSheetOpen(true)} />
            </div>
            <MobileSeekBar />
            <MobileNav page={page} onNavigate={go} onCreatePlaylist={() => setShowCreatePlaylist(true)} onSpotifyImport={() => setShowSpotifyImport(true)} />
          </div>
        </div>
      </div>

      {showCreatePlaylist && (
        <CreatePlaylistSheet
          onClose={() => setShowCreatePlaylist(false)}
          onCreate={async (name) => {
            await createPlaylist({ name });
            await refreshPlaylists();
            setShowCreatePlaylist(false);
            showToast(`Playlist "${name}" created`);
          }}
        />
      )}

      {showSpotifyImport && (
        <SpotifyImportSheet
          onClose={() => setShowSpotifyImport(false)}
          onDone={(name, count) => {
            setShowSpotifyImport(false);
            void refreshPlaylists();
            showToast(`Imported "${name}" with ${count} tracks`);
          }}
          onLikeAll={async (tracks) => {
            for (const h of tracks) {
              const song = hitToSong(h);
              await toggleLike(song);
            }
          }}
          onDownloadAll={(tracks) => {
            for (const h of tracks) {
              downloadSong(h.dz, `import-${h.dz}`, { title: h.title, artist: h.artist, cover: h.cover });
            }
          }}
        />
      )}

      <AnimatePresence>
        {settingsOpen && (
          <SettingsSheet
            onClose={() => setSettingsOpen(false)}
            theme={theme}
            onPickTheme={setTheme}
            onOpenAccount={handleOpenAccount}
            onOpenDiagnostics={() => go("diagnostics")}
          />
        )}
      </AnimatePresence>

      <AnimatePresence>
        {sheetOpen && (
          <NowPlayingSheet
            onClose={() => setSheetOpen(false)}
            liked={
              activeTrack !== undefined &&
              (() => {
                const k = likeKeyFor(activeTrack);
                return k !== null && likes.has(k);
              })()
            }
            downloadable={
              activeTrack !== undefined && dzOf(activeTrack) !== null
            }
            downloading={activeDownloading}
            downloaded={activeDownloaded}
            onToggleLike={() => {
              if (activeTrack !== undefined) toggleLike(activeTrack);
            }}
            onDownload={() => {
              if (activeTrack !== undefined) {
                const dz = dzOf(activeTrack);
                if (dz !== null) downloadSong(dz, `np-${activeTrack.id}`, { title: activeTrack.title, artist: activeTrack.artist, cover: activeTrack.coverUrl });
              }
            }}
          />
        )}
      </AnimatePresence>

      <AnimatePresence>
        {toast !== null && (
          <motion.div
            key={toast.id}
            initial={{ opacity: 0, y: 12, x: "-50%" }}
            animate={{ opacity: 1, y: 0, x: "-50%" }}
            exit={{ opacity: 0, x: "-50%" }}
            transition={{ type: "spring", stiffness: 400, damping: 35 }}
            className="pointer-events-auto fixed bottom-36 left-1/2 z-[110] flex max-w-[calc(100vw-2rem)] items-center gap-3 rounded-full border border-border/50 bg-background/95 py-2 pl-5 pr-2 text-sm text-foreground shadow-lg backdrop-blur-2xl md:bottom-28"
          >
            <span className="truncate">{toast.msg}</span>
            {toast.undo !== undefined && (
              <button
                type="button"
                onClick={() => toast.undo?.()}
                className="shrink-0 rounded-full bg-foreground px-3 py-1 text-xs font-semibold text-background transition-transform active:scale-95"
              >
                Undo
              </button>
            )}
          </motion.div>
        )}
      </AnimatePresence>
      <UpdateBanner />
      {playlistPickerSong !== null && (
        <PlaylistPicker
          song={playlistPickerSong}
          playlists={playlists}
          onClose={() => setPlaylistPickerSong(null)}
          onPick={(id) => addSongToPlaylistById(id, playlistPickerSong)}
          onCreate={(name) => createPlaylistWithSong(name, playlistPickerSong)}
        />
      )}
    </div>
    </MotionConfig>
  );
}

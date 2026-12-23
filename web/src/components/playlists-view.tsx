import { useState, type ReactNode } from "react";
import {
  ArrowLeft,
  CheckCircle2,
  Download,
  FileSpreadsheet,
  Link2,
  ListMusic,
  Loader2,
  Play,
  Plus,
  Trash2,
  X,
  AlertCircle,
} from "lucide-react";

import { EmptyState } from "@/components/empty-state";
import {
  createPlaylist,
  deletePlaylist,
  fetchPlaylist,
  previewSpotifyImport,
  removePlaylistTrack,
  type PlaylistDetail,
  type PlaylistSummary,
  type SearchHit,
  type Song,
  type SpotifyPreviewResponse,
} from "@/lib/api";

interface Props {
  playlists: PlaylistSummary[];
  onRefreshPlaylists: () => Promise<void>;
  onPlayAll: (songs: Song[]) => void;
  onDownloadAll: (hits: SearchHit[]) => void;
  onLikeAll: (hits: SearchHit[]) => Promise<void>;
  onToast: (msg: string) => void;
  renderSongCard: (hit: SearchHit, key: string, onPlay: () => void) => ReactNode;
}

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

export function PlaylistsView({
  playlists,
  onRefreshPlaylists,
  onPlayAll,
  onDownloadAll,
  onLikeAll,
  onToast,
  renderSongCard,
}: Props) {
  const [selected, setSelected] = useState<PlaylistDetail | null>(null);
  const [loadingDetail, setLoadingDetail] = useState(false);

  const [importing, setImporting] = useState(false);
  const [importMode, setImportMode] = useState<"url" | "csv">("url");
  const [spotifyUrl, setSpotifyUrl] = useState("");
  const [csvText, setCsvText] = useState("");
  const [customName, setCustomName] = useState("");
  const [previewLoading, setPreviewLoading] = useState(false);
  const [preview, setPreview] = useState<SpotifyPreviewResponse | null>(null);
  const [saving, setSaving] = useState(false);
  const [alsoLike, setAlsoLike] = useState(false);
  const [alsoDownload, setAlsoDownload] = useState(false);
  const [importError, setImportError] = useState<string | null>(null);

  async function openPlaylist(id: number) {
    setLoadingDetail(true);
    try {
      const detail = await fetchPlaylist(id);
      setSelected(detail);
    } catch {
      onToast("Couldn't load playlist");
    } finally {
      setLoadingDetail(false);
    }
  }

  async function handleDeletePlaylist(id: number, name: string) {
    try {
      await deletePlaylist(id);
      if (selected?.id === id) setSelected(null);
      await onRefreshPlaylists();
      onToast(`Deleted "${name}"`);
    } catch {
      onToast("Couldn't delete playlist");
    }
  }

  async function handleRemoveTrack(playlistId: number, dz: number) {
    try {
      await removePlaylistTrack(playlistId, dz);
      setSelected((prev) =>
        prev
          ? { ...prev, tracks: prev.tracks.filter((t) => t.dz !== dz) }
          : null
      );
      await onRefreshPlaylists();
      onToast("Removed from playlist");
    } catch {
      onToast("Couldn't remove track");
    }
  }

  async function handlePreview(e: React.FormEvent) {
    e.preventDefault();
    setImportError(null);
    setPreview(null);
    if (importMode === "url" && !spotifyUrl.trim()) {
      setImportError("Paste a Spotify playlist URL first.");
      return;
    }
    if (importMode === "csv" && !csvText.trim()) {
      setImportError("Paste a CSV export or track list first.");
      return;
    }
    setPreviewLoading(true);
    try {
      const res = await previewSpotifyImport(
        importMode === "url"
          ? { url: spotifyUrl.trim(), name: customName.trim() }
          : { csv: csvText.trim(), name: customName.trim() }
      );
      setPreview(res);
      setCustomName(res.playlist_name);
    } catch (err) {
      setImportError(
        err instanceof Error ? err.message : "Failed to read Spotify playlist"
      );
    } finally {
      setPreviewLoading(false);
    }
  }

  async function handleSaveImported() {
    if (!preview) return;
    const matchedHits: SearchHit[] = preview.tracks
      .map((t) => t.match)
      .filter((m): m is NonNullable<typeof m> => m !== null)
      .map((m) => ({
        dz: m.dz,
        title: m.title,
        artist: m.artist,
        album: m.album,
        duration: m.duration,
        cover: m.cover,
      }));
    if (matchedHits.length === 0) {
      setImportError("No matched tracks to save.");
      return;
    }
    setSaving(true);
    try {
      const created = await createPlaylist({
        name: customName.trim() || preview.playlist_name,
        source_url: preview.source_url,
        cover_url: preview.cover_url,
        tracks: matchedHits,
      });
      if (alsoLike) {
        await onLikeAll(matchedHits);
      }
      if (alsoDownload) {
        onDownloadAll(matchedHits);
      }
      await onRefreshPlaylists();
      setImporting(false);
      setPreview(null);
      setSpotifyUrl("");
      setCsvText("");
      setCustomName("");
      onToast(`Imported "${created.name}" (${created.track_count} tracks)`);
      await openPlaylist(created.id);
    } catch (err) {
      setImportError(
        err instanceof Error ? err.message : "Failed to save playlist"
      );
    } finally {
      setSaving(false);
    }
  }

  function handleCsvFile(e: React.ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0];
    if (!file) return;
    const reader = new FileReader();
    reader.onload = () => {
      if (typeof reader.result === "string") {
        setCsvText(reader.result);
        if (!customName.trim()) {
          setCustomName(file.name.replace(/\.[^.]+$/, ""));
        }
      }
    };
    reader.readAsText(file);
  }

  if (importing) {
    return (
      <section className="space-y-4 md:mx-4">
        <div className="flex items-center justify-between gap-3">
          <button
            type="button"
            onClick={() => {
              setImporting(false);
              setImportError(null);
            }}
            className="inline-flex items-center gap-2 rounded-xl px-3 py-1.5 text-sm font-medium text-muted-foreground hover:bg-muted hover:text-foreground"
          >
            <ArrowLeft className="h-4 w-4" />
            Back to Playlists
          </button>
        </div>

        <div className="rounded-2xl border border-border bg-card p-4 sm:p-6 space-y-4">
          <div>
            <h2 className="text-lg font-semibold">Import from Spotify</h2>
            <p className="text-sm text-muted-foreground">
              Paste any public Spotify playlist link, or upload an Exportify CSV
              for playlists over 100 tracks or private playlists.
            </p>
          </div>

          <div className="flex gap-2">
            <button
              type="button"
              onClick={() => {
                setImportMode("url");
                setImportError(null);
              }}
              className={`inline-flex items-center gap-2 rounded-xl px-3.5 py-2 text-sm font-medium transition-colors ${
                importMode === "url"
                  ? "bg-primary text-primary-foreground"
                  : "bg-muted text-muted-foreground hover:text-foreground"
              }`}
            >
              <Link2 className="h-4 w-4" />
              Spotify URL
            </button>
            <button
              type="button"
              onClick={() => {
                setImportMode("csv");
                setImportError(null);
              }}
              className={`inline-flex items-center gap-2 rounded-xl px-3.5 py-2 text-sm font-medium transition-colors ${
                importMode === "csv"
                  ? "bg-primary text-primary-foreground"
                  : "bg-muted text-muted-foreground hover:text-foreground"
              }`}
            >
              <FileSpreadsheet className="h-4 w-4" />
              CSV / Text
            </button>
          </div>

          <form onSubmit={handlePreview} className="space-y-3">
            {importMode === "url" ? (
              <div>
                <label className="mb-1.5 block text-xs font-medium text-muted-foreground">
                  Spotify Playlist URL or URI
                </label>
                <input
                  type="text"
                  value={spotifyUrl}
                  onChange={(e) => setSpotifyUrl(e.target.value)}
                  placeholder="https://open.spotify.com/playlist/..."
                  className="w-full rounded-xl border border-border bg-background px-3.5 py-2.5 text-sm outline-none focus:border-primary"
                />
              </div>
            ) : (
              <div className="space-y-2">
                <div className="flex items-center justify-between gap-2">
                  <label className="text-xs font-medium text-muted-foreground">
                    Exportify CSV or &ldquo;Artist - Title&rdquo; lines
                  </label>
                  <label className="cursor-pointer rounded-lg bg-muted px-2.5 py-1 text-xs font-medium hover:bg-muted/80">
                    Choose .csv file
                    <input
                      type="file"
                      accept=".csv,.txt"
                      onChange={handleCsvFile}
                      className="hidden"
                    />
                  </label>
                </div>
                <textarea
                  rows={5}
                  value={csvText}
                  onChange={(e) => setCsvText(e.target.value)}
                  placeholder={"M83 - Midnight City\nFrank Ocean - Nights"}
                  className="w-full rounded-xl border border-border bg-background px-3.5 py-2.5 text-sm outline-none focus:border-primary"
                />
              </div>
            )}

            {importError && (
              <div className="flex items-center gap-2 rounded-xl bg-destructive/10 px-3.5 py-2.5 text-sm text-destructive">
                <AlertCircle className="h-4 w-4 flex-shrink-0" />
                <span>{importError}</span>
              </div>
            )}

            <button
              type="submit"
              disabled={previewLoading}
              className="inline-flex items-center gap-2 rounded-xl bg-primary px-4 py-2 text-sm font-medium text-primary-foreground hover:opacity-90 disabled:opacity-50"
            >
              {previewLoading && <Loader2 className="h-4 w-4 animate-spin" />}
              {previewLoading ? "Matching tracks..." : "Preview & Match"}
            </button>
          </form>

          {preview && (
            <div className="space-y-4 border-t border-border pt-4">
              <div className="flex flex-wrap items-center gap-4">
                {preview.cover_url && (
                  <img
                    src={preview.cover_url}
                    alt=""
                    className="h-16 w-16 rounded-xl object-cover"
                  />
                )}
                <div className="min-w-0 flex-1 space-y-1">
                  <input
                    type="text"
                    value={customName}
                    onChange={(e) => setCustomName(e.target.value)}
                    placeholder="Playlist name"
                    className="w-full rounded-xl border border-border bg-background px-3 py-1.5 text-base font-semibold outline-none focus:border-primary"
                  />
                  <div className="flex flex-wrap items-center gap-2 text-xs text-muted-foreground">
                    <span className="inline-flex items-center gap-1 font-medium text-foreground">
                      <CheckCircle2 className="h-3.5 w-3.5 text-emerald-500" />
                      {preview.matched_count} / {preview.total_tracks} matched
                    </span>
                    {preview.truncated && (
                      <span className="rounded-md bg-amber-500/15 px-2 py-0.5 text-amber-600 dark:text-amber-400">
                        Spotify embed caps at 100 tracks — use CSV for full
                        large playlists
                      </span>
                    )}
                  </div>
                </div>
              </div>

              <div className="flex flex-wrap gap-4 text-sm">
                <label className="inline-flex items-center gap-2 cursor-pointer">
                  <input
                    type="checkbox"
                    checked={alsoLike}
                    onChange={(e) => setAlsoLike(e.target.checked)}
                    className="rounded border-border"
                  />
                  Also add to Liked Songs
                </label>
                <label className="inline-flex items-center gap-2 cursor-pointer">
                  <input
                    type="checkbox"
                    checked={alsoDownload}
                    onChange={(e) => setAlsoDownload(e.target.checked)}
                    className="rounded border-border"
                  />
                  Download all matched tracks
                </label>
              </div>

              <div className="max-h-72 space-y-1.5 overflow-y-auto pr-1">
                {preview.tracks.map((item, idx) => (
                  <div
                    key={`${item.spotify.title}-${idx}`}
                    className="flex items-center justify-between gap-3 rounded-xl bg-muted/50 px-3 py-2 text-sm"
                  >
                    <div className="min-w-0 flex-1">
                      <div className="truncate font-medium">
                        {item.spotify.title}
                      </div>
                      <div className="truncate text-xs text-muted-foreground">
                        {item.spotify.artist || "Unknown artist"}
                      </div>
                    </div>
                    {item.match ? (
                      <span className="flex-shrink-0 rounded-full bg-emerald-500/15 px-2.5 py-0.5 text-xs font-medium text-emerald-600 dark:text-emerald-400">
                        {item.match.confidence}% match
                      </span>
                    ) : (
                      <span className="flex-shrink-0 rounded-full bg-destructive/15 px-2.5 py-0.5 text-xs font-medium text-destructive">
                        No match
                      </span>
                    )}
                  </div>
                ))}
              </div>

              <div className="flex justify-end gap-2">
                <button
                  type="button"
                  onClick={() => setPreview(null)}
                  className="rounded-xl px-4 py-2 text-sm font-medium text-muted-foreground hover:bg-muted"
                >
                  Clear
                </button>
                <button
                  type="button"
                  disabled={saving || preview.matched_count === 0}
                  onClick={handleSaveImported}
                  className="inline-flex items-center gap-2 rounded-xl bg-primary px-4 py-2 text-sm font-medium text-primary-foreground hover:opacity-90 disabled:opacity-50"
                >
                  {saving && <Loader2 className="h-4 w-4 animate-spin" />}
                  Save Playlist ({preview.matched_count} tracks)
                </button>
              </div>
            </div>
          )}
        </div>
      </section>
    );
  }

  if (loadingDetail) {
    return (
      <section className="space-y-3 md:mx-4">
        <div className="h-24 animate-pulse rounded-2xl bg-muted" />
        <div className="h-16 animate-pulse rounded-2xl bg-muted" />
      </section>
    );
  }

  if (selected) {
    const songs = selected.tracks.map(hitToSong);
    return (
      <section className="space-y-4 md:mx-4">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <button
            type="button"
            onClick={() => setSelected(null)}
            className="inline-flex items-center gap-2 rounded-xl px-3 py-1.5 text-sm font-medium text-muted-foreground hover:bg-muted hover:text-foreground"
          >
            <ArrowLeft className="h-4 w-4" />
            All Playlists
          </button>
          <button
            type="button"
            onClick={() => handleDeletePlaylist(selected.id, selected.name)}
            className="inline-flex items-center gap-1.5 rounded-xl px-3 py-1.5 text-sm font-medium text-destructive hover:bg-destructive/10"
          >
            <Trash2 className="h-4 w-4" />
            Delete Playlist
          </button>
        </div>

        <div className="flex flex-wrap items-center gap-4 rounded-2xl border border-border bg-card p-4">
          {selected.cover_url ? (
            <img
              src={selected.cover_url}
              alt=""
              className="h-20 w-20 rounded-xl object-cover"
            />
          ) : (
            <div className="flex h-20 w-20 items-center justify-center rounded-xl bg-muted">
              <ListMusic className="h-8 w-8 text-muted-foreground" />
            </div>
          )}
          <div className="min-w-0 flex-1 space-y-1">
            <h2 className="truncate text-xl font-bold">{selected.name}</h2>
            <p className="text-sm text-muted-foreground">
              {selected.tracks.length}{" "}
              {selected.tracks.length === 1 ? "track" : "tracks"}
            </p>
          </div>
          <div className="flex flex-wrap gap-2">
            <button
              type="button"
              disabled={songs.length === 0}
              onClick={() => onPlayAll(songs)}
              className="inline-flex items-center gap-2 rounded-xl bg-primary px-4 py-2 text-sm font-medium text-primary-foreground hover:opacity-90 disabled:opacity-50"
            >
              <Play className="h-4 w-4" />
              Play All
            </button>
            <button
              type="button"
              disabled={selected.tracks.length === 0}
              onClick={() => onDownloadAll(selected.tracks)}
              className="inline-flex items-center gap-2 rounded-xl bg-muted px-4 py-2 text-sm font-medium hover:bg-muted/80 disabled:opacity-50"
            >
              <Download className="h-4 w-4" />
              Download All
            </button>
          </div>
        </div>

        {selected.tracks.length === 0 ? (
          <EmptyState
            icon={ListMusic}
            variant="inline"
            title="This playlist is empty"
            body="Import a Spotify playlist or remove fewer tracks."
          />
        ) : (
          <div className="grid grid-cols-[minmax(0,1fr)] gap-3 2xl:grid-cols-[repeat(2,minmax(0,1fr))]">
            {selected.tracks.map((hit, idx) => (
              <div
                key={`pl-${selected.id}-${hit.dz}`}
                className="group relative flex items-center gap-2"
              >
                <div className="min-w-0 flex-1">
                  {renderSongCard(hit, `pl-${selected.id}-${hit.dz}`, () =>
                    onPlayAll(songs.slice(idx))
                  )}
                </div>
                <button
                  type="button"
                  title="Remove from playlist"
                  onClick={() => handleRemoveTrack(selected.id, hit.dz)}
                  className="rounded-lg p-2 text-muted-foreground opacity-60 hover:bg-destructive/10 hover:text-destructive group-hover:opacity-100"
                >
                  <X className="h-4 w-4" />
                </button>
              </div>
            ))}
          </div>
        )}
      </section>
    );
  }

  return (
    <section className="space-y-4 md:mx-4">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h2 className="text-xl font-bold">Playlists</h2>
          <p className="text-sm text-muted-foreground">
            Import playlists from Spotify or manage your saved collections.
          </p>
        </div>
        <button
          type="button"
          onClick={() => setImporting(true)}
          className="inline-flex items-center gap-2 rounded-xl bg-primary px-4 py-2 text-sm font-medium text-primary-foreground hover:opacity-90"
        >
          <Plus className="h-4 w-4" />
          Import from Spotify
        </button>
      </div>

      {playlists.length === 0 ? (
        <EmptyState
          icon={ListMusic}
          variant="inline"
          title="No playlists yet"
          body="Click 'Import from Spotify' above to bring any public Spotify playlist or CSV into Songnest."
        />
      ) : (
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-3">
          {playlists.map((pl) => (
            <div
              key={pl.id}
              onClick={() => openPlaylist(pl.id)}
              className="group flex cursor-pointer items-center gap-3.5 rounded-2xl border border-border bg-card p-3.5 transition-colors hover:bg-muted/50"
            >
              {pl.cover_url ? (
                <img
                  src={pl.cover_url}
                  alt=""
                  className="h-14 w-14 flex-shrink-0 rounded-xl object-cover"
                />
              ) : (
                <div className="flex h-14 w-14 flex-shrink-0 items-center justify-center rounded-xl bg-muted">
                  <ListMusic className="h-6 w-6 text-muted-foreground" />
                </div>
              )}
              <div className="min-w-0 flex-1">
                <div className="truncate font-semibold">{pl.name}</div>
                <div className="text-xs text-muted-foreground">
                  {pl.track_count} {pl.track_count === 1 ? "track" : "tracks"}
                </div>
              </div>
              <button
                type="button"
                title="Delete playlist"
                onClick={(e) => {
                  e.stopPropagation();
                  void handleDeletePlaylist(pl.id, pl.name);
                }}
                className="rounded-lg p-1.5 text-muted-foreground opacity-0 transition-opacity hover:bg-destructive/10 hover:text-destructive group-hover:opacity-100"
              >
                <Trash2 className="h-4 w-4" />
              </button>
            </div>
          ))}
        </div>
      )}
    </section>
  );
}

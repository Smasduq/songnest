import { useState } from "react";
import type { ReactNode } from "react";
import {
  ArrowLeft,
  Clock,
  Grid2x2,
  List,
  ListMusic,
  Loader2,
  Minus,
  Play,
  Plus,
  Shuffle,
  Trash2,
} from "lucide-react";

import { EmptyState } from "@/components/empty-state";
import { formatTime, type Playlist, type PlaylistSummary, type PlaylistTrack, type Song } from "@/lib/api";

interface Props {
  playlists: PlaylistSummary[];
  playlist: Playlist | null;
  loading: boolean;
  onOpen: (id: number) => void;
  onBack: () => void;
  onCreate: (name: string) => Promise<void>;
  onDelete: (id: number) => void;
  onPlayAll: (songs: Song[]) => void;
  /** Remove a track from the open playlist by its key. */
  onRemove?: (key: string) => void;
  songFor: (t: PlaylistTrack) => Song;
  activeId?: string;
  renderSong: (song: Song, mapKey: string, active: boolean) => ReactNode;
  songView: "list" | "grid";
  onToggleView: () => void;
}

/** Playlist list + detail. Detail rows are rendered by the caller so the
 *  app's full song card (like, download, queue, delete) stays consistent. */
export function PlaylistsPage({
  playlists,
  playlist,
  loading,
  onOpen,
  onBack,
  onCreate,
  onDelete,
  onPlayAll,
  onRemove,
  songFor,
  activeId,
  renderSong,
  songView,
  onToggleView,
}: Props) {
  const [creating, setCreating] = useState(false);
  const [name, setName] = useState("");
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function submitNew() {
    const trimmed = name.trim();
    if (trimmed === "" || saving) return;
    setSaving(true);
    setError(null);
    try {
      await onCreate(trimmed);
      setName("");
      setCreating(false);
    } catch (e: unknown) {
      setError(e instanceof Error ? e.message : "Couldn't create playlist");
    } finally {
      setSaving(false);
    }
  }

  /* ── Playlist Detail View ───────────────────────────────────── */

  if (playlist !== null) {
    const songs = playlist.tracks.map(songFor);
    const totalDuration = songs.reduce((s, t) => s + (t.duration || 0), 0);
    const totalMins = Math.floor(totalDuration / 60);
    const totalHrs = Math.floor(totalMins / 60);
    const remainMins = totalMins % 60;
    const durationLabel =
      totalHrs > 0
        ? `${totalHrs} hr ${remainMins} min`
        : `${totalMins} min`;

    function shufflePlay() {
      if (songs.length === 0) return;
      const shuffled = [...songs].sort(() => Math.random() - 0.5);
      onPlayAll(shuffled);
    }

    return (
      <section className="space-y-5">
        {/* Back nav */}
        <div className="flex items-center gap-2">
          <button
            type="button"
            onClick={onBack}
            className="flex h-9 w-9 flex-shrink-0 items-center justify-center rounded-full text-muted-foreground hover:bg-foreground/5 hover:text-foreground"
            aria-label="Back to playlists"
          >
            <ArrowLeft className="h-5 w-5" />
          </button>
          <span className="text-xs font-medium uppercase tracking-[0.2em] text-muted-foreground">
            Playlist
          </span>
        </div>

        {/* Hero header — cover + metadata */}
        <div className="flex flex-col gap-4 sm:flex-row sm:items-end">
          <div className="flex h-36 w-36 flex-shrink-0 items-center justify-center overflow-hidden rounded-2xl bg-gradient-to-br from-primary/30 via-foreground/10 to-transparent shadow-lg sm:h-48 sm:w-48">
            {playlist.cover !== "" ? (
              <img
                src={playlist.cover}
                alt={`${playlist.name} cover`}
                className="h-full w-full object-cover"
              />
            ) : (
              <ListMusic className="h-12 w-12 text-muted-foreground" />
            )}
          </div>
          <div className="min-w-0 flex-1 space-y-1.5">
            <h2 className="truncate text-2xl font-bold text-foreground sm:text-3xl">
              {playlist.name}
            </h2>
            <p className="flex items-center gap-1.5 text-sm text-muted-foreground">
              <span>
                {playlist.tracks.length}{" "}
                {playlist.tracks.length === 1 ? "song" : "songs"}
              </span>
              {totalDuration > 0 && (
                <>
                  <span className="text-foreground/20">·</span>
                  <span>{durationLabel}</span>
                </>
              )}
            </p>

            {/* Action row */}
            <div className="flex items-center gap-2 pt-2">
              <button
                type="button"
                disabled={songs.length === 0}
                onClick={() => onPlayAll(songs)}
                className="flex items-center gap-2 rounded-full bg-primary px-5 py-2.5 text-sm font-semibold text-primary-foreground shadow-sm transition-transform active:scale-95 disabled:opacity-40"
              >
                <Play className="h-4 w-4 fill-current" />
                Play
              </button>
              <button
                type="button"
                disabled={songs.length === 0}
                onClick={shufflePlay}
                className="flex h-10 w-10 items-center justify-center rounded-full text-muted-foreground transition-colors hover:bg-foreground/5 hover:text-foreground disabled:opacity-40"
                aria-label="Shuffle play"
              >
                <Shuffle className="h-5 w-5" />
              </button>
              <button
                type="button"
                onClick={onToggleView}
                aria-label={songView === "list" ? "Switch to grid view" : "Switch to list view"}
                className="flex h-10 w-10 items-center justify-center rounded-full text-muted-foreground transition-colors hover:bg-foreground/5 hover:text-foreground"
              >
                {songView === "list" ? (
                  <Grid2x2 className="h-5 w-5" />
                ) : (
                  <List className="h-5 w-5" />
                )}
              </button>
              <div className="flex-1" />
              <button
                type="button"
                onClick={() => {
                  if (window.confirm(`Delete playlist "${playlist.name}"?`)) {
                    onDelete(playlist.id);
                  }
                }}
                className="flex h-9 w-9 items-center justify-center rounded-full text-muted-foreground hover:bg-foreground/5 hover:text-destructive"
                aria-label="Delete playlist"
              >
                <Trash2 className="h-4 w-4" />
              </button>
            </div>
          </div>
        </div>

        {/* Track list */}
        {playlist.tracks.length === 0 ? (
          <EmptyState
            icon={ListMusic}
            variant="inline"
            title="This playlist is empty"
            body="Use ⋯ → Add to playlist on any song."
          />
        ) : songView === "grid" ? (
          <div className="grid grid-cols-[minmax(0,1fr)] gap-3 2xl:grid-cols-[repeat(2,minmax(0,1fr))]">
            {playlist.tracks.map((t) => {
              const song = songFor(t);
              const isActive = song.id === activeId;
              return (
                <div key={t.key}>
                  {renderSong(song, `pl-${playlist.id}-${t.key}`, isActive)}
                </div>
              );
            })}
          </div>
        ) : (
          <div className="space-y-1">
            {/* Column header (desktop) */}
            <div className="hidden items-center gap-3 border-b border-border/30 px-3 pb-2 text-xs font-medium uppercase tracking-wider text-muted-foreground sm:flex">
              <span className="w-8 text-center">#</span>
              <span className="flex-1">Title</span>
              <Clock className="h-3.5 w-3.5" />
              {onRemove && <span className="w-8" />}
            </div>

            {/* Tracks */}
            {playlist.tracks.map((t, idx) => {
              const song = songFor(t);
              const isActive = song.id === activeId;
              return (
                <div key={t.key} className="group flex items-center gap-2">
                  {/* Track number (desktop) */}
                  <span className="hidden w-8 flex-shrink-0 text-center text-xs tabular-nums text-muted-foreground sm:block">
                    {isActive ? (
                      <span className="inline-flex gap-0.5">
                        <span className="inline-block h-3 w-0.5 animate-pulse rounded-full bg-primary" />
                        <span className="inline-block h-3 w-0.5 animate-pulse rounded-full bg-primary [animation-delay:0.15s]" />
                        <span className="inline-block h-3 w-0.5 animate-pulse rounded-full bg-primary [animation-delay:0.3s]" />
                      </span>
                    ) : (
                      idx + 1
                    )}
                  </span>

                  {/* Song card */}
                  <div className="min-w-0 flex-1">
                    {renderSong(song, `pl-${playlist.id}-${t.key}`, isActive)}
                  </div>

                  {/* Duration + remove button */}
                  <span className="hidden flex-shrink-0 text-xs tabular-nums text-muted-foreground sm:block">
                    {song.duration > 0 ? formatTime(song.duration) : ""}
                  </span>
                  {onRemove && (
                    <button
                      type="button"
                      onClick={() => onRemove(t.key)}
                      className="flex h-7 w-7 flex-shrink-0 items-center justify-center rounded-full text-muted-foreground opacity-0 transition-opacity hover:bg-foreground/5 hover:text-destructive group-hover:opacity-100"
                      aria-label={`Remove ${t.title} from playlist`}
                    >
                      <Minus className="h-3.5 w-3.5" />
                    </button>
                  )}
                </div>
              );
            })}
          </div>
        )}
      </section>
    );
  }

  /* ── Playlist List View ─────────────────────────────────────── */

  return (
    <section className="space-y-5">
      <div className="flex items-center justify-between gap-3">
        <div>
          <h2 className="text-xl font-semibold text-foreground">Playlists</h2>
          <p className="text-sm text-muted-foreground">
            {playlists.length > 0
              ? `${playlists.length} ${playlists.length === 1 ? "playlist" : "playlists"}`
              : "Build your own collections from search results and your library."}
          </p>
        </div>
        <button
          type="button"
          onClick={() => setCreating((v) => !v)}
          className="flex flex-shrink-0 items-center gap-1.5 rounded-full bg-primary px-4 py-2 text-sm font-semibold text-primary-foreground shadow-sm transition-transform active:scale-95"
        >
          <Plus className="h-4 w-4" />
          New
        </button>
      </div>

      {error !== null && (
        <p role="alert" className="text-xs text-destructive">
          {error}
        </p>
      )}

      {creating && (
        <form
          className="flex items-center gap-2 rounded-2xl border border-border/50 bg-background/60 p-2 backdrop-blur-xl"
          onSubmit={(e) => {
            e.preventDefault();
            void submitNew();
          }}
        >
          <input
            autoFocus
            value={name}
            onChange={(e) => setName(e.target.value)}
            placeholder="Playlist name"
            maxLength={120}
            aria-label="Playlist name"
            className="h-10 min-w-0 flex-1 rounded-full bg-transparent px-3 text-sm text-foreground placeholder:text-muted-foreground focus:outline-none no-focus-ring"
          />
          <button
            type="submit"
            disabled={name.trim() === "" || saving}
            className="flex h-9 items-center gap-1.5 rounded-full bg-primary px-4 text-xs font-semibold text-primary-foreground disabled:opacity-40"
          >
            {saving ? <Loader2 className="h-3.5 w-3.5 animate-spin" /> : "Create"}
          </button>
        </form>
      )}

      {loading && playlists.length === 0 ? (
        <div className="grid grid-cols-[repeat(auto-fill,minmax(150px,1fr))] gap-3" aria-hidden>
          {[1, 2, 3, 4].map((i) => (
            <div key={i} className="flex flex-col rounded-2xl bg-foreground/[0.04] p-3">
              <div className="mb-3 aspect-square w-full animate-pulse rounded-xl bg-muted" />
              <div className="mb-1.5 h-4 w-3/4 animate-pulse rounded bg-muted" />
              <div className="h-3 w-1/2 animate-pulse rounded bg-muted" />
            </div>
          ))}
        </div>
      ) : playlists.length === 0 ? (
        <EmptyState
          icon={ListMusic}
          variant="inline"
          title="No playlists yet"
          body="Create one above, then add songs from any ⋯ menu."
        />
      ) : (
        <div className="grid grid-cols-[repeat(auto-fill,minmax(150px,1fr))] gap-3">
          {playlists.map((p) => (
            <button
              key={p.id}
              type="button"
              onClick={() => onOpen(p.id)}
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
                {/* Hover play overlay — matches albums page */}
                <span className="absolute inset-0 flex items-center justify-center bg-background/45 opacity-0 transition-opacity group-hover:opacity-100">
                  <Play className="h-7 w-7 fill-foreground text-foreground" />
                </span>
              </span>
              <span className="truncate text-sm font-semibold text-foreground">
                {p.name}
              </span>
              <span className="text-xs text-muted-foreground">
                {p.track_count} {p.track_count === 1 ? "song" : "songs"}
              </span>
            </button>
          ))}
        </div>
      )}
    </section>
  );
}

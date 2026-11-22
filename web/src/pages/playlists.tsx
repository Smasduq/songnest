import { useState } from "react";
import type { ReactNode } from "react";
import {
  ArrowLeft,
  ListMusic,
  Loader2,
  Play,
  Plus,
  Trash2,
} from "lucide-react";

import { EmptyState } from "@/components/empty-state";
import type { Playlist, PlaylistSummary, PlaylistTrack, Song } from "@/lib/api";

interface Props {
  playlists: PlaylistSummary[];
  playlist: Playlist | null;
  loading: boolean;
  onOpen: (id: number) => void;
  onBack: () => void;
  onCreate: (name: string) => Promise<void>;
  onDelete: (id: number) => void;
  onPlayAll: (songs: Song[]) => void;
  songFor: (t: PlaylistTrack) => Song;
  activeId?: string;
  renderSong: (song: Song, mapKey: string, active: boolean) => ReactNode;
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
  songFor,
  activeId,
  renderSong,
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

  if (playlist !== null) {
    const songs = playlist.tracks.map(songFor);
    return (
      <section className="space-y-5">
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

        <div className="flex flex-col gap-4 sm:flex-row sm:items-end">
          <div className="flex h-32 w-32 flex-shrink-0 items-center justify-center overflow-hidden rounded-2xl bg-gradient-to-br from-foreground/25 via-foreground/10 to-transparent sm:h-40 sm:w-40">
            {playlist.cover !== "" ? (
              <img
                src={playlist.cover}
                alt={`${playlist.name} cover`}
                className="h-full w-full object-cover"
              />
            ) : (
              <ListMusic className="h-10 w-10 text-muted-foreground" />
            )}
          </div>
          <div className="min-w-0 flex-1 space-y-2">
            <h2 className="truncate text-2xl font-semibold text-foreground sm:text-3xl">
              {playlist.name}
            </h2>
            <p className="text-sm text-muted-foreground">
              {playlist.tracks.length}{" "}
              {playlist.tracks.length === 1 ? "song" : "songs"}
            </p>
            <div className="flex items-center gap-2 pt-1">
              <button
                type="button"
                disabled={songs.length === 0}
                onClick={() => onPlayAll(songs)}
                className="flex items-center gap-2 rounded-full bg-primary px-4 py-2 text-sm font-semibold text-primary-foreground disabled:opacity-40"
              >
                <Play className="h-4 w-4 fill-current" />
                Play all
              </button>
              <button
                type="button"
                onClick={() => {
                  if (window.confirm(`Delete playlist “${playlist.name}”?`)) {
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

        {playlist.tracks.length === 0 ? (
          <EmptyState
            icon={ListMusic}
            variant="inline"
            title="This playlist is empty"
            body="Use ⋯ → Add to playlist on any song."
          />
        ) : (
          <div className="grid grid-cols-[minmax(0,1fr)] gap-3 2xl:grid-cols-[repeat(2,minmax(0,1fr))]">
            {playlist.tracks.map((t) => {
              const song = songFor(t);
              return (
                <div key={t.key}>
                  {renderSong(song, `pl-${playlist.id}-${t.key}`, song.id === activeId)}
                </div>
              );
            })}
          </div>
        )}

        {playlist.tracks.length > 0 && (
          <p className="text-center text-xs text-muted-foreground">
            Tip: open a song&apos;s ⋯ menu to remove it from this playlist.
          </p>
        )}
      </section>
    );
  }

  return (
    <section className="space-y-5">
      <div className="flex items-center justify-between gap-3">
        <div>
          <h2 className="text-xl font-semibold text-foreground">Playlists</h2>
          <p className="text-sm text-muted-foreground">
            Build your own collections from search results and your library.
          </p>
        </div>
        <button
          type="button"
          onClick={() => setCreating((v) => !v)}
          className="flex flex-shrink-0 items-center gap-1.5 rounded-full bg-primary px-4 py-2 text-sm font-semibold text-primary-foreground"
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
        <div className="space-y-2" aria-hidden>
          <div className="h-20 animate-pulse rounded-2xl bg-muted" />
          <div className="h-20 animate-pulse rounded-2xl bg-muted" />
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
              className="group relative flex flex-col overflow-hidden rounded-2xl bg-foreground/[0.04] p-3 text-left transition-colors hover:bg-foreground/[0.08]"
            >
              <span className="mb-3 flex aspect-square w-full items-center justify-center overflow-hidden rounded-xl bg-gradient-to-br from-foreground/25 via-foreground/10 to-transparent">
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

import { useEffect, useState } from "react";
import { AnimatePresence, motion } from "framer-motion";
import { ListMusic, Loader2, Plus, X } from "lucide-react";

import type { PlaylistSummary, Song } from "@/lib/api";

interface Props {
  song: Song;
  playlists: PlaylistSummary[];
  onClose: () => void;
  /** Resolve once the track is stored; rejects on failure. */
  onPick: (playlistId: number) => Promise<void>;
  /** Create a playlist and add this song to it in one step. */
  onCreate: (name: string) => Promise<void>;
}

/**
 * "Add to playlist" sheet: pick an existing playlist or type a new name.
 * Mounted only while open, so its state (busy id, name input) resets.
 */
export function PlaylistPicker({ song, playlists, onClose, onPick, onCreate }: Props) {
  const [busyId, setBusyId] = useState<number | null>(null);
  const [creating, setCreating] = useState(false);
  const [name, setName] = useState("");
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    function onKey(e: KeyboardEvent) {
      if (e.key === "Escape") onClose();
    }
    document.addEventListener("keydown", onKey);
    return () => document.removeEventListener("keydown", onKey);
  }, [onClose]);

  async function pick(id: number) {
    if (busyId !== null) return;
    setBusyId(id);
    setError(null);
    try {
      await onPick(id);
    } catch (e: unknown) {
      setError(e instanceof Error ? e.message : "Couldn't add to playlist");
      setBusyId(null);
    }
  }

  async function create() {
    const trimmed = name.trim();
    if (trimmed === "" || creating) return;
    setCreating(true);
    setError(null);
    try {
      await onCreate(trimmed);
    } catch (e: unknown) {
      setError(e instanceof Error ? e.message : "Couldn't create playlist");
      setCreating(false);
    }
  }

  return (
    <AnimatePresence>
      <motion.div
        key="playlist-picker-backdrop"
        initial={{ opacity: 0 }}
        animate={{ opacity: 1 }}
        exit={{ opacity: 0 }}
        transition={{ duration: 0.15 }}
        className="fixed inset-0 z-[120] flex items-end justify-center bg-black/45 p-3 backdrop-blur-sm md:items-center md:p-6"
        onClick={onClose}
      >
        <motion.div
          key="playlist-picker"
          role="dialog"
          aria-modal="true"
          aria-label="Add to playlist"
          initial={{ opacity: 0, y: 24, scale: 0.98 }}
          animate={{ opacity: 1, y: 0, scale: 1 }}
          exit={{ opacity: 0, y: 16, scale: 0.98 }}
          transition={{ type: "spring", stiffness: 400, damping: 35 }}
          onClick={(e) => e.stopPropagation()}
          className="flex max-h-[75vh] w-full max-w-md flex-col overflow-hidden rounded-3xl border border-border/50 bg-background/95 shadow-[0_30px_90px_rgba(15,23,42,0.45)] backdrop-blur-2xl"
        >
          <div className="flex items-start gap-3 border-b border-border/40 p-4">
            <div className="flex h-11 w-11 flex-shrink-0 items-center justify-center overflow-hidden rounded-xl bg-foreground/10">
              {song.coverUrl !== "" ? (
                <img src={song.coverUrl} alt="" className="h-full w-full object-cover" />
              ) : (
                <ListMusic className="h-5 w-5 text-muted-foreground" />
              )}
            </div>
            <div className="min-w-0 flex-1">
              <p className="truncate text-sm font-semibold text-foreground">{song.title}</p>
              <p className="truncate text-xs text-muted-foreground">
                Add to a playlist
              </p>
            </div>
            <button
              type="button"
              onClick={onClose}
              aria-label="Close"
              className="flex h-8 w-8 flex-shrink-0 items-center justify-center rounded-full text-muted-foreground hover:bg-foreground/10 hover:text-foreground"
            >
              <X className="h-4 w-4" />
            </button>
          </div>

          <div className="scroller min-h-0 flex-1 p-2">
            {playlists.length === 0 ? (
              <p className="px-3 py-6 text-center text-sm text-muted-foreground">
                No playlists yet — name one below.
              </p>
            ) : (
              <ul className="space-y-1">
                {playlists.map((p) => (
                  <li key={p.id}>
                    <button
                      type="button"
                      disabled={busyId !== null}
                      onClick={() => void pick(p.id)}
                      className="flex w-full items-center gap-3 rounded-2xl p-2 text-left hover:bg-foreground/[0.06] disabled:opacity-60"
                    >
                      <span className="flex h-10 w-10 flex-shrink-0 items-center justify-center overflow-hidden rounded-lg bg-foreground/10">
                        {p.cover !== "" ? (
                          <img src={p.cover} alt="" className="h-full w-full object-cover" />
                        ) : (
                          <ListMusic className="h-4 w-4 text-muted-foreground" />
                        )}
                      </span>
                      <span className="min-w-0 flex-1">
                        <span className="block truncate text-sm font-medium text-foreground">
                          {p.name}
                        </span>
                        <span className="block text-xs text-muted-foreground">
                          {p.track_count} {p.track_count === 1 ? "song" : "songs"}
                        </span>
                      </span>
                      {busyId === p.id && (
                        <Loader2 className="h-4 w-4 animate-spin text-muted-foreground" />
                      )}
                    </button>
                  </li>
                ))}
              </ul>
            )}
          </div>

          <form
            className="flex items-center gap-2 border-t border-border/40 p-3"
            onSubmit={(e) => {
              e.preventDefault();
              void create();
            }}
          >
            <input
              value={name}
              onChange={(e) => setName(e.target.value)}
              placeholder="New playlist name"
              maxLength={120}
              aria-label="New playlist name"
              className="h-10 min-w-0 flex-1 rounded-full border border-border/50 bg-surface/70 px-4 text-sm text-foreground placeholder:text-muted-foreground focus:outline-none focus-visible:ring-2 focus-visible:ring-ring"
            />
            <button
              type="submit"
              disabled={name.trim() === "" || creating}
              aria-label="Create playlist"
              className="flex h-10 w-10 flex-shrink-0 items-center justify-center rounded-full bg-primary text-primary-foreground disabled:opacity-40"
            >
              {creating ? (
                <Loader2 className="h-4 w-4 animate-spin" />
              ) : (
                <Plus className="h-4 w-4" />
              )}
            </button>
          </form>

          {error !== null && (
            <p role="alert" className="px-4 pb-3 text-xs text-destructive">
              {error}
            </p>
          )}
        </motion.div>
      </motion.div>
    </AnimatePresence>
  );
}

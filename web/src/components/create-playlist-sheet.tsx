import { useEffect, useState } from "react";
import { AnimatePresence, motion } from "framer-motion";
import { ListMusic, Loader2, X } from "lucide-react";

interface Props {
  onClose: () => void;
  /** Resolve once the playlist is stored; rejects on failure. */
  onCreate: (name: string) => Promise<void>;
}

/**
 * "New playlist" sheet. Mounted only while open so the input resets.
 * Opens from the floating + button in the mobile nav.
 */
export function CreatePlaylistSheet({ onClose, onCreate }: Props) {
  const [name, setName] = useState("");
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    function onKey(e: KeyboardEvent) {
      if (e.key === "Escape") onClose();
    }
    document.addEventListener("keydown", onKey);
    return () => document.removeEventListener("keydown", onKey);
  }, [onClose]);

  async function submit() {
    const trimmed = name.trim();
    if (trimmed === "" || saving) return;
    setSaving(true);
    setError(null);
    try {
      await onCreate(trimmed);
    } catch (e: unknown) {
      setError(e instanceof Error ? e.message : "Couldn't create playlist");
      setSaving(false);
    }
  }

  return (
    <AnimatePresence>
      <motion.div
        key="create-playlist-backdrop"
        initial={{ opacity: 0 }}
        animate={{ opacity: 1 }}
        exit={{ opacity: 0 }}
        transition={{ duration: 0.15 }}
        className="fixed inset-0 z-[120] flex items-end justify-center bg-black/45 p-3 backdrop-blur-sm md:items-center md:p-6"
        onClick={onClose}
      >
        <motion.div
          key="create-playlist"
          role="dialog"
          aria-modal="true"
          aria-label="Create playlist"
          initial={{ opacity: 0, y: 24, scale: 0.98 }}
          animate={{ opacity: 1, y: 0, scale: 1 }}
          exit={{ opacity: 0, y: 16, scale: 0.98 }}
          transition={{ type: "spring", stiffness: 400, damping: 35 }}
          onClick={(e) => e.stopPropagation()}
          className="w-full max-w-md overflow-hidden rounded-3xl border border-border/50 bg-background/95 shadow-[0_30px_90px_rgba(15,23,42,0.45)] backdrop-blur-2xl"
        >
          <div className="flex items-start gap-3 border-b border-border/40 p-4">
            <div className="flex h-11 w-11 flex-shrink-0 items-center justify-center rounded-xl bg-primary/10 text-primary">
              <ListMusic className="h-5 w-5" />
            </div>
            <div className="min-w-0 flex-1">
              <p className="text-sm font-semibold text-foreground">New playlist</p>
              <p className="truncate text-xs text-muted-foreground">
                Name it, then add songs from any ⋯ menu.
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

          <form
            className="space-y-3 p-4"
            onSubmit={(e) => {
              e.preventDefault();
              void submit();
            }}
          >
            <input
              autoFocus
              value={name}
              onChange={(e) => setName(e.target.value)}
              placeholder="Playlist name"
              maxLength={120}
              aria-label="Playlist name"
              className="h-11 w-full rounded-full border border-border/50 bg-surface/70 px-4 text-sm text-foreground placeholder:text-muted-foreground focus:outline-none focus-visible:ring-2 focus-visible:ring-ring"
            />
            <div className="flex items-center justify-end gap-2">
              <button
                type="button"
                onClick={onClose}
                className="h-10 rounded-full px-4 text-sm font-medium text-muted-foreground hover:bg-foreground/5 hover:text-foreground"
              >
                Cancel
              </button>
              <button
                type="submit"
                disabled={name.trim() === "" || saving}
                className="flex h-10 items-center gap-2 rounded-full bg-primary px-5 text-sm font-semibold text-primary-foreground disabled:opacity-40"
              >
                {saving ? <Loader2 className="h-4 w-4 animate-spin" /> : "Create"}
              </button>
            </div>
          </form>

          {error !== null && (
            <p role="alert" className="px-4 pb-4 text-xs text-destructive">
              {error}
            </p>
          )}
        </motion.div>
      </motion.div>
    </AnimatePresence>
  );
}

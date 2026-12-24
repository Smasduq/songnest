import { useState } from "react";
import { AnimatePresence, motion } from "framer-motion";
import {
  AlertCircle,
  CheckCircle2,
  FileSpreadsheet,
  Link2,
  Loader2,
  X,
} from "lucide-react";

import {
  createPlaylist,
  previewSpotifyImport,
  type SearchHit,
  type SpotifyPreviewResponse,
} from "@/lib/api";

interface Props {
  onClose: () => void;
  onDone: (name: string, trackCount: number) => void;
  onLikeAll?: (hits: SearchHit[]) => Promise<void>;
  onDownloadAll?: (hits: SearchHit[]) => void;
}

export function SpotifyImportSheet({ onClose, onDone, onLikeAll, onDownloadAll }: Props) {
  const [importMode, setImportMode] = useState<"url" | "csv">("url");
  const [spotifyUrl, setSpotifyUrl] = useState("");
  const [csvText, setCsvText] = useState("");
  const [customName, setCustomName] = useState("");
  const [previewLoading, setPreviewLoading] = useState(false);
  const [preview, setPreview] = useState<SpotifyPreviewResponse | null>(null);
  const [saving, setSaving] = useState(false);
  const [alsoLike, setAlsoLike] = useState(false);
  const [alsoDownload, setAlsoDownload] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function handlePreview(e: React.FormEvent) {
    e.preventDefault();
    setError(null);
    setPreview(null);
    if (importMode === "url" && !spotifyUrl.trim()) {
      setError("Paste a Spotify playlist URL first.");
      return;
    }
    if (importMode === "csv" && !csvText.trim()) {
      setError("Paste a CSV export or track list first.");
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
      setError(err instanceof Error ? err.message : "Failed to read Spotify playlist");
    } finally {
      setPreviewLoading(false);
    }
  }

  async function handleSave() {
    if (!preview) return;
    const matchedHits: SearchHit[] = preview.tracks
      .map((t) => t.match)
      .filter((m): m is NonNullable<typeof m> => m !== null)
      .map((m) => ({
        dz: m.dz, title: m.title, artist: m.artist,
        album: m.album, duration: m.duration, cover: m.cover,
      }));
    if (matchedHits.length === 0) {
      setError("No matched tracks to save.");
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
      if (alsoLike && onLikeAll) await onLikeAll(matchedHits);
      if (alsoDownload && onDownloadAll) onDownloadAll(matchedHits);
      onDone(created.name, created.track_count);
    } catch (err) {
      setError(err instanceof Error ? err.message : "Failed to save playlist");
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
        if (!customName.trim()) setCustomName(file.name.replace(/\.[^.]+$/, ""));
      }
    };
    reader.readAsText(file);
  }

  return (
    <AnimatePresence>
      <motion.div
        key="spotify-import-backdrop"
        initial={{ opacity: 0 }}
        animate={{ opacity: 1 }}
        exit={{ opacity: 0 }}
        transition={{ duration: 0.15 }}
        className="fixed inset-0 z-[120] flex items-end justify-center bg-black/45 p-3 backdrop-blur-sm md:items-center md:p-6"
        onClick={onClose}
      >
        <motion.div
          key="spotify-import"
          role="dialog"
          aria-modal="true"
          aria-label="Import from Spotify"
          initial={{ opacity: 0, y: 24, scale: 0.98 }}
          animate={{ opacity: 1, y: 0, scale: 1 }}
          exit={{ opacity: 0, y: 16, scale: 0.98 }}
          transition={{ type: "spring", stiffness: 400, damping: 35 }}
          onClick={(e) => e.stopPropagation()}
          className="w-full max-w-lg max-h-[85vh] overflow-y-auto overflow-hidden rounded-3xl border border-border/50 bg-background/95 shadow-[0_30px_90px_rgba(15,23,42,0.45)] backdrop-blur-2xl"
        >
          <div className="flex items-center justify-between border-b border-border/40 p-4">
            <div>
              <p className="text-sm font-semibold text-foreground">Import from Spotify</p>
              <p className="text-xs text-muted-foreground">
                Paste a public Spotify playlist link or upload a CSV.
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

          <div className="space-y-4 p-4">
            <div className="flex gap-2">
              <button
                type="button"
                onClick={() => { setImportMode("url"); setError(null); }}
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
                onClick={() => { setImportMode("csv"); setError(null); }}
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
                <input
                  type="text"
                  value={spotifyUrl}
                  onChange={(e) => setSpotifyUrl(e.target.value)}
                  placeholder="https://open.spotify.com/playlist/..."
                  className="w-full rounded-xl border border-border/50 bg-surface/70 px-3.5 py-2.5 text-sm outline-none focus:border-primary"
                />
              ) : (
                <div className="space-y-2">
                  <div className="flex items-center justify-between gap-2">
                    <span className="text-xs font-medium text-muted-foreground">
                      Exportify CSV or "Artist - Title" lines
                    </span>
                    <label className="cursor-pointer rounded-lg bg-muted px-2.5 py-1 text-xs font-medium hover:bg-muted/80">
                      Choose .csv file
                      <input type="file" accept=".csv,.txt" onChange={handleCsvFile} className="hidden" />
                    </label>
                  </div>
                  <textarea
                    rows={4}
                    value={csvText}
                    onChange={(e) => setCsvText(e.target.value)}
                    placeholder={"M83 - Midnight City\nFrank Ocean - Nights"}
                    className="w-full rounded-xl border border-border/50 bg-surface/70 px-3.5 py-2.5 text-sm outline-none focus:border-primary"
                  />
                </div>
              )}

              {error && (
                <div className="flex items-center gap-2 rounded-xl bg-destructive/10 px-3.5 py-2.5 text-sm text-destructive">
                  <AlertCircle className="h-4 w-4 flex-shrink-0" />
                  <span>{error}</span>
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
              <div className="space-y-4 border-t border-border/40 pt-4">
                <div className="flex flex-wrap items-center gap-4">
                  {preview.cover_url && (
                    <img src={preview.cover_url} alt="" className="h-16 w-16 rounded-xl object-cover" />
                  )}
                  <div className="min-w-0 flex-1 space-y-1">
                    <input
                      type="text"
                      value={customName}
                      onChange={(e) => setCustomName(e.target.value)}
                      placeholder="Playlist name"
                      className="w-full rounded-xl border border-border/50 bg-surface/70 px-3 py-1.5 text-base font-semibold outline-none focus:border-primary"
                    />
                    <div className="flex flex-wrap items-center gap-2 text-xs text-muted-foreground">
                      <span className="inline-flex items-center gap-1 font-medium text-foreground">
                        <CheckCircle2 className="h-3.5 w-3.5 text-emerald-500" />
                        {preview.matched_count} / {preview.total_tracks} matched
                      </span>
                      {preview.truncated && (
                        <span className="rounded-md bg-amber-500/15 px-2 py-0.5 text-amber-600 dark:text-amber-400">
                          Capped at 100 — use CSV for full playlists
                        </span>
                      )}
                    </div>
                  </div>
                </div>

                <div className="flex flex-wrap gap-4 text-sm">
                  <label className="inline-flex items-center gap-2 cursor-pointer">
                    <input type="checkbox" checked={alsoLike} onChange={(e) => setAlsoLike(e.target.checked)} className="rounded border-border" />
                    Also add to Liked Songs
                  </label>
                  <label className="inline-flex items-center gap-2 cursor-pointer">
                    <input type="checkbox" checked={alsoDownload} onChange={(e) => setAlsoDownload(e.target.checked)} className="rounded border-border" />
                    Download all matched tracks
                  </label>
                </div>

                <div className="max-h-56 space-y-1.5 overflow-y-auto pr-1">
                  {preview.tracks.map((item, idx) => (
                    <div key={`${item.spotify.title}-${idx}`} className="flex items-center justify-between gap-3 rounded-xl bg-muted/50 px-3 py-2 text-sm">
                      <div className="min-w-0 flex-1">
                        <div className="truncate font-medium">{item.spotify.title}</div>
                        <div className="truncate text-xs text-muted-foreground">{item.spotify.artist || "Unknown artist"}</div>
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
                  <button type="button" onClick={() => setPreview(null)} className="rounded-xl px-4 py-2 text-sm font-medium text-muted-foreground hover:bg-muted">
                    Clear
                  </button>
                  <button
                    type="button"
                    disabled={saving || preview.matched_count === 0}
                    onClick={() => void handleSave()}
                    className="inline-flex items-center gap-2 rounded-xl bg-primary px-4 py-2 text-sm font-medium text-primary-foreground hover:opacity-90 disabled:opacity-50"
                  >
                    {saving && <Loader2 className="h-4 w-4 animate-spin" />}
                    Save Playlist ({preview.matched_count} tracks)
                  </button>
                </div>
              </div>
            )}
          </div>
        </motion.div>
      </motion.div>
    </AnimatePresence>
  );
}

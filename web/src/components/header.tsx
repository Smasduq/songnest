import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";

import { Download, Loader2, Search, Settings, X } from "lucide-react";
import { SettingsPanel } from "@/components/settings-panel";
import {
  SearchSuggestDropdown,
  useAutocomplete,
} from "@/components/search-suggest";
import type { SearchHit } from "@/lib/api";
import type { Page } from "@/components/sidebar";
import { useArtworkColors } from "@/lib/artwork-colors";
import { useCurrentTrack } from "@/player/store";

export type Theme = "light" | "dark" | "system";

const THEME_KEY = "songnest-theme";

export function loadTheme(): Theme {
  const raw = localStorage.getItem(THEME_KEY);
  return raw === "dark" || raw === "light" ? raw : "system";
}

/** Apply theme to <html> and persist. Follows the OS when "system". */
export function useTheme() {
  const [theme, setTheme] = useState<Theme>(loadTheme);

  useLayoutEffect(() => {
    const mq = window.matchMedia("(prefers-color-scheme: dark)");
    function apply() {
      const dark = theme === "dark" || (theme === "system" && mq.matches);
      document.documentElement.classList.toggle("dark", dark);
    }
    apply();
    localStorage.setItem(THEME_KEY, theme);
    mq.addEventListener("change", apply);
    return () => mq.removeEventListener("change", apply);
  }, [theme]);

  return { theme, setTheme };
}

import type { ActiveDownload } from "@/components/mobile-header";

export function Header({
  theme,
  onPickTheme,
  query,
  onQueryChange,
  onSubmitSearch,
  onClearSearch,
  onPickSuggest,
  onOpenDiagnostics,
  accountEmail,
  onOpenAccount,
  className,
  page,
  downloadCount = 0,
  downloadProgress = 0,
  activeDownloads = [],
}: {
  theme: Theme;
  onPickTheme: (t: Theme) => void;
  query: string;
  onQueryChange: (q: string) => void;
  onSubmitSearch: () => void;
  onClearSearch: () => void;
  /** Typeahead pick: fills the query and runs the full search. */
  onPickSuggest?: (hit: SearchHit) => void;
  onOpenDiagnostics: () => void;
  accountEmail: string | null;
  onOpenAccount: () => void;
  className?: string;
  page?: Page;
  downloadCount?: number;
  downloadProgress?: number;
  activeDownloads?: ActiveDownload[];
}) {
  const [open, setOpen] = useState(false);
  const [dlOpen, setDlOpen] = useState(false);
  const [focused, setFocused] = useState(false);
  const menuRef = useRef<HTMLDivElement>(null);
  const slotRef = useRef<HTMLFormElement>(null);
  const reduceMotion = useReducedMotion();
  // Search button borrows the current artwork's palette (primary when idle).
  const track = useCurrentTrack();
  const artwork = useArtworkColors(track?.coverUrl ?? "");
  const artBg = track?.coverUrl !== undefined && track.coverUrl !== "" ? artwork.first : null;
  // pill widths in px, measured from the in-flow slot (never mutated)
  const [pillW, setPillW] = useState({ rest: 0, expanded: 0 });
  // overlay (pill expands over the wordmark, wordmark fades) only where
  // space is tight; on desktop the pill stays put and the logo never fades
  const [narrow, setNarrow] = useState(
    () => window.matchMedia("(max-width: 767px)").matches
  );
  const overlaid = focused && narrow;
  // live typeahead under the pill (only while focused to avoid stray requests)
  const { suggestions, loading, clear } = useAutocomplete(focused ? query : "");
  const [highlight, setHighlight] = useState(-1);
  const suggestOpen =
    focused && (loading || suggestions.length > 0) && query.trim().length >= 2;
  useEffect(() => {
    setHighlight(-1);
  }, [suggestions]);
  function pickSuggest(hit: SearchHit) {
    clear();
    setHighlight(-1);
    (document.activeElement as HTMLElement | null)?.blur?.();
    if (onPickSuggest !== undefined) {
      onPickSuggest(hit);
      return;
    }
    onQueryChange(`${hit.title} ${hit.artist}`);
    onSubmitSearch();
  }

  function measure(): { rest: number; expanded: number } {
    const slot = slotRef.current?.clientWidth ?? 0;
    // wordmark slot (104px) + header gap (12px) reclaimed on expand
    return { rest: slot, expanded: slot + 104 + 12 };
  }

  function expand() {
    setPillW(measure());
    setFocused(true);
  }

  // initial widths so the pill renders at rest size before first focus
  useEffect(() => {
    setPillW(measure());
    function onResize() {
      setNarrow(window.matchMedia("(max-width: 767px)").matches);
      setPillW((w) => (document.activeElement?.id === "songnest-search" ? w : measure()));
    }
    window.addEventListener("resize", onResize);
    return () => window.removeEventListener("resize", onResize);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  useEffect(() => {
    if (!open) return;
    function close(e: MouseEvent) {
      if (!menuRef.current?.contains(e.target as Node)) setOpen(false);
    }
    function onKey(e: KeyboardEvent) {
      if (e.key === "Escape") setOpen(false);
    }
    document.addEventListener("mousedown", close);
    document.addEventListener("keydown", onKey);
    return () => {
      document.removeEventListener("mousedown", close);
      document.removeEventListener("keydown", onKey);
    };
  }, [open ]);

  return (
    <header
      id="app-header"
      className={`apple-glass-header relative z-50 hidden h-14 flex-shrink-0 items-center gap-4 px-5 md:flex ${className ?? ""}`}
    >
      {page !== "search" && (
        <span className="flex-shrink-0 overflow-hidden" aria-hidden={overlaid}>
          <motion.span
            className="flex items-center gap-2 text-sm font-bold tracking-tight text-foreground"
            initial={false}
            animate={overlaid ? { opacity: 0, x: -8 } : { opacity: 1, x: 0 }}
            transition={
              reduceMotion
                ? { duration: 0 }
                : { type: "spring", stiffness: 400, damping: 35 }
            }
            style={{ pointerEvents: overlaid ? "none" : "auto" }}
          >
            <img
              src="/songnest-logo.png"
              alt="Songnest"
              className="logo-mark h-7 w-7 flex-shrink-0 rounded-lg object-cover"
            />
            <span className="hidden lg:inline">Songnest</span>
          </motion.span>
        </span>
      )}
      <form
        ref={slotRef}
        className="relative h-10 min-w-0 flex-1 self-center md:mx-auto md:max-w-[480px]"
        onSubmit={(e) => {
          e.preventDefault();
          (document.activeElement as HTMLElement | null)?.blur?.();
          clear();
          if (highlight >= 0 && suggestions[highlight] !== undefined) {
            pickSuggest(suggestions[highlight]);
            return;
          }
          onSubmitSearch();
        }}
      >
        <div
          style={{ contain: "layout paint", transform: "translateZ(0)" }}
          className="absolute bottom-0 right-0 top-0"
        >
          <motion.div
            initial={false}
            animate={{ width: overlaid ? pillW.expanded : pillW.rest }}
            transition={
              reduceMotion
                ? { duration: 0 }
                : { type: "spring", stiffness: 400, damping: 35 }
            }
            className="flex h-full items-center gap-1.5 rounded-2xl border border-foreground/[0.06] bg-foreground/[0.04] py-0 pl-3.5 pr-1.5 transition-colors focus-within:border-foreground/[0.12] focus-within:bg-foreground/[0.07]"
            style={{
              zIndex: 10,
              ...(artBg !== null
                ? {
                    backgroundColor: `color-mix(in srgb, ${artBg} 12%, transparent)`,
                    borderColor: `color-mix(in srgb, ${artBg} 20%, transparent)`,
                  }
                : {}),
            }}
          >
            <Search className="h-3.5 w-3.5 flex-none text-muted-foreground" />
            <input
              id="songnest-search"
              type="search"
              enterKeyHint="search"
              autoComplete="off"
              autoCorrect="off"
              value={query}
              onChange={(e) => onQueryChange(e.target.value)}
              onFocus={() => expand()}
              onBlur={() => setFocused(false)}
              onKeyDown={(e) => {
                if (!suggestOpen) return;
                if (e.key === "ArrowDown") {
                  e.preventDefault();
                  setHighlight((h) =>
                    suggestions.length === 0
                      ? -1
                      : h >= suggestions.length - 1
                        ? 0
                        : h + 1
                  );
                } else if (e.key === "ArrowUp") {
                  e.preventDefault();
                  setHighlight((h) =>
                    suggestions.length === 0
                      ? -1
                      : h <= 0
                        ? suggestions.length - 1
                        : h - 1
                  );
                } else if (e.key === "Escape") {
                  clear();
                  setHighlight(-1);
                }
              }}
              placeholder="Search songs, artists, albums..."
              aria-label="Search songs, artists, albums"
              role="combobox"
              aria-expanded={suggestOpen}
              aria-controls="songnest-search-suggest"
              aria-activedescendant={
                highlight >= 0 && suggestions[highlight] !== undefined
                  ? `songnest-suggest-${suggestions[highlight].dz}`
                  : undefined
              }
              className="h-full min-w-0 flex-1 whitespace-nowrap bg-transparent text-left text-sm text-foreground placeholder:text-muted-foreground/60 focus:outline-none no-focus-ring"
            />
            {query !== "" && (
              <button
                type="button"
                aria-label="Clear search"
                onClick={onClearSearch}
                className="flex h-6 w-6 flex-none items-center justify-center rounded-full text-muted-foreground/60 hover:bg-foreground/[0.06] hover:text-foreground"
              >
                <X className="h-3.5 w-3.5" />
              </button>
            )}
          </motion.div>
        </div>
        {suggestOpen && (
          <SearchSuggestDropdown
            listId="songnest-search-suggest"
            suggestions={suggestions}
            loading={loading}
            highlight={highlight}
            onHighlight={setHighlight}
            onPick={pickSuggest}
          />
        )}
      </form>
      {page !== "search" && (
        <div ref={menuRef} className="relative ml-auto flex flex-shrink-0 items-center gap-1">
          <div className="relative">
            <button
              type="button"
              onClick={() => setDlOpen(!dlOpen)}
              className={`relative flex h-9 w-9 items-center justify-center rounded-xl transition-colors ${
                dlOpen
                  ? "bg-foreground/[0.08] text-foreground"
                  : "text-muted-foreground hover:bg-foreground/[0.06] hover:text-foreground"
              }`}
              aria-label="Downloads"
            >
              {downloadCount > 0 && (
                <svg className="absolute inset-0.5 -rotate-90" viewBox="0 0 32 32" aria-hidden>
                  <circle cx="16" cy="16" r="14" fill="none" stroke="currentColor" strokeWidth="1.5" className="text-foreground/[0.06]" />
                  <circle cx="16" cy="16" r="14" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" className="text-primary transition-[stroke-dashoffset] duration-300" strokeDasharray={2 * Math.PI * 14} strokeDashoffset={2 * Math.PI * 14 * (1 - downloadProgress / 100)} />
                </svg>
              )}
              <Download className="h-[18px] w-[18px]" />
              {downloadCount > 0 && (
                <span className="absolute -right-0.5 -top-0.5 flex h-4 min-w-4 items-center justify-center rounded-full bg-primary px-1 text-[10px] font-bold leading-none text-primary-foreground">
                  {downloadCount}
                </span>
              )}
            </button>

            <AnimatePresence>
              {dlOpen && (
                <>
                  <motion.div
                    key="dl-backdrop"
                    initial={{ opacity: 0 }}
                    animate={{ opacity: 1 }}
                    exit={{ opacity: 0 }}
                    className="fixed inset-0 z-[90]"
                    onClick={() => setDlOpen(false)}
                  />
                  <motion.div
                    key="dl-menu"
                    initial={{ opacity: 0, y: -6, scale: 0.97 }}
                    animate={{ opacity: 1, y: 0, scale: 1 }}
                    exit={{ opacity: 0, y: -4, scale: 0.98 }}
                    transition={{ type: "spring", stiffness: 500, damping: 32 }}
                    className="absolute right-0 top-12 z-[100] w-80 overflow-hidden rounded-2xl border border-border/40 bg-background/95 shadow-[0_12px_40px_rgba(0,0,0,0.25)] backdrop-blur-2xl"
                  >
                    <div className="border-b border-border/30 px-4 py-2.5">
                      <p className="text-xs font-semibold text-muted-foreground">
                        {downloadCount > 0 ? `Downloading (${downloadCount})` : "Downloads"}
                      </p>
                    </div>
                    <div className="max-h-72 overflow-y-auto">
                      {activeDownloads.map((d, i) => (
                        <div key={i} className="flex items-center gap-3 px-4 py-2.5">
                          {d.cover ? (
                            <img src={d.cover} alt="" className="h-10 w-10 flex-shrink-0 rounded-lg object-cover" />
                          ) : (
                            <div className="flex h-10 w-10 flex-shrink-0 items-center justify-center rounded-lg bg-foreground/[0.04]">
                              <Download className="h-4 w-4 text-muted-foreground" />
                            </div>
                          )}
                          <div className="min-w-0 flex-1">
                            <p className="truncate text-sm font-medium text-foreground">{d.title}</p>
                            {d.artist && <p className="truncate text-xs text-muted-foreground">{d.artist}</p>}
                            <div className="mt-1.5 h-1 w-full overflow-hidden rounded-full bg-foreground/[0.06]">
                              <div className="h-full rounded-full bg-primary transition-all duration-300" style={{ width: `${d.progress}%` }} />
                            </div>
                          </div>
                          {d.state === "working" && <Loader2 className="h-4 w-4 flex-shrink-0 animate-spin text-primary" />}
                        </div>
                      ))}
                      {activeDownloads.length === 0 && (
                        <p className="px-4 py-8 text-center text-sm text-muted-foreground">No active downloads</p>
                      )}
                    </div>
                  </motion.div>
                </>
              )}
            </AnimatePresence>
          </div>
          <button
            type="button"
            aria-label="Open settings"
            aria-expanded={open}
            onClick={() => setOpen((o) => !o)}
            className={`flex h-9 w-9 items-center justify-center rounded-xl transition-colors ${
              open
                ? "bg-foreground/[0.08] text-foreground"
                : "text-muted-foreground hover:bg-foreground/[0.06] hover:text-foreground"
            }`}
          >
            <Settings className="h-[18px] w-[18px]" />
          </button>
          <AnimatePresence>
            {open && (
              <motion.div
                key="settings-menu"
                initial={{ opacity: 0, scale: 0.97, y: -4 }}
                animate={{ opacity: 1, scale: 1, y: 0 }}
                exit={{ opacity: 0, scale: 0.98 }}
                transition={{ type: "spring", stiffness: 500, damping: 32 }}
                className="absolute right-0 top-12 z-30 max-h-[70vh] w-72 overflow-y-auto rounded-2xl border border-border/40 bg-background/95 p-4 shadow-[0_12px_40px_rgba(0,0,0,0.25)] backdrop-blur-2xl"
              >
                <SettingsPanel
                  theme={theme}
                  onPickTheme={onPickTheme}
                  accountEmail={accountEmail}
                  onOpenAccount={() => {
                    setOpen(false);
                    onOpenAccount();
                  }}
                  onOpenDiagnostics={() => {
                    setOpen(false);
                    onOpenDiagnostics();
                  }}
                />
              </motion.div>
            )}
          </AnimatePresence>
        </div>
      )}
    </header>
  );
}

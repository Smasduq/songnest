"use client";

import { useState } from "react";
import { createPortal } from "react-dom";
import { AnimatePresence, motion } from "framer-motion";
import { Home, Search, Library, Heart, Plus, ListMusic, Download } from "lucide-react";

import { type Page } from "@/components/sidebar";

interface Props {
  page: Page;
  onNavigate: (page: Page) => void;
  onCreatePlaylist: () => void;
  onSpotifyImport: () => void;
  className?: string;
}

export function MobileNav({ page, onNavigate, onCreatePlaylist, onSpotifyImport, className }: Props) {
  const [open, setOpen] = useState(false);

  return (
    <nav className={`flex items-center justify-around px-2 py-1 ${className ?? ""}`}>
      <NavTab icon={Home} label="Home" active={page === "home"} onTap={() => onNavigate("home")} />
      <NavTab icon={Search} label="Search" active={page === "search"} onTap={() => onNavigate("search")} />

      <button
        type="button"
        onClick={() => setOpen(!open)}
        className={
          "flex h-10 w-10 items-center justify-center rounded-full transition-all active:scale-90 " +
          (open
            ? "bg-primary text-primary-foreground rotate-45"
            : "bg-primary/15 text-primary")
        }
        aria-label="New playlist"
      >
        <Plus className="h-5 w-5 transition-transform duration-200" />
      </button>

      {createPortal(
        <AnimatePresence>
          {open && (
            <>
              <motion.div
                key="nav-backdrop"
                initial={{ opacity: 0 }}
                animate={{ opacity: 1 }}
                exit={{ opacity: 0 }}
                className="fixed inset-0 z-[200] bg-black/30"
                onClick={() => setOpen(false)}
              />
              <motion.div
                key="nav-menu"
                initial={{ opacity: 0, y: 40, scale: 0.95 }}
                animate={{ opacity: 1, y: 0, scale: 1 }}
                exit={{ opacity: 0, y: 20, scale: 0.97 }}
                transition={{ type: "spring", stiffness: 500, damping: 30 }}
                className="fixed left-1/2 bottom-20 z-[210] -translate-x-1/2 w-52 overflow-hidden rounded-2xl border border-border/50 bg-background/95 shadow-[0_16px_48px_rgba(0,0,0,0.4)] backdrop-blur-xl"
              >
                <button
                  type="button"
                  onClick={() => { setOpen(false); onCreatePlaylist(); }}
                  className="flex w-full items-center gap-3 px-4 py-3 text-sm font-medium text-foreground active:bg-foreground/10"
                >
                  <div className="flex h-8 w-8 items-center justify-center rounded-full bg-primary/15 text-primary">
                    <ListMusic className="h-4 w-4" />
                  </div>
                  Create Playlist
                </button>
                <div className="mx-3 h-px bg-border/40" />
                <button
                  type="button"
                  onClick={() => { setOpen(false); onSpotifyImport(); }}
                  className="flex w-full items-center gap-3 px-4 py-3 text-sm font-medium text-foreground active:bg-foreground/10"
                >
                  <div className="flex h-8 w-8 items-center justify-center rounded-full bg-emerald-500/15 text-emerald-500">
                    <Download className="h-4 w-4" />
                  </div>
                  Import Playlist
                </button>
              </motion.div>
            </>
          )}
        </AnimatePresence>,
        document.body
      )}

      <NavTab icon={Heart} label="Liked" active={page === "liked"} onTap={() => onNavigate("liked")} />
      <NavTab icon={Library} label="Library" active={page === "library"} onTap={() => onNavigate("library")} />
    </nav>
  );
}

function NavTab({ icon: Icon, label, active, onTap }: { icon: typeof Home; label: string; active: boolean; onTap: () => void }) {
  return (
    <button
      type="button"
      onClick={onTap}
      className={
        "flex flex-col items-center gap-1 rounded-2xl px-3 py-2 text-xs font-medium " +
        (active ? "text-foreground" : "text-muted-foreground")
      }
    >
      <Icon className="h-5 w-5" />
      {label}
    </button>
  );
}

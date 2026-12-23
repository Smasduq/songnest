"use client";

import { Home, Search, Library, Heart, ListMusic, Plus } from "lucide-react";

import { type Page } from "@/components/sidebar";

interface Props {
  page: Page;
  onNavigate: (page: Page) => void;
  onCreatePlaylist: () => void;
  className?: string;
}

export function MobileNav({ page, onNavigate, onCreatePlaylist, className }: Props) {
  const tabs = [
    { id: "home", label: "Home", icon: Home },
    { id: "search", label: "Search", icon: Search },
    { id: "library", label: "Library", icon: Library },
    { id: "liked", label: "Liked", icon: Heart },
    { id: "playlists", label: "Playlists", icon: ListMusic },
  ] as const;

  const renderTab = (item: (typeof tabs)[number]) => {
    const Icon = item.icon;
    const on = page === item.id;
    const tabClassName =
      "flex flex-col items-center gap-1 rounded-2xl px-3 py-2 text-xs font-medium " +
      (on ? "text-foreground" : "text-muted-foreground");
    return (
      <button
        key={item.id}
        type="button"
        onClick={() => onNavigate(item.id)}
        className={tabClassName}
      >
        <Icon className="h-5 w-5" />
        {item.label}
      </button>
    );
  };

  const mid = Math.ceil(tabs.length / 2);

  return (
    <nav className={`flex items-center justify-around px-2 py-1 ${className ?? ""}`}>
      {tabs.slice(0, mid).map(renderTab)}
      <button
        type="button"
        onClick={onCreatePlaylist}
        className="group relative flex h-12 w-12 items-center justify-center rounded-full bg-primary text-primary-foreground shadow-lg shadow-primary/30 ring-4 ring-background/60 transition-transform active:scale-95"
        aria-label="Create new playlist"
      >
        <Plus className="h-6 w-6 transition-transform group-active:rotate-90" />
      </button>
      {tabs.slice(mid).map(renderTab)}
    </nav>
  );
}
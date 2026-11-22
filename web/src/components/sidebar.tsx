import {
  CircleUserRound,
  Disc3,
  Download,
  Heart,
  Home,
  Library,
  ListMusic,
  Search,
  Wrench,
} from "lucide-react";

export type Page =
  | "home"
  | "library"
  | "albums"
  | "playlists"
  | "liked"
  | "search"
  | "lyrics"
  | "diagnostics"
  | "profile"
  | "update";

interface Props {
  page: Page;
  onNavigate: (page: Page) => void;
  libraryCount: number;
  likedCount: number;
  playlistCount: number;
  accountEmail: string | null;
  onOpenAccount: () => void;
}

const linkCls = (on: boolean) =>
  `flex w-full items-center gap-3 rounded-2xl px-4 py-2.5 text-sm font-medium transition-colors ${
    on
      ? "bg-primary/10 text-primary"
      : "text-muted-foreground hover:bg-primary/5 hover:text-primary"
  }`;

export function Sidebar({
  page,
  onNavigate,
  libraryCount,
  likedCount,
  playlistCount,
  accountEmail,
  onOpenAccount,
}: Props) {
  return (
    <aside className="scroller flex h-full w-60 flex-shrink-0 flex-col gap-1 bg-card p-3">
      <button type="button" onClick={() => onNavigate("home")} className={linkCls(page === "home")}>
        <Home className="h-4 w-4" />
        Home
      </button>
      <button type="button" onClick={() => onNavigate("search")} className={linkCls(page === "search")}>
        <Search className="h-4 w-4" />
        Search
      </button>
      <button
        type="button"
        onClick={() => onNavigate("library")}
        className={linkCls(page === "library")}
      >
        <Library className="h-4 w-4" />
        Your Library
        <span className="ml-auto text-xs text-muted-foreground">{libraryCount}</span>
      </button>
      <button
        type="button"
        onClick={() => onNavigate("albums")}
        className={linkCls(page === "albums")}
      >
        <Disc3 className="h-4 w-4" />
        Albums
      </button>
      <button
        type="button"
        onClick={() => onNavigate("playlists")}
        className={linkCls(page === "playlists")}
      >
        <ListMusic className="h-4 w-4" />
        Playlists
        <span className="ml-auto text-xs text-muted-foreground">{playlistCount}</span>
      </button>
      <button
        type="button"
        onClick={() => onNavigate("liked")}
        className={linkCls(page === "liked")}
      >
        <Heart className="h-4 w-4" />
        Liked Songs
        <span className="ml-auto text-xs text-muted-foreground">{likedCount}</span>
      </button>
      <button
        type="button"
        onClick={() => onNavigate("diagnostics")}
        className={linkCls(page === "diagnostics")}
      >
        <Wrench className="h-4 w-4" />
        Diagnostics
      </button>
      <button
        type="button"
        onClick={() => onNavigate("update")}
        className={linkCls(page === "update")}
      >
        <Download className="h-4 w-4" />
        App updates
      </button>
      <button
        type="button"
        onClick={onOpenAccount}
        className={linkCls(page === "profile")}
      >
        <CircleUserRound className="h-4 w-4" />
        <span className="truncate">{accountEmail ?? "Sign in"}</span>
      </button>
      <div className="mt-auto px-3 pb-1 pt-4 text-xs leading-relaxed text-muted-foreground">
        Downloads live in your library. Streams play from the server on :8787.
      </div>
    </aside>
  );
}

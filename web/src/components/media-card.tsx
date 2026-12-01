import type { ReactNode } from "react";
import { Play } from "lucide-react";

interface Props {
  cover: string;
  title: string;
  subtitle: string;
  /** Shown when the item has no cover art. */
  fallback: ReactNode;
  onOpen: () => void;
}

/**
 * Spotify-style collection tile: square cover with a play button that
 * rises into view on hover, then title + subtitle beneath it.
 */
export function MediaCard({ cover, title, subtitle, fallback, onOpen }: Props) {
  return (
    <button
      type="button"
      onClick={onOpen}
      className="group flex flex-col gap-3 rounded-xl bg-foreground/[0.04] p-3 text-left transition-colors hover:bg-foreground/[0.08]"
    >
      <span className="relative flex aspect-square w-full items-center justify-center overflow-hidden rounded-lg bg-gradient-to-br from-foreground/25 via-foreground/10 to-transparent shadow-sm">
        {cover !== "" ? (
          <img
            src={cover}
            alt=""
            className="h-full w-full object-cover"
            loading="lazy"
          />
        ) : (
          fallback
        )}
        <span
          aria-hidden
          className="absolute bottom-2 right-2 flex h-10 w-10 translate-y-1 items-center justify-center rounded-full bg-primary text-primary-foreground opacity-0 shadow-lg transition-all duration-200 group-hover:translate-y-0 group-hover:opacity-100 group-focus-visible:translate-y-0 group-focus-visible:opacity-100"
        >
          <Play className="h-4 w-4 fill-current" />
        </span>
      </span>
      <span className="min-w-0">
        <span className="block truncate text-sm font-semibold text-foreground">
          {title}
        </span>
        <span className="mt-0.5 block truncate text-xs text-muted-foreground">
          {subtitle}
        </span>
      </span>
    </button>
  );
}

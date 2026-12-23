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
 * One row in Your Library: a small cover with a play overlay, then a
 * title and type/count subtitle. Matches Spotify's single-list layout.
 */
export function LibraryRow({ cover, title, subtitle, fallback, onOpen }: Props) {
  return (
    <button
      type="button"
      onClick={onOpen}
      className="group flex w-full items-center gap-3 rounded-lg p-2 text-left transition-colors hover:bg-foreground/[0.06]"
    >
      <span className="relative flex h-12 w-12 flex-shrink-0 items-center justify-center overflow-hidden rounded-md bg-gradient-to-br from-foreground/25 via-foreground/10 to-transparent">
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
          className="absolute inset-0 flex items-center justify-center bg-background/55 opacity-0 transition-opacity duration-150 group-hover:opacity-100"
        >
          <Play className="h-4 w-4 fill-foreground text-foreground" />
        </span>
      </span>
      <span className="min-w-0 flex-1">
        <span className="block truncate text-sm font-medium text-foreground">
          {title}
        </span>
        <span className="mt-0.5 block truncate text-xs text-muted-foreground">
          {subtitle}
        </span>
      </span>
    </button>
  );
}

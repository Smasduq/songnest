import type { ReactNode } from "react";
import { ArrowLeft, Disc3, Play } from "lucide-react";

import { EmptyState } from "@/components/empty-state";
import type { Song } from "@/lib/api";

export interface AlbumGroup {
  key: string;
  /** Deezer album id when known (0/null for legacy rows). */
  id: number | null;
  name: string;
  artist: string;
  cover: string;
  songs: Song[];
  /** Track total on Deezer; 0 when unknown. */
  totalTracks: number;
}

interface Props {
  albums: AlbumGroup[];
  album: AlbumGroup | null;
  onOpen: (album: AlbumGroup) => void;
  onBack: () => void;
  onPlayAll: (songs: Song[]) => void;
  activeId?: string;
  renderSong: (song: Song, mapKey: string, active: boolean) => ReactNode;
}

/** Album browser built from the downloaded library: grouped by album title
 *  and artist, with a detail view that plays the whole record in order. */
export function AlbumsPage({
  albums,
  album,
  onOpen,
  onBack,
  onPlayAll,
  activeId,
  renderSong,
}: Props) {
  if (album !== null) {
    return (
      <section className="space-y-5">
        <div className="flex items-center gap-2">
          <button
            type="button"
            onClick={onBack}
            className="flex h-9 w-9 flex-shrink-0 items-center justify-center rounded-full text-muted-foreground hover:bg-foreground/5 hover:text-foreground"
            aria-label="Back to albums"
          >
            <ArrowLeft className="h-5 w-5" />
          </button>
          <span className="text-xs font-medium uppercase tracking-[0.2em] text-muted-foreground">
            Album
          </span>
        </div>

        <div className="flex flex-col gap-4 sm:flex-row sm:items-end">
          <div className="flex h-32 w-32 flex-shrink-0 items-center justify-center overflow-hidden rounded-2xl bg-gradient-to-br from-foreground/25 via-foreground/10 to-transparent sm:h-40 sm:w-40">
            {album.cover !== "" ? (
              <img
                src={album.cover}
                alt={`${album.name} cover`}
                className="h-full w-full object-cover"
              />
            ) : (
              <Disc3 className="h-10 w-10 text-muted-foreground" />
            )}
          </div>
          <div className="min-w-0 flex-1 space-y-2">
            <h2 className="truncate text-2xl font-semibold text-foreground sm:text-3xl">
              {album.name}
            </h2>
            <p className="truncate text-sm text-muted-foreground">{album.artist}</p>
            <p className="text-sm text-muted-foreground">
              {album.songs.length} {album.songs.length === 1 ? "song" : "songs"}
            </p>
            <div className="pt-1">
              <button
                type="button"
                onClick={() => onPlayAll(album.songs)}
                className="flex items-center gap-2 rounded-full bg-primary px-4 py-2 text-sm font-semibold text-primary-foreground"
              >
                <Play className="h-4 w-4 fill-current" />
                Play album
              </button>
            </div>
          </div>
        </div>

        <div className="grid grid-cols-[minmax(0,1fr)] gap-3 2xl:grid-cols-[repeat(2,minmax(0,1fr))]">
          {album.songs.map((song) => (
            <div key={song.id}>
              {renderSong(song, `album-${album.key}-${song.id}`, song.id === activeId)}
            </div>
          ))}
        </div>
      </section>
    );
  }

  return (
    <section className="space-y-5">
      <div>
        <h2 className="text-xl font-semibold text-foreground">Albums</h2>
        <p className="text-sm text-muted-foreground">
          Albums you&apos;ve downloaded in full.
        </p>
      </div>

      {albums.length === 0 ? (
        <EmptyState
          icon={Disc3}
          variant="inline"
          title="No albums yet"
          body="Download a full album and it lands here."
        />
      ) : (
        <div className="grid grid-cols-[repeat(auto-fill,minmax(150px,1fr))] gap-3">
          {albums.map((a) => (
            <button
              key={a.key}
              type="button"
              onClick={() => onOpen(a)}
              className="group flex flex-col overflow-hidden rounded-2xl bg-foreground/[0.04] p-3 text-left transition-colors hover:bg-foreground/[0.08]"
            >
              <span className="relative mb-3 flex aspect-square w-full items-center justify-center overflow-hidden rounded-xl bg-gradient-to-br from-foreground/25 via-foreground/10 to-transparent">
                {a.cover !== "" ? (
                  <img
                    src={a.cover}
                    alt=""
                    className="h-full w-full object-cover"
                    loading="lazy"
                  />
                ) : (
                  <Disc3 className="h-8 w-8 text-muted-foreground" />
                )}
                <span className="absolute inset-0 flex items-center justify-center bg-background/45 opacity-0 transition-opacity group-hover:opacity-100">
                  <Play className="h-7 w-7 fill-foreground text-foreground" />
                </span>
              </span>
              <span className="truncate text-sm font-semibold text-foreground">
                {a.name}
              </span>
              <span className="truncate text-xs text-muted-foreground">
                {a.artist}
              </span>
              <span className="text-xs text-muted-foreground">
                {a.songs.length} {a.songs.length === 1 ? "song" : "songs"}
              </span>
            </button>
          ))}
        </div>
      )}
    </section>
  );
}

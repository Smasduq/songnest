import { useEffect, useState } from "react";
import { motion, useDragControls } from "framer-motion";

import { Button } from "@/components/ui/button";
import { BurstButton } from "@/components/burst-button";
import { EmptyState } from "@/components/empty-state";
import { LyricsPanel } from "@/components/lyrics-panel";
import { QueueList } from "@/components/queue-list";
import { SeekBar } from "@/components/seek-bar";
import { formatTime } from "@/lib/api";
import { Marquee } from "@/components/marquee";
import { useCurrentTrack, usePlayer, useTime } from "@/player/store";
import {
  ChevronDown,
  Check,
  Download,
  Heart,
  ListMusic,
  Loader2,
  Music,
  Pause,
  Play,
  Repeat,
  Repeat1,
  Shuffle,
  SkipBack,
  SkipForward,
} from "lucide-react";

export function NowPlayingSheet({
  onClose,
  liked,
  downloadable,
  downloading,
  downloaded,
  onToggleLike,
  onDownload,
}: {
  onClose: () => void;
  liked: boolean;
  downloadable: boolean;
  downloading: boolean;
  downloaded: boolean;
  onToggleLike: () => void;
  onDownload: () => void;
}) {
  const track = useCurrentTrack();
  const resolving = usePlayer((s) => s.resolving);
  const buffering = usePlayer((s) => s.buffering);
  const playing = usePlayer((s) => s.playing);
  const repeat = usePlayer((s) => s.repeat);
  const shuffle = usePlayer((s) => s.shuffle);
  const queue = usePlayer((s) => s.queue);
  const pendingQueueIds = usePlayer((s) => s.pendingQueueIds);
  const upNextIds = usePlayer((s) => s.upNextIds);
  const queuedCount = pendingQueueIds.length + upNextIds.length;
  const index = usePlayer((s) => s.index);
  const { currentTime, duration } = useTime();
  const [showQueue, setShowQueue] = useState(false);
  const [full, setFull] = useState(false);
  const controls = useDragControls();
  const st = usePlayer.getState();

  useEffect(() => {
    function onKey(e: KeyboardEvent) {
      if (e.key === "Escape") onClose();
    }
    document.addEventListener("keydown", onKey);
    return () => document.removeEventListener("keydown", onKey);
  }, [onClose]);

  // swipe up enters fullscreen (queue mode), swipe down steps back out:
  // fullscreen -> normal -> dismissed
  function snapDetent(_: unknown, info: { offset: { y: number }; velocity: { y: number } }) {
    // Swipe up (negative offset / upward velocity) → enter fullscreen/queue mode
    if (info.offset.y < -80 || info.velocity.y < -600) {
      setFull(true);
      return;
    }
    // Swipe down (positive offset / downward velocity) from normal → dismiss;
    // from fullscreen → exit fullscreen
    if (info.offset.y > 80 || info.velocity.y > 600) {
      if (full) setFull(false);
      else onClose();
    }
    // otherwise the constraints spring it back automatically
  }

  // swipe-down anywhere except controls, seek bar, and the queue list
  // starts the dismiss drag (buttons still tap fine when nothing moves)
  function maybeStartDismiss(e: React.PointerEvent) {
    const t = e.target as HTMLElement | null;
    if (t !== null && t.closest("button, input, a, [data-no-dismiss-drag]") !== null) return;
    controls.start(e);
  }

  return (
    <>
      <motion.div
        initial={{ opacity: 0 }}
        animate={{ opacity: 1 }}
        exit={{ opacity: 0 }}
        transition={{ duration: 0.2 }}
        onClick={onClose}
        className="fixed inset-0 z-[80] bg-background/60 backdrop-blur-sm"
      />
      <motion.section
        data-testid="now-playing-sheet"
        initial={{ y: "100%" }}
        animate={{ y: 0 }}
        exit={{ y: "100%" }}
        transition={{ type: "spring", stiffness: 400, damping: 35 }}
        drag="y"
        dragListener={false}
        dragControls={controls}
        dragConstraints={{ top: 0, bottom: 0 }}
        dragElastic={0.3}
        onDragEnd={snapDetent}
        onPointerDown={maybeStartDismiss}
        className={`fixed bottom-0 z-[90] flex flex-col overflow-hidden border border-border/40 bg-background/80 backdrop-blur-2xl transition-[top,border-radius] duration-200 ease-out ${
          full
            ? "inset-x-0 top-0 rounded-none"
            : "inset-x-0 top-10 rounded-t-3xl"
        }`}
      >
        {/* ambient: blurred cover glow behind the content (static, art-only) */}
        {track !== undefined && track.coverUrl !== "" && (
          <div aria-hidden className="pointer-events-none absolute inset-0">
            <img
              key={track.coverUrl}
              src={track.coverUrl}
              alt=""
              draggable={false}
              className="h-full w-full scale-125 object-cover blur-3xl saturate-150"
            />
            <div className="absolute inset-0 bg-gradient-to-b from-background/40 via-background/70 to-background" />
          </div>
        )}
        <div className="relative z-10 flex min-h-0 flex-1 flex-col gap-4 overflow-y-auto px-6 pb-[env(safe-area-inset-bottom)] pt-[env(safe-area-inset-top)]">
        {/* drag handle (section-level swipe handles it too) */}
        <div className="flex cursor-grab touch-none justify-center pb-1 pt-3 active:cursor-grabbing">
          <span className="h-1.5 w-12 rounded-full bg-muted" />
        </div>

        <div className="flex touch-none select-none items-center justify-between">
          <Button
            variant="ghost"
            size="icon"
            onClick={() => (full ? setFull(false) : onClose())}
            aria-label={full ? "Exit fullscreen" : "Close player"}
            className="h-9 w-9 rounded-full text-muted-foreground hover:text-foreground"
          >
            <ChevronDown className="h-5 w-5" />
          </Button>
          <p className="text-xs font-medium uppercase tracking-[0.25em] text-muted-foreground">
            {full ? "Queue" : "Now playing"}
          </p>
          <span className="w-9" />
        </div>

        {track !== undefined ? (
          <>
            {!full && (
              <>
                {track.coverUrl !== "" ? (
                  <div className="relative mx-auto w-full max-w-sm flex-shrink touch-none select-none">
                    <img
                      src={track.coverUrl}
                      alt={`${track.album} cover`}
                      width={640}
                      height={640}
                      draggable={false}
                      className="aspect-square w-full rounded-3xl border border-border/40 object-cover"
                    />
                  </div>
                ) : (
                  <div className="mx-auto aspect-square w-full max-w-sm touch-none select-none rounded-3xl border border-border/40 bg-gradient-to-br from-foreground/30 via-foreground/10 to-transparent" />
                )}
              </>
            )}

            {full ? (
              <div className="flex touch-none select-none items-center gap-3">
                {track.coverUrl !== "" ? (
                  <img
                    src={track.coverUrl}
                    alt={`${track.album} cover`}
                    width={112}
                    height={112}
                    draggable={false}
                    className="h-14 w-14 flex-shrink-0 rounded-2xl border border-border/40 object-cover"
                  />
                ) : (
                  <div className="h-14 w-14 flex-shrink-0 rounded-2xl border border-border/40 bg-gradient-to-br from-foreground/30 via-foreground/10 to-transparent" />
                )}
                <div className="min-w-0 flex-1">
                  <Marquee
                    text={track.title}
                    className="text-base font-semibold tracking-tight text-foreground"
                  />
                  <Marquee
                    text={`${track.artist} · ${track.album}`}
                    className="text-sm text-muted-foreground"
                  />
                  {(resolving || buffering) && (
                    <p
                      role="status"
                      className="mt-0.5 flex items-center gap-1.5 text-xs font-medium uppercase tracking-[0.2em] text-muted-foreground"
                    >
                      <Loader2
                        className="h-3 w-3 animate-spin"
                        aria-hidden
                      />
                      {resolving ? "Finding the song…" : "Getting the song ready…"}
                    </p>
                  )}
                </div>
                <div className="flex flex-shrink-0 items-center">
                  <BurstButton
                    layout="icon"
                    label={liked ? "Unlike" : "Like"}
                    pressed={liked}
                    burstOn="activate"
                    onAction={onToggleLike}
                    idleIcon={
                      <Heart
                        className={`h-5 w-5 ${liked ? "fill-foreground text-foreground" : ""}`}
                        aria-hidden
                      />
                    }
                    particleClassName="bg-rose-500"
                    ringClassName="border-rose-500"
                  />
                  {downloadable && (
                    <BurstButton
                      layout="icon"
                      iconClassName="h-5 w-5"
                      label={downloaded ? "Downloaded" : "Download"}
                      busyLabel="Downloading"
                      busy={downloading}
                      disabled={downloaded}
                      onAction={onDownload}
                      idleIcon={
                        downloaded ? (
                          <Check className="h-5 w-5" aria-hidden />
                        ) : (
                          <Download className="h-5 w-5" aria-hidden />
                        )
                      }
                    />
                  )}
                </div>
              </div>
            ) : (
              <div className="flex touch-none select-none items-center gap-2">
                <div className="min-w-0 flex-1 text-left">
                  <Marquee
                    text={track.title}
                    className="text-left text-2xl font-semibold tracking-tight text-foreground"
                  />
                  <Marquee
                    text={`${track.artist} · ${track.album}`}
                    className="text-left text-base text-muted-foreground"
                  />
                  {(resolving || buffering) && (
                    <p
                      role="status"
                      className="mt-1 flex items-center gap-1.5 text-xs font-medium uppercase tracking-[0.25em] text-muted-foreground"
                    >
                      <Loader2
                        className="h-3.5 w-3.5 animate-spin"
                        aria-hidden
                      />
                      {resolving ? "Finding the song…" : "Getting the song ready…"}
                    </p>
                  )}
                </div>
                <div className="flex flex-shrink-0 items-center">
                  <BurstButton
                    layout="icon"
                    label={liked ? "Unlike" : "Like"}
                    pressed={liked}
                    burstOn="activate"
                    onAction={onToggleLike}
                    idleIcon={
                      <Heart
                        className={`h-6 w-6 ${liked ? "fill-foreground text-foreground" : ""}`}
                        aria-hidden
                      />
                    }
                    particleClassName="bg-rose-500"
                    ringClassName="border-rose-500"
                  />
                  {downloadable && (
                    <BurstButton
                      layout="icon"
                      iconClassName="h-6 w-6"
                      label={downloaded ? "Downloaded" : "Download"}
                      busyLabel="Downloading"
                      busy={downloading}
                      disabled={downloaded}
                      onAction={onDownload}
                      idleIcon={
                        downloaded ? (
                          <Check className="h-6 w-6" aria-hidden />
                        ) : (
                          <Download className="h-6 w-6" aria-hidden />
                        )
                      }
                    />
                  )}
                </div>
              </div>
            )}

            <div className="space-y-2">
              <div className="flex items-center justify-between text-xs tabular-nums text-muted-foreground">
                <span>{formatTime(currentTime)}</span>
                <span>{formatTime(duration || track.duration)}</span>
              </div>
              <SeekBar
                value={duration > 0 ? currentTime / duration : 0}
                duration={duration || track.duration}
                onSeek={(r) => st.seekTo(r)}
                barClassName="h-2"
                noDrag
              />
            </div>

            <div className="flex items-center justify-center gap-3">
              <Button
                variant="ghost"
                size="icon"
                onClick={() => st.toggleShuffle()}
                title={shuffle ? "Shuffle on" : "Shuffle off"}
                aria-label={shuffle ? "Shuffle on" : "Shuffle off"}
                aria-pressed={shuffle}
                className={`h-11 w-11 rounded-full hover:text-foreground ${
                  shuffle ? "text-foreground" : "text-muted-foreground"
                }`}
              >
                <Shuffle className="h-5 w-5" />
              </Button>
              <Button
                variant="ghost"
                size="icon"
                onClick={() => st.prev()}
                aria-label="Previous track"
                className="h-11 w-11 rounded-full text-foreground/80 hover:text-foreground"
              >
                <SkipBack className="h-5 w-5" />
              </Button>
              <Button
                onClick={() => st.toggle()}
                aria-label={playing ? "Pause" : "Play"}
                className="h-14 w-14 rounded-full bg-primary text-primary-foreground hover:bg-primary/90"
              >
                {playing ? (
                  <Pause className="h-6 w-6" />
                ) : (
                  <Play className="h-6 w-6" />
                )}
              </Button>
              <Button
                variant="ghost"
                size="icon"
                onClick={() => st.next(true)}
                aria-label="Next track"
                className="h-11 w-11 rounded-full text-muted-foreground hover:text-foreground"
              >
                <SkipForward className="h-5 w-5" />
              </Button>
              <Button
                variant="ghost"
                size="icon"
                onClick={() => st.cycleRepeat()}
                title={`Repeat: ${repeat}`}
                aria-label={`Repeat: ${repeat}`}
                className={`h-11 w-11 rounded-full hover:text-foreground ${
                  repeat === "off" ? "text-muted-foreground" : "text-foreground"
                }`}
              >
                {repeat === "one" ? (
                  <Repeat1 className="h-5 w-5" />
                ) : (
                  <Repeat className="h-5 w-5" />
                )}
              </Button>
            </div>
            {!full && (
              <div className="flex items-center justify-center">
                <Button
                  variant="ghost"
                  size="sm"
                  onClick={() => setShowQueue((v) => !v)}
                  className="h-9 rounded-full px-4 text-xs uppercase tracking-[0.2em] text-muted-foreground"
                >
                  <ListMusic className="h-4 w-4" />
                  Queue ({queuedCount})
                </Button>
              </div>
            )}
            {!full && (
              <div data-no-dismiss-drag>
                <h3 className="text-xs font-medium uppercase tracking-[0.2em] text-muted-foreground">
                  Lyrics
                </h3>
                <LyricsPanel
                  track={track}
                  size="large"
                  scrollClassName="max-h-72"
                  edgeFade={false}
                />
              </div>
            )}

            {(showQueue || full) && (
              <div data-no-dismiss-drag className="scroller min-h-0 flex-1 pb-4">
                <QueueList
                  queue={queue}
                  activeId={index < queue.length ? queue[index].id : null}
                  onPlay={(id) => {
                    const currentState = usePlayer.getState();
                    const found = currentState.pendingQueueIds.includes(id)
                      ? currentState.queue.find((t) => t.id === id)
                      : currentState.upNextIds.includes(id)
                        ? currentState.library.find((t) => t.id === id)
                        : currentState.queue.find((t) => t.id === id) ??
                          currentState.library.find((t) => t.id === id);
                    if (found) st.playTrack(found);
                  }}
                  onRemove={(id) => st.removeFromQueue(id)}
                />
              </div>
            )}
          </>
        ) : (
          <EmptyState
            icon={Music}
            title="Nothing playing yet"
            body="Pick a song and it shows up here."
          />
        )}
        </div>
      </motion.section>
    </>
  );
}

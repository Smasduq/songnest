import { useCallback, useEffect, useState } from "react";
import { AnimatePresence, motion } from "framer-motion";
import { ArrowDownToLine, Loader2, Rocket, X } from "lucide-react";

import {
  androidInstaller,
  checkTauriUpdate,
  compareTags,
  detectOs,
  fetchLatestRelease,
  getCurrentVersion,
  isAndroidApp,
  isDesktopTauri,
  openDownload,
  pickAsset,
  type TauriUpdate,
} from "@/lib/updates";

const DISMISS_KEY = "songnest-update-dismissed";

function wasDismissed(tag: string): boolean {
  try {
    return localStorage.getItem(DISMISS_KEY) === tag;
  } catch {
    return false;
  }
}

function markDismissed(tag: string): void {
  try {
    localStorage.setItem(DISMISS_KEY, tag);
  } catch {}
}

export function UpdateBanner() {
  const [newVersion, setNewVersion] = useState<string | null>(null);
  const [desktop, setDesktop] = useState(false);
  const [pending, setPending] = useState<TauriUpdate | null>(null);
  const [latest, setLatest] = useState<ReturnType<typeof pickAsset> extends infer R ? { tag: string; asset: NonNullable<R> } | null : null>(null);
  const [working, setWorking] = useState(false);
  const [installed, setInstalled] = useState(false);
  const [dismissed, setDismissed] = useState(false);
  const [canInstallInPlace, setCanInstallInPlace] = useState(false);
  const [needsInstallPermission, setNeedsInstallPermission] = useState(false);
  const [awaitingConfirm, setAwaitingConfirm] = useState(false);

  const check = useCallback(async () => {
    try {
      const platform = await detectOs();
      if (isDesktopTauri(platform)) {
        setDesktop(true);
        const [, update] = await Promise.all([getCurrentVersion(), checkTauriUpdate()]);
        if (update !== null) {
          if (wasDismissed(update.version)) return;
          setPending(update);
          setNewVersion(update.version);
        }
        return;
      }
      setDesktop(false);
      const [version, release] = await Promise.all([getCurrentVersion(), fetchLatestRelease()]);
      if (release === null) return;
      const cmp = compareTags(release.tag_name, version);
      if (cmp === null || cmp <= 0) return;
      if (wasDismissed(release.tag_name)) return;
      const asset = pickAsset(release.assets, platform);
      if (asset === null) return;
      setLatest({ tag: release.tag_name, asset });
      setNewVersion(release.tag_name);
    } catch {
      // Silent — don't bother the user if the check fails.
    }
  }, []);

  useEffect(() => {
    void check();
  }, [check]);

  useEffect(() => {
    if (!isAndroidApp()) return;
    let cancelled = false;
    androidInstaller
      .canInstall()
      .then((cap) => {
        if (cancelled) return;
        setCanInstallInPlace(cap.available);
        setNeedsInstallPermission(cap.needsPermission);
      })
      .catch(() => {});
    return () => { cancelled = true; };
  }, []);

  useEffect(() => {
    if (!canInstallInPlace) return;
    let unlisten: (() => void) | undefined;
    let cancelled = false;
    void androidInstaller
      .onFinished((result) => {
        setAwaitingConfirm(false);
        setWorking(false);
        if (result.status === "installed") setInstalled(true);
      })
      .then((fn) => {
        if (cancelled) fn();
        else unlisten = fn;
      })
      .catch(() => {});
    return () => {
      cancelled = true;
      unlisten?.();
    };
  }, [canInstallInPlace]);

  async function handleUpdate() {
    if (working) return;
    setWorking(true);
    try {
      if (desktop && pending !== null) {
        await pending.downloadAndInstall(() => {});
        setInstalled(true);
        return;
      }
      if (canInstallInPlace && latest !== null) {
        if (needsInstallPermission) {
          await androidInstaller.openInstallSettings();
          setWorking(false);
          return;
        }
        await androidInstaller.install(latest.asset.browser_download_url);
        setAwaitingConfirm(true);
        return;
      }
      if (latest !== null) {
        await openDownload(latest.asset.browser_download_url);
      }
    } catch {
      // Fall through silently.
    } finally {
      if (!awaitingConfirm) setWorking(false);
    }
  }

  async function handleRestart() {
    if (pending === null) return;
    try {
      await pending.relaunch();
    } catch {}
  }

  function dismiss() {
    if (newVersion !== null) markDismissed(newVersion);
    setDismissed(true);
  }

  const visible = newVersion !== null && !dismissed;

  return (
    <AnimatePresence>
      {visible && (
        <motion.div
          key="update-banner"
          initial={{ opacity: 0, y: -40 }}
          animate={{ opacity: 1, y: 0 }}
          exit={{ opacity: 0, y: -40 }}
          transition={{ type: "spring", stiffness: 400, damping: 35 }}
          className="fixed left-0 right-0 top-14 z-[100] mx-auto w-[calc(100%-1.5rem)] max-w-lg md:top-4"
        >
          <div className="flex items-center gap-3 rounded-2xl border border-primary/30 bg-background/95 px-4 py-3 shadow-xl shadow-black/10 backdrop-blur-2xl">
            <span className="flex h-9 w-9 flex-shrink-0 items-center justify-center rounded-xl bg-primary/10 text-primary">
              <Rocket className="h-4 w-4" />
            </span>
            <div className="min-w-0 flex-1">
              <p className="text-sm font-semibold text-foreground">
                {installed ? "Update installed" : `${newVersion} available`}
              </p>
              <p className="text-xs text-muted-foreground">
                {installed
                  ? "Restart to run the new version."
                  : awaitingConfirm
                    ? "Confirm the install on your device."
                    : "A new version of Songnest is ready."}
              </p>
            </div>
            {!installed ? (
              <button
                type="button"
                disabled={working}
                onClick={() => void handleUpdate()}
                className="flex h-9 flex-shrink-0 items-center gap-1.5 rounded-full bg-primary px-4 text-xs font-semibold text-primary-foreground transition-transform active:scale-95 disabled:opacity-60"
              >
                {working ? (
                  <Loader2 className="h-3.5 w-3.5 animate-spin" />
                ) : (
                  <ArrowDownToLine className="h-3.5 w-3.5" />
                )}
                {working ? "Updating…" : "Update"}
              </button>
            ) : desktop ? (
              <button
                type="button"
                onClick={() => void handleRestart()}
                className="flex h-9 flex-shrink-0 items-center gap-1.5 rounded-full bg-primary px-4 text-xs font-semibold text-primary-foreground transition-transform active:scale-95"
              >
                Restart
              </button>
            ) : null}
            {!working && !awaitingConfirm && (
              <button
                type="button"
                onClick={dismiss}
                className="flex h-7 w-7 flex-shrink-0 items-center justify-center rounded-full text-muted-foreground hover:bg-foreground/10 hover:text-foreground"
                aria-label="Dismiss"
              >
                <X className="h-3.5 w-3.5" />
              </button>
            )}
          </div>
        </motion.div>
      )}
    </AnimatePresence>
  );
}

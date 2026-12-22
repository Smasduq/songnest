import { useEffect, useState } from "react";

import { AuthComponent, type AuthMode } from "@/components/ui/sign-up";
import {
  AccountsError,
  BUILD_ACCOUNTS_URL,
  finishOAuthLogin,
  getAccountsUrl,
  login,
  resetAccountsUrl,
  signup,
  startGithubLogin,
  startGoogleLogin,
  type Session,
} from "@/lib/accounts";

/**
 * Songnest sign-in / sign-up page.
 *
 * Wraps AuthComponent (visuals untouched) with real API calls:
 * signup mode creates the account, login mode signs in. On success the
 * caller (`onAuthed`) runs the first merge + sync.
 *
 * OAuth (GitHub + Google): the provider button redirects via
 * `GET /auth/<provider>/start`; the provider returns to `/?code=…&state=…`
 * and this page exchanges the code via `POST /auth/<provider>/callback`.
 * The secret never leaves the accounts server. In Tauri bundles the same
 * buttons run the loopback flow instead (local callback server, system
 * browser) and log in without leaving the app.
 *
 * No props required besides `onAuthed`; renders full-screen.
 */

function SongnestLogo() {
  return (
    <img
      src="/songnest-logo.png"
      alt="Songnest"
      className="logo-mark h-8 w-8 rounded-full object-cover"
    />
  );
}

/** Public site hosting the Privacy Policy and Terms of Service. */
const SITE_URL = "https://songnest.smasduq.xyz";

export default function AuthPage({ onAuthed, onBack }: { onAuthed: (session: Session) => void; onBack?: () => void }) {
  const [mode, setMode] = useState<AuthMode>("signup");
  const [unreachableUrl, setUnreachableUrl] = useState<string | null>(null);
  const [oauthBusy, setOauthBusy] = useState(false);
  const [oauthError, setOauthError] = useState<string | null>(null);
  /** Current native-login phase (loopback flow only) so a stall shows
   *  where it stopped instead of a bare spinner. */
  const [oauthStep, setOauthStep] = useState<string | null>(null);
  /** Login link the app couldn't open itself (native openUrl failure) —
   *  shown with a copy button so login is never dead-ended. */
  const [oauthUrl, setOauthUrl] = useState<string | null>(null);
  const [copiedUrl, setCopiedUrl] = useState(false);

  // OAuth return trip: provider lands on `/?code=…&state=…`.
  // A denied/cancelled login returns `/?error=…` instead — surface that
  // as a real failure state, not a silent landing.
  useEffect(() => {
    const params = new URLSearchParams(window.location.search);
    const code = params.get("code");
    const error = params.get("error");
    if ((code === null || code === "") && (error === null || error === "")) return;
    if (code === null || code === "") {
      setOauthError(
        error === "access_denied"
          ? "Login was cancelled on the provider — try again when ready."
          : "Login failed before reaching Songnest — try again.",
      );
      const clean = new URL(window.location.href);
      clean.searchParams.delete("error");
      clean.searchParams.delete("error_description");
      clean.searchParams.delete("state");
      window.history.replaceState(null, "", clean.toString());
      return;
    }
    const state = params.get("state");
    setOauthBusy(true);
    setOauthError(null);
    finishOAuthLogin(code, state).then(
      ({ session }) => {
        // Drop the one-time code from the URL before continuing.
        const clean = new URL(window.location.href);
        clean.searchParams.delete("code");
        clean.searchParams.delete("state");
        window.history.replaceState(null, "", clean.toString());
        onAuthed(session);
      },
      (e: unknown) => {
        setOauthBusy(false);
        setOauthError(
          e instanceof AccountsError ? e.message : "Login failed — try again.",
        );
        const clean = new URL(window.location.href);
        clean.searchParams.delete("code");
        clean.searchParams.delete("state");
        window.history.replaceState(null, "", clean.toString());
      },
    );
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  async function handleSubmit(email: string, password: string): Promise<void> {
    try {
      const session = mode === "login" ? await login(email, password) : await signup(email, password);
      setUnreachableUrl(null);
      onAuthed(session);
    } catch (e) {
      // A runtime override pointing at a dead server is the usual cause
      // of "can't reach the server" — offer a one-click way back to the
      // URL baked into this build.
      if (e instanceof AccountsError && e.code === "unreachable") {
        setUnreachableUrl(getAccountsUrl());
      }
      throw e;
    }
  }

  async function handleOAuth(start: () => Promise<Session | null>): Promise<void> {
    if (oauthBusy) return;
    setOauthBusy(true);
    setOauthError(null);
    setOauthUrl(null);
    setCopiedUrl(false);
    setOauthStep(null);
    try {
      const session = await start();
      if (session === null) {
        // Web flow: navigated away; busy stays true until navigation.
        return;
      }
      // Native flow: loopback login completed in-app.
      setOauthBusy(false);
      setOauthStep(null);
      onAuthed(session);
    } catch (e) {
      setOauthBusy(false);
      setOauthStep(null);
      if (e instanceof AccountsError && e.code === "unreachable") {
        setUnreachableUrl(getAccountsUrl());
      }
      setOauthError(
        e instanceof AccountsError ? e.message : "Login failed — try again.",
      );
      if (e instanceof AccountsError && e.url !== undefined) {
        setOauthUrl(e.url);
      }
    }
  }

  /** Open a link: system browser in Tauri, new tab otherwise. */
  async function openLink(uri: string): Promise<void> {
    try {
      const { openUrl } = await import("@tauri-apps/plugin-opener");
      await openUrl(uri);
      return;
    } catch {
      // Fall through to web fallback.
    }
    window.open(uri, "_blank", "noopener,noreferrer");
  }

  /** Copy text to the clipboard. */
  async function copyText(text: string): Promise<boolean> {
    try {
      await navigator.clipboard.writeText(text);
      return true;
    } catch {
      return false;
    }
  }

  function useLocalServer(): void {
    resetAccountsUrl();
    setUnreachableUrl(null);
  }

  return (
    <div className="relative">
      {onBack !== undefined && (
        <button
          type="button"
          onClick={onBack}
          className="fixed left-4 top-16 z-30 rounded-full border border-border/60 bg-background/80 px-3 py-1.5 text-xs font-medium text-muted-foreground backdrop-blur hover:text-foreground md:top-4 md:left-auto md:right-4"
        >
          ← Back to app
        </button>
      )}
      <AuthComponent
        key={mode}
        logo={<SongnestLogo />}
        brandName="Songnest"
        mode={mode}
        onModeChange={setMode}
        onSubmit={handleSubmit}
        onGithub={() => void handleOAuth(() => startGithubLogin())}
        onGoogle={() => void handleOAuth(() => startGoogleLogin(setOauthStep))}
        oauthBusy={oauthBusy}
      />
      <p className="mx-auto mt-4 max-w-sm text-center text-xs text-muted-foreground">
        By continuing, you agree to our{" "}
        <button
          type="button"
          onClick={() => void openLink(`${SITE_URL}/#privacy`)}
          className="underline underline-offset-2 hover:text-foreground"
        >
          Privacy Policy
        </button>{" "}
        and{" "}
        <button
          type="button"
          onClick={() => void openLink(`${SITE_URL}/#terms`)}
          className="underline underline-offset-2 hover:text-foreground"
        >
          Terms of Service
        </button>
        .
      </p>
      {oauthError !== null && (
        <p className="mx-auto mt-4 max-w-sm text-center text-xs text-destructive">
          {oauthError}
        </p>
      )}
      {oauthBusy && oauthStep !== null && (
        <p className="mx-auto mt-4 max-w-sm text-center text-xs text-muted-foreground">
          {oauthStep}
        </p>
      )}
      {oauthUrl !== null && (
        <p className="mx-auto mt-2 max-w-sm text-center">
          <button
            type="button"
            title="Tap to copy the link"
            onClick={() => void copyText(oauthUrl).then(setCopiedUrl)}
            className="max-w-full truncate text-center font-mono text-xs text-muted-foreground underline underline-offset-2 hover:text-foreground"
          >
            {copiedUrl ? "Link copied — open it in any browser on this device." : oauthUrl}
          </button>
        </p>
      )}
      {unreachableUrl !== null && unreachableUrl !== BUILD_ACCOUNTS_URL && (
        <p className="mx-auto mt-4 max-w-sm text-center text-xs text-muted-foreground">
          Trying {unreachableUrl} —{" "}
          <button
            type="button"
            onClick={useLocalServer}
            className="underline underline-offset-2 hover:text-foreground"
          >
            use the built-in server instead
          </button>
        </p>
      )}
    </div>
  );
}

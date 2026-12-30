# Changelog

Songnest is a cross-platform music library and player built in Rust.
Releases are cut from tags like `v0.2.0`.

## v0.7.1 — 2026-12-30

Fixes ARMv7 background player notification controls and auto-play on app launch.

### Bug Fixes

- **ARMv7 notification controls**: Fixed background player controls (pause, next, prev) not working on ARMv7 devices — `AudioSession` init was blocking `AudioService.init()` on devices with older audio HAL, preventing the media notification from being created. by @Smasduq
- **Auto-play on app launch**: Fixed some devices auto-playing a song when the app opens — added defensive pause after cold-restore track load and a controller-level guard that blocks system-initiated playback before the user interacts. by @Smasduq

**Full Changelog**: https://github.com/Smasduq/songnest/compare/v0.7.0...v0.7.1


## v0.7.0 — 2026-12-30

Mobile OAuth login (Google & GitHub), lyrics sparkles and glass artwork backgrounds, 3D landing page redesign, and CI improvements.

### Features

- **Android (`mobile/`):** Add Google and GitHub OAuth login with native Google Sign-In SDK. by @Smasduq
- **Android (`mobile/`):** Add animated sparkle effects on active lyrics and frosted glass artwork backgrounds for both inline and fullscreen lyrics views, with user-configurable toggles in Settings. by @Smasduq
- **Website (`site/`):** 3D cinematic redesign with particles, bloom, and glow effects. by @Smasduq

### Fixes

- **Android (`mobile/`):** Sync song duration and cover art across devices, fix auto-play on restore. by @Smasduq
- **Android (`mobile/`):** Pass Google Web client ID as `serverClientId` and wire through CI. by @Smasduq
- **CI:** Run Android APK upload after desktop to prevent Tauri release race. by @Smasduq
- **CI:** Attribute release notes with GitHub usernames. by @Smasduq

**Full Changelog**: https://github.com/Smasduq/songnest/compare/v0.7.0-preview.1...v0.7.0


## v0.7.0-preview.1 — 2026-12-27

Preview release adding mobile authentication and cloud likes sync.

### Features

- **Android (`mobile/`):** Add authentication flow and cloud likes sync. by @Smasduq

### Fixes

- Fix changelog links and skill template to point to `Smasduq/songnest`. by @Smasduq
- Stop accounts workflow from firing on unrelated pushes. by @Smasduq

**Full Changelog**: https://github.com/Smasduq/songnest/compare/v0.5.4...v0.7.0-preview.1


## v0.6.3 — 2026-12-24

Removes the 100-track Spotify playlist import cap, adds live playlist download progress, and fixes Windows & macOS Intel desktop release packaging.

### Fixes & Improvements

- **Android (`mobile/`):** Remove the 100-track Spotify embed limit by paginating `fetchPlaylist` via Spotify Pathfinder when a playlist has 100+ tracks (up to 5,000 tracks).
- **Android (`mobile/`):** Fix playlist-wide "Download all" progress tracking and add a live **Downloading playlist · X / Y tracks** progress card inside `PlaylistDetailScreen`.
- **Desktop CI (`.github/workflows/publish-alpha.yml`, `web/`):** Bundle `bin/*` resources for Windows NSIS and pass `--target` to `build-sidecar.mjs` for macOS Intel (`x86_64-apple-darwin`).

**Full Changelog**: https://github.com/Smasduq/songnest/compare/v0.6.2...v0.6.3


## v0.6.2 — 2026-12-24

Redesigned Android home screen widgets, wavy progress bars, Nothing-style pixel fonts, and a true black AMOLED app theme.

### Features

- **Android (`mobile/`):** Redesign the 4×2 home screen widget into **Bento Deck** with an art-tinted deck card, faded Up Next queue covers, elapsed/total timestamps, and a 2×2 tactile control grid.
- **Android (`mobile/`):** Add **Wavy** (Material-style squiggly), **Nothing Dots** (segmented), and **Classic Pill** progress bar styles, plus **Nothing Dots** (`DotGothic16`), **Retro Pixel** (`Silkscreen`), **Tech Mono**, and **Modern Sans** widget fonts configurable in both Widget Studio and Settings.
- **Android (`mobile/`):** Add a **True Black AMOLED** theme mode (`#000000` background) in **Settings → THEMES**.

**Full Changelog**: https://github.com/Smasduq/songnest/compare/v0.6.1...v0.6.2


## v0.6.1 — 2026-12-23

Polishes the Android Spotify playlist import UX with live progress, artwork previews, filter chips, and haptic feedback.

### Improvements

- **Android (`mobile/`):** Add determinate progress bar + live track status during Spotify matching and saving, auto-preview on paste, clear URL button, playlist cover art preview, `All / Matched / Unmatched` filter chips, track cover thumbnails, sticky Save bar, and haptic feedback.

**Full Changelog**: https://github.com/Smasduq/songnest/compare/v0.6.0...v0.6.1


## v0.6.0 — 2026-12-23

Adds Spotify playlist import across the Rust backend, Web/Desktop UI, and Flutter Android app (both zero-config Spotify URLs and CSV/text track lists).

### Features

- **Server (`crates/server`):** Add SQLite `playlists` and `playlist_tracks` tables, playlist CRUD endpoints (`/api/playlists`), and `POST /api/import/spotify/preview` to extract public Spotify playlists via embed `__NEXT_DATA__` or Exportify CSV / plain-text track lists and match tracks concurrently against Deezer.
- **Web / Desktop (`web/`):** Add **Playlists** navigation, **Import from Spotify** flow (URL + CSV/Text tabs, match confidence preview, one-click Save, Like All, and Download All), and playlist detail playback.
- **Android (`mobile/`):** Add on-device `SpotifyImporter` and `Import Spotify` bottom sheet on the Home screen, plus explicit `android:allowBackup="true"` to help preserve app data across updates.

**Full Changelog**: https://github.com/Smasduq/songnest/compare/v0.5.1...v0.6.0


## v0.5.4 — 2026-12-27

Polishes Liquid Glass UI with palette-reactive borders, optical refraction tuning, Follow Artists, and all-glass modal sheets.

### Features

- **Android (`mobile/`):** Add Follow Artists, circular Artist profiles, and Artists filter in Library. by @Adams-404
- **Android (`mobile/`):** Upgrade all modal bottom sheets to optical Liquid Glass. by @Adams-404
- **Android (`mobile/`):** Make Liquid Glass borders and active nav platter palette-reactive and polish Now Playing. by @Adams-404
- **Android (`mobile/`):** Boost Liquid Glass refraction index, add zero-lag droplet tracking and Settings slider. by @Adams-404

### Fixes

- **Android (`mobile/`):** Pack Library Bento Grid side-by-side with rectangles and squares instead of stacked banners. by @Adams-404

**Full Changelog**: https://github.com/Smasduq/songnest/compare/v0.5.3...v0.5.4


## v0.5.3 — 2026-12-27

Introduces Liquid Glass UI engine, sliding bottom navigation, Downloads hub with A-Z jump, and Library Bento Grid.

### Features

- **Android (`mobile/`):** Add GPU optical Liquid Glass shader and surface engine. by @Adams-404
- **Android (`mobile/`):** Add iOS 26 sliding Liquid Glass bottom navigation bar. by @Adams-404
- **Android (`mobile/`):** Apply Liquid Glass surfaces to MiniPlayer, headers, and action pills. by @Adams-404
- **Android (`mobile/`):** Add Liquid Glass config, theme tokens, and Settings controls. by @Adams-404
- **Android (`mobile/`):** Add song-count-driven LibraryBentoGrid layout. by @Adams-404
- **Android (`mobile/`):** Organize Downloaded Songs hub with search, A-Z jump, artist/album groups, and Bento Grid. by @Adams-404

### Fixes

- **Android (`mobile/`):** Persist Library grid/list view, sort, and filter across tab switches. by @Adams-404
- **Android (`mobile/`):** Remove redundant Search icon from Home header. by @Adams-404

**Full Changelog**: https://github.com/Smasduq/songnest/compare/v0.5.2...v0.5.3


## v0.5.2 — 2026-12-26

Major mobile expansion with Spotify Noir UI, multi-platform playlist auto-pull, branded share studio, Account Center, and 12 palettes.

### Features

- **Android (`mobile/`):** Spotify Noir UI, multi-platform playlist auto-pull, branded PNG share studio, Account Center with `.songnest` backups, 12 palettes, 7 fonts, onboarding, and live in-app updates. by @Icedmist

### Fixes

- Clean up desktop header styling. by @Smasduq

**Full Changelog**: https://github.com/Smasduq/songnest/compare/v0.5.1...v0.5.2


## v0.5.1 — 2026-12-23

Fixes standalone Android audio streaming, offline song downloads, playback recovery, and APK packaging.

### Fixes

- Fix standalone mobile streaming and offline downloads failing with HTTP 403 by replacing the deprecated `ANDROID_VR` InnerTube client with late-2026 JS-less clients (`VISIONOS` → `IOS_PRODUCER` → `IOS` → `ANDROID`), fetching `visitorData` + InnerTube client headers, dropping hardcoded `gl: US`, and probing every candidate stream (`Range: bytes=0-1`) before handing it to the player. by @Icedmist in #28
- Add HLS audio-only `.m3u8` fallback for both streaming and segment-by-segment offline downloads (`.aac` / `.m4a`), and switch YouTube track matching to direct InnerTube `/youtubei/v1/search` with 5 ranked candidates. by @Icedmist in #28
- Fix mobile audio engine and recovery bugs: forward matched `User-Agent` headers to `just_audio`, replace the silent `FakeAudioEngine` init fallback with `DirectJustAudioEngine`, stop awaiting `AudioPlayer.play()` completion inside `loadAndPlay()`, ignore `PlayerInterruptedException` on rapid track switches, and re-resolve a fresh verified stream URL in `PlayerController._recoverStream()`. by @Icedmist in #28
- Fix "Invalid APK file" Android installation errors by enabling v1+v2+v3 APK signing with a release keystore, setting monotonic semver `versionCode`, targeting ARM ABIs (`arm64` / `armv7`) for smaller APKs, and verifying every release APK with `zipalign` and `apksigner` in CI. by @Icedmist in #26, #27

**Full Changelog**: https://github.com/Smasduq/songnest/compare/v0.5.0...v0.5.1


## v0.5.0 — 2026-12-23

First release of the native Flutter Android app with standalone on-device playback, reliable chunked offline downloads, and automated multi-platform GitHub Releases.

### Features

- Native Flutter Android app (`mobile/`) with standalone on-device playback,
  search tabs (Songs, Albums, Artists, Playlists), Artist & Album detail pages,
  custom playlists, genre chips, recently played history, 60fps time-synced
  lyrics, dynamic artwork themes, sleep timer, system equalizer shortcut,
  storage manager, diagnostics, and in-place Android APK updater. by @Icedmist in #2, #4, #6, #8, #10, #13, #15, #17, #19, #21, #23
- Automated GitHub Releases workflow (`Release Songnest`) now builds and
  publishes Flutter Android APKs (`arm64`, `armv7`, and `universal`) alongside
  desktop installers on every `v*` tag or manual dispatch, and points in-app
  update checks to `Icedmist/songnest`. by @Icedmist in #24

### Fixes

- Fix mobile offline song downloads stalling or failing on YouTube streams by
  switching from un-ranged GETs to bounded 512 KB HTTP `Range` chunked
  downloads with `&range=` query fallback, multi-client (`ANDROID_VR` →
  `ANDROID` → `IOS` → `youtube_explode_dart`) re-resolution on HTTP 403/410,
  multi-candidate YouTube matching when the top result is unplayable,
  automatic temporary-file cleanup, and clearer error toasts. by @Icedmist in #24
- Windows (and every desktop platform) now looks for the bundled backend
  next to the running app as well as in the resource directory, and never
  falls back to the build machine's `target/` path. Release builds no
  longer embed that path, and a missing backend can no longer make the app
  spawn itself. The backend is restarted if it exits, and a launch failure
  now shows the searched paths on the offline screen instead of a silent
  "offline", with diagnostics in `songnest.log`/`backend.log` in the app
  data folder. by @Smasduq
- `npm run desktop:build` works on Windows: the sidecar is built and copied
  by a small Node script instead of a Unix-only `cp`. The release workflow
  also fails if the Windows installer is missing `bin/songnest.exe`. by @Smasduq

**Full Changelog**: https://github.com/Smasduq/songnest/compare/v0.4.3...v0.5.0


## v0.4.4 — 2026-12-24

Major Android update with Bento Deck home screen widgets, wavy progress bars, Nothing-style pixel fonts, true black AMOLED theme, unlimited Spotify playlist import, and live playlist download progress.

### Features & Improvements

- **Android Widgets (`mobile/`):** Redesign the 4×2 home screen widget into **Bento Deck** with an art-tinted deck card, faded Up Next queue covers, elapsed/total timestamps, and a 2×2 tactile control grid.
- **Android Widgets (`mobile/`):** Add **Wavy**, **Nothing Dots**, and **Classic Pill** progress bar styles, plus **Nothing Dots** (`DotGothic16`), **Retro Pixel** (`Silkscreen`), **Tech Mono**, and **Modern Sans** widget fonts configurable in Widget Studio and Settings.
- **Android Theme (`mobile/`):** Add a **True Black AMOLED** theme mode (`#000000` background) in **Settings → THEMES**.
- **Spotify Import (`mobile/`):** Remove the 100-track Spotify embed limit by paginating `fetchPlaylist` via Spotify Pathfinder for playlists with 100+ tracks.
- **Playlist Downloads (`mobile/`):** Fix playlist-wide "Download all" progress tracking and add a live **Downloading playlist · X / Y tracks** progress card inside `PlaylistDetailScreen`.
- **Desktop CI (`.github/workflows/publish-alpha.yml`, `web/`):** Bundle `bin/*` resources for Windows NSIS and fix `CARGO_BUILD_TARGET` / `--target` sidecar handling.

**Full Changelog**: https://github.com/Smasduq/songnest/compare/v0.4.3...v0.4.4


## v0.4.3 — 2026-11-10

A small release that makes the phone app recover when its on-device API
starts late.

### Fixes

- Android no longer stays on the offline screen when the on-device API
  starts after the UI has loaded. The server now reserves its port before
  the slower startup work and retries briefly if a previous process still
  holds it, and the app retries the first health check and library load
  with backoff instead of giving up after one attempt. This mostly affects
  slower 32-bit phones and in-place updates. by @Smasduq in #6

### Improvements

- The download site now fits phones without horizontal panning, and adds
  an analytics page with cumulative download totals, platform and release
  breakdowns, and top files. Download counts exclude signatures and
  updater metadata, and the unused Arch Linux install card is gone. by @Smasduq

**Full Changelog**: https://github.com/Smasduq/songnest/compare/v0.4.2...v0.4.3

## v0.4.2 — 2026-11-06

Streaming and downloads work again in the standalone Android app.

### Fixes

- Android search now resolves results as a flat list, the same way the
  desktop build does. It used to fully extract every result, so a single
  unavailable or age-restricted video aborted the whole search and both
  streaming and downloads failed with no match. by @Smasduq
- A phone search or stream resolve now times out instead of leaving a
  download stuck at 0% forever. by @Smasduq
- Diagnostics no longer offers the desktop browser cookie import on
  Android, which cannot read a desktop browser's cookie store, and
  explains how to paste or copy `cookies.txt` instead. by @Smasduq

**Full Changelog**: https://github.com/Smasduq/songnest/compare/v0.4.1...v0.4.2

## v0.4.1 — 2026-10-29

A small bug-fix release for downloads and Android navigation.

### Improvements

- Songnest is no longer described as an early alpha. The README and
  website now present it as a released app, with Android called out as
  the newest platform. by @Smasduq

### Fixes

- Android's hardware and gesture back button now goes back through the
  app instead of closing it. It dismisses an open sheet, leaves the
  sign-in screen, and pops the in-app page stack; only a press from the
  home root exits the app. by @Smasduq
- Deleted songs no longer stay marked Downloaded and block a re-download.
  Deleting a song clears its Deezer ID from the local registry, the
  registry reconciles with the on-disk library on every refresh, and Now
  Playing checks live library membership instead of a row's ID prefix.
  by @Smasduq
- Failed download retries no longer report "download failed" when the
  track is already on disk or already queued. "Already in library" is
  treated as the success it is, a retry waits on the existing queued job,
  and the server requeues download jobs left active by a previous
  shutdown. by @Smasduq

**Full Changelog**: https://github.com/Smasduq/songnest/compare/v0.4.0...v0.4.1

## v0.4.0 — 2026-10-19

Updates now install in place on Android, and the phone build is much
lighter. The player was reworked on Android (Media3) and the queue now
survives a restart.

### Features

- Android updates are installed in place through Android's session
  installer. Pressing Update downloads the APK, hands it to the system,
  and Android asks you to confirm with one tap; your library and likes are
  kept. Android always shows its own confirmation for an app that is not
  on Google Play.
- Android background playback now runs on Media3, with a command queue so
  play, pause, next, previous, and seek stay in order, plus lockscreen and
  notification controls.
- The play queue keeps pending and up-next tracks and remembers the
  playback position across restarts.
- Added a shuffle button to the desktop player bar.
- Join the [Songnest WhatsApp community](https://chat.whatsapp.com/COutxvPnS4J3W5vyDSeWxv)
  from the app's settings, the website, or the README for release news,
  early builds, and support.

### Improvements

- Android releases now ship single-ABI APKs alongside the universal one.
  The ~156 MB universal APK (all four ABIs) is rejected as an invalid
  package by some installers, including Transsion/HiOS on Android 15 Go;
  the armeabi-v7a build is ~69 MB and installs cleanly. The blanket
  `abiFilters` in `defaultConfig` was also removed — it forced every ABI
  into every variant, so `-t armv7` still produced a 156 MB file.
- The in-app updater now picks the APK matching the phone's CPU family
  instead of whichever `.apk` sorted first, which handed Android users the
  156 MB universal build.
- Pressing Update on Android no longer looks like it did nothing, and no
  longer sends you into the browser.
- Deleting a song is now deferred ~6s and the bottom toast gains an Undo
  button, so an accidental delete is a tap away from being cancelled.
- Swipe actions on a song card are icon-only and appear on a short drag.
- The download site picks the right build for your device and explains how
  to install it, so non-technical users are not left guessing.

### Fixes

- Fixed YouTube matching serving the wrong recording. Search now inspects
  every candidate instead of only each query's top hit and rejects live,
  acoustic, karaoke, remix, slowed, "1 hour loop", lyric-video and
  foreign-language re-uploads that Deezer did not ask for — so "One Dance"
  no longer resolves to the SNL performance, "Love To Lose" to the
  acoustic cut, "Beauty And A Beat" to a Spanish re-upload, or "STAY" to
  its lyric video. Deezer tracks are audio, so an "Official Audio" upload
  now outranks an "Official Video"/music video, and the artist's own
  plain-titled master is preferred over a verbosely-titled video that
  merely names every collaborator. When only a wrong cut exists the track
  now honestly 404s instead of playing something wrong, and a query that
  times out no longer aborts the whole search. Cached matches from the old
  scorer are re-searched once.
- Deleting a song now clears its cached Deezer→YouTube match, download
  history and in-memory stream URL, so re-downloading it genuinely
  re-searches YouTube instead of replaying the exact recording you
  deleted.
- Fixed the update page on Windows and Linux. The `latest.json` job matched
  Tauri v1 updater artifact names (`.nsis.zip`, `.msi.zip`,
  `.AppImage.tar.gz`) that v2 no longer emits, so both platforms were
  silently omitted and those devices reported "up to date" while a signed
  installer sat in the release. It now matches the v2 artifacts
  (`*-setup.exe`, `*.AppImage`).
- Fixed Android release APK signing.
- Android builds now ask for `REQUEST_INSTALL_PACKAGES`, which Android
  requires before it will install an update.

**Full Changelog**: https://github.com/Smasduq/songnest/compare/v0.3.1...v0.4.0

## v0.3.1 — 2026-10-17

- Fixed mobile YouTube matching for remixes: search now considers more
  candidates and reads Deezer's separate version field, rejecting the
  plain original when Deezer identifies a remix. Existing cached matches
  are invalidated and searched again.
- Fixed Windows desktop startup by locating the bundled backend executable
  and launching it without opening a console window.

## v0.3.0 — 2026-10-15

- Time-synced lyrics (LRCLIB, no key): synced lines with the active line
  highlighted and auto-centered, click-to-seek, and a per-track ±ms offset
  saved in SQLite. Plain-lyrics fallback, Instrumental detection, and an
  honest "not found" — fetches are cached, prefetched at download time,
  and work offline. Desktop gets a full lyrics page over ambient artwork
  (player-bar icon); the mobile sheet keeps a large inline panel.
- Smarter YouTube matching: remixes/live/acoustic versions no longer lose
  to the plain original, collaborations credit every artist, and stale
  wrong matches from older scorers are re-searched once automatically.
  Lyric failures now say what actually happened (no lyrics vs service
  down vs outdated backend) instead of a blanket "not found".
- Desktop chrome flattened Firefox-style with the sidebar and header
  joined; header search tints with the artwork palette.
- Accounts: visible native-login phase, 20s timeout on API calls, fixed
  native Google login, live search autocomplete.
- Search results stay visible while the picked song resolves and plays.

## v0.2.0 — 2026-10-14

- In-app updates: new App updates page (sidebar, settings, `#update`).
  Desktop installs signed updater bundles in place with progress and
  relaunch; mobile and browser get one Update button that picks the right
  file automatically. `latest.json` is published with every release.
- Downloaded state is persistent everywhere: song cards, the now-playing
  sheet, and the desktop sidebar all read one registry seeded from the
  on-disk library, so Downloaded survives re-renders and restarts (and
  reverts when a track is deleted).
- Edit-profile modal: change username and email together, with per-field
  errors; the session and header update immediately (`PUT /me/email`).
- GitHub device flow copies the code to the clipboard automatically (tap
  to copy again); provider login failures report specific messages
  instead of the generic password error.
- Android: local builds sign with the release keystore, so updates
  install over the old app after one final reinstall; native audio
  plugin targets SDK 26/36 (compileSdk 36, minSdk 26).
- Release pipeline signs desktop updater artifacts and Android APKs from
  GitHub secrets; the accounts API redeploys on release publish.
- Release notes are generated from this changelog plus post-tag commits
  (appended at the bottom), so late fixes never miss the release page.

## v0.1.0 — 2026-10-14

- Hosted accounts (Neon Postgres + Vercel): email/password sign-up and
  sign-in, GitHub and Google login (redirect on web, loopback + device
  flows on desktop/mobile), liked-song sync across devices, editable
  usernames, and profile photos stored in Neon Object Storage.
- Desktop and mobile bundles talk to the production API; local `vite dev`
  keeps using the loopback servers.
- Linux AppImage bundles the GStreamer media framework, fixing the
  WebKitWebProcess crash on every song play.
- Background playback on both platforms: Android plays through a native
  Media3 service (notification, lockscreen controls, audio focus, survives
  backgrounding); desktop hides to the system tray instead of quitting on
  close, with tray transport actions and OS media-key metadata.
  Phone queue/transport logic is unchanged — only the audio engine swaps.
- Android lockscreen/notification card shows the song cover with
  prev/play/next (vendored player fork, see
  `web/src-tauri/plugins/native-audio/FORK.md`); track buttons forward
  into the app queue, so repeat/shuffle keep working from the lockscreen.

## v0.1.0-alpha.2 — 2026-10-07

- Offline and empty states with big centered icons instead of
  "is the server reachable" text, plus a startup backfill that refreshes
  stale single-artist rows.
- Every credited artist shown on songs (search, suggestions, library,
  likes, downloads, file tags) — e.g. "FOLA, Ayra Starr".
- Queue rework: Up next lists only explicitly added songs, drag up/down
  to reorder, swipe to remove, optimistic add with toast, sequential
  next/auto-advance, tap-guard so swipes never start playback.
- Mobile now-playing sheet with fullscreen detent and queue view,
  ambient cover glow on the sheet and bars, buffering
  ("Getting the song ready…") state, drag-to-seek with hover preview.
- Custom main-page scrollbar, right-click song menus, hover play buttons,
  vertical card menus, theme-colored playing waves on song cards.

- YouTube cookies can be installed from the app (Downloader diagnostics),
  same file the desktop reads — stops downloads stalling after a few
  anonymous fetches.
- Android releases are signed, so they install on any device.
- Linux AppImage builds on Ubuntu 24.04 (modern bundled WebKit).
- Windows alpha ships NSIS-only (MSI rejects the alpha version tag).
- iOS builds paused; desktop, Android, and site keep shipping.

## v0.1.0-alpha.1 — 2026-10-07

First public alpha. Desktop (Linux, macOS, Windows) and Android.

- Search any song or artist, stream full tracks, download for offline,
  like songs, queue and repeat/shuffle.
- Android runs its own backend on-device: real yt-dlp on embedded
  Python, no previews, no account needed.
- Now-playing sheet with volume, transport controls, and queue.
- Mobile-first UI: bottom navigation, swipe actions, glass header.
- Landing + downloads site.

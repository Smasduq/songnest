# Songnest Flutter Android Progress

## Completed Milestones
- **Milestone 1 — Flutter Scaffold, Design System, API Clients & Shell**
  - **Issue**: #1
  - **PR**: https://github.com/Icedmist/songnest/pull/2
  - **Commit**: `38fac6f`
  - **Summary**: Scaffolded `mobile/` (`com.songnest.app`, `minSdk 26`, `targetSdk 36`, Songnest logo & launcher icons), implemented OKLCH Light/Dark/System themes, frosted glass primitives, `MusicApiClient` (all `crates/server` endpoints), `AccountsApiClient` (all `crates/accounts` endpoints with single-flight token rotation), `ArtworkColorExtractor`, `PrefsStore`, `SecureTokenStore`, `NavigationController` (`PopScope` back priority), `ToastHost`, `SettingsSheet`, and `AppShell` with exponential backoff health boot.
  - **Verification**: `flutter analyze` (0 issues), `flutter test` (18/18 passed).
- **Milestone 2 — Embedded On-Device Android Backend (Rust + Chaquopy)**
  - **Issue**: #3
  - **PR**: https://github.com/Icedmist/songnest/pull/4
  - **Commit**: `bcaa132`
  - **Summary**: Added `crates/android-ffi` cdylib JNI bridge (`ndk-context` + `songnest_server::run` with `songnestpy`), excluded it from desktop workspace builds, bundled `songnestpy.py` with opt-in Chaquopy 17.0.0 (Python 3.11 + `yt-dlp==2026.08.19`), wired `NativeBackend.kt`, `MainActivity.kt` `com.songnest.app/backend` channel, Dart `NativeBackendChannel`, and `mobile/scripts/build-android-backend.sh`.
  - **Verification**: `flutter analyze` (0 issues), `flutter test` (21/21 passed).

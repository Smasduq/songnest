# Songnest Mobile (Flutter Android)

Native Flutter Android client for Songnest with full feature parity for music discovery, search & autocomplete, offline library downloads, likes, background lockscreen playback, 60fps time-synced lyrics, downloader diagnostics, and in-place Android APK updates.

## Architecture

- **UI & State (`lib/`)**: Flutter 3.47+ + Riverpod (`flutter_riverpod`) with Songnest's OKLCH dark/light themes, frosted glass bars, ambient blurred album art, and artwork-derived adaptive colors.
- **Background Playback**: `audio_service` + `just_audio` + `audio_session` (`AudioService` MediaSession foreground service, lockscreen artwork & controls, headphone unplug pause).
- **On-Device Music Backend (`crates/android-ffi` + Chaquopy)**:
  - Runs `crates/server` in-process on `127.0.0.1:8787` backed by `songnestpy.py` (`yt-dlp`) on embedded CPython 3.11.
  - Also supports connecting to any LAN `songnest serve` server via **Settings → Server connection (Advanced)**.

## Development & Verification

```bash
cd mobile
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```

### Standalone On-Device Build (Rust + Chaquopy)

```bash
# 1. Cross-compile crates/android-ffi into mobile/android/app/src/main/jniLibs/
./mobile/scripts/build-android-backend.sh arm64-v8a,armeabi-v7a

# 2. Build APK with embedded Python 3.11 + yt-dlp (Chaquopy)
cd mobile
SONGNEST_BUILD_PYTHON=/path/to/python3.11 flutter build apk --release -PsongnestEmbeddedPython=true
```

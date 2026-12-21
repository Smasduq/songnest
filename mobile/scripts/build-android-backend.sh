#!/usr/bin/env bash
set -euo pipefail

# Cross-compile crates/android-ffi into Flutter's jniLibs directory.
# Prerequisites:
#   rustup target add aarch64-linux-android armv7-linux-androideabi
#   cargo install cargo-ndk
#   ANDROID_NDK_HOME set (e.g. /home/snow/development/android-sdk/ndk/28.2.13676358)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
OUT_DIR="$REPO_ROOT/mobile/android/app/src/main/jniLibs"

ABIS="${1:-arm64-v8a,armeabi-v7a}"
IFS=',' read -ra TARGET_LIST <<< "$ABIS"

ARGS=()
for abi in "${TARGET_LIST[@]}"; do
  ARGS+=(-t "$abi")
done

echo "Building libsongnest_mobile.so for: $ABIS -> $OUT_DIR"
mkdir -p "$OUT_DIR"

cargo ndk \
  "${ARGS[@]}" \
  --platform 26 \
  -o "$OUT_DIR" \
  build --release \
  --manifest-path "$REPO_ROOT/crates/android-ffi/Cargo.toml"

echo "Done. Built libraries:"
find "$OUT_DIR" -name 'libsongnest_mobile.so' -exec ls -lh {} +

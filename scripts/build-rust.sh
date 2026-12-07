#!/usr/bin/env sh
set -eu

PROFILE="${1:-release}"
ROOT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
RUST_DIR="${ROOT_DIR}/rust"
TARGET_DIR="${RUST_DIR}/target"
HEADERS_DIR="${RUST_DIR}/include"
XCFRAMEWORK_DIR="${TARGET_DIR}/PetitZstdFFI.xcframework"

export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-14.6}"

case "$PROFILE" in
  release)
    echo "Building petit-zstd (release, macOS ${MACOSX_DEPLOYMENT_TARGET}+)..."
    cargo build --manifest-path "${RUST_DIR}/Cargo.toml" --release
    LIB_PATH="${TARGET_DIR}/release/libpetit_zstd.a"
    ;;
  debug)
    echo "Building petit-zstd (debug, macOS ${MACOSX_DEPLOYMENT_TARGET}+)..."
    cargo build --manifest-path "${RUST_DIR}/Cargo.toml"
    LIB_PATH="${TARGET_DIR}/debug/libpetit_zstd.a"
    ;;
  *)
    echo "Error: unsupported Cargo profile '${PROFILE}' (expected 'release' or 'debug')." >&2
    exit 1
    ;;
esac

if [ ! -f "$LIB_PATH" ]; then
  echo "Error: static library not found at ${LIB_PATH}" >&2
  exit 1
fi

rm -rf "$XCFRAMEWORK_DIR"
xcodebuild -create-xcframework \
  -library "$LIB_PATH" \
  -headers "$HEADERS_DIR" \
  -output "$XCFRAMEWORK_DIR" >/dev/null

echo "Created ${XCFRAMEWORK_DIR}"

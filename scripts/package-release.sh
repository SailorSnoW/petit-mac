#!/usr/bin/env sh
set -eu

# Builds, signs, optionally notarizes, and packages PetitMac into:
#   - dist/PetitMac-<version>-<arch>.dmg
#   - dist/PetitMac-<version>-<arch>.zip
#   - dist/SHA256SUMS.txt
#
# Environment variables:
#   APP_VERSION                      Override version (defaults to latest git tag without 'v', or 0.1.0)
#   APP_BUILD                        Override build number (defaults to git commit count)
#   CODESIGN_IDENTITY                Code signing identity (defaults to '-' ad-hoc)
#   KEYCHAIN_PATH                    Optional keychain path for codesign (used in CI)
#   APPLE_NOTARIZE                   Set to '1' to require notarization via App Store Connect API key
#   APP_STORE_CONNECT_API_KEY_PATH   Path to AuthKey_<KEY_ID>.p8
#   APP_STORE_CONNECT_API_KEY_ID     App Store Connect API Key ID
#   APP_STORE_CONNECT_API_ISSUER_ID  App Store Connect API Issuer UUID

ROOT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$ROOT_DIR"

APP_NAME="PetitMac"
DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
ARCH="${ARCH:-$(uname -m)}"
CODESIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
APPLE_NOTARIZE="${APPLE_NOTARIZE:-0}"

if [ -z "${APP_VERSION:-}" ]; then
  GIT_TAG="$(git -C "$ROOT_DIR" describe --tags --abbrev=0 2>/dev/null || true)"
  if [ -n "$GIT_TAG" ]; then
    APP_VERSION="$(printf '%s' "$GIT_TAG" | sed 's/^v//')"
  else
    APP_VERSION="0.1.0"
  fi
fi

APP_BUILD="${APP_BUILD:-$(git -C "$ROOT_DIR" rev-list --count HEAD 2>/dev/null || echo '1')}"

export APP_VERSION
export APP_BUILD
export CODESIGN_IDENTITY

ARTIFACT_BASE="${APP_NAME}-${APP_VERSION}-${ARCH}"
ZIP_PATH="${DIST_DIR}/${ARTIFACT_BASE}.zip"
DMG_PATH="${DIST_DIR}/${ARTIFACT_BASE}.dmg"
CHECKSUMS_PATH="${DIST_DIR}/SHA256SUMS.txt"

should_notarize=0
if [ "$APPLE_NOTARIZE" = "1" ]; then
  should_notarize=1
elif [ -n "${APP_STORE_CONNECT_API_KEY_PATH:-}" ] && [ -n "${APP_STORE_CONNECT_API_KEY_ID:-}" ] && [ -n "${APP_STORE_CONNECT_API_ISSUER_ID:-}" ]; then
  should_notarize=1
fi

if [ "$should_notarize" -eq 1 ]; then
  if [ "$CODESIGN_IDENTITY" = "-" ]; then
    echo "Error: Apple notarization requires a Developer ID Application CODESIGN_IDENTITY (not ad-hoc '-')." >&2
    exit 1
  fi
  if [ -z "${APP_STORE_CONNECT_API_KEY_PATH:-}" ] || [ ! -f "$APP_STORE_CONNECT_API_KEY_PATH" ]; then
    echo "Error: APP_STORE_CONNECT_API_KEY_PATH is missing or does not exist." >&2
    exit 1
  fi
  if [ -z "${APP_STORE_CONNECT_API_KEY_ID:-}" ] || [ -z "${APP_STORE_CONNECT_API_ISSUER_ID:-}" ]; then
    echo "Error: APP_STORE_CONNECT_API_KEY_ID and APP_STORE_CONNECT_API_ISSUER_ID are required for notarization." >&2
    exit 1
  fi
fi

notarize_artifact() {
  artifact_path="$1"
  echo "Submitting $(basename "$artifact_path") to Apple notarization service..."
  xcrun notarytool submit "$artifact_path" \
    --key "$APP_STORE_CONNECT_API_KEY_PATH" \
    --key-id "$APP_STORE_CONNECT_API_KEY_ID" \
    --issuer "$APP_STORE_CONNECT_API_ISSUER_ID" \
    --wait
}

echo "Step 1/4: Building and signing ${APP_NAME}.app (v${APP_VERSION}, ${ARCH})..."
sh "${ROOT_DIR}/scripts/bundle-app.sh" release

rm -f "$ZIP_PATH" "$DMG_PATH" "$CHECKSUMS_PATH"

echo "Step 2/4: Creating ZIP archive (${ZIP_PATH})..."
ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"

if [ "$should_notarize" -eq 1 ]; then
  notarize_artifact "$ZIP_PATH"

  echo "Stapling notarization ticket to ${APP_BUNDLE}..."
  xcrun stapler staple "$APP_BUNDLE"
  xcrun stapler validate "$APP_BUNDLE"
  spctl --assess --type execute --verbose=4 "$APP_BUNDLE"

  echo "Repackaging ZIP with stapled app bundle..."
  rm -f "$ZIP_PATH"
  ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"
fi

echo "Step 3/4: Creating DMG installer (${DMG_PATH})..."
DMG_STAGING_DIR="$(mktemp -d "${TMPDIR:-/tmp}/petitmac-dmg.XXXXXX")"
trap 'rm -rf "$DMG_STAGING_DIR"' EXIT
cp -R "$APP_BUNDLE" "${DMG_STAGING_DIR}/${APP_NAME}.app"

if command -v create-dmg >/dev/null 2>&1; then
  create-dmg \
    --volname "Petit Mac" \
    --volicon "${APP_BUNDLE}/Contents/Resources/AppIcon.icns" \
    --window-pos 200 120 \
    --window-size 600 400 \
    --icon-size 100 \
    --icon "${APP_NAME}.app" 175 190 \
    --hide-extension "${APP_NAME}.app" \
    --app-drop-link 425 190 \
    --no-internet-enable \
    --hdiutil-quiet \
    "$DMG_PATH" \
    "$DMG_STAGING_DIR"
else
  echo "Warning: create-dmg not found; falling back to hdiutil." >&2
  ln -s /Applications "${DMG_STAGING_DIR}/Applications"
  hdiutil create \
    -volname "Petit Mac" \
    -srcfolder "$DMG_STAGING_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH"
fi

if [ "$CODESIGN_IDENTITY" != "-" ]; then
  echo "Signing DMG (${DMG_PATH})..."
  set -- codesign --force --timestamp --sign "$CODESIGN_IDENTITY"
  if [ -n "${KEYCHAIN_PATH:-}" ]; then
    set -- "$@" --keychain "$KEYCHAIN_PATH"
  fi
  "$@" "$DMG_PATH"
  codesign --verify --verbose=2 "$DMG_PATH"
fi

if [ "$should_notarize" -eq 1 ]; then
  notarize_artifact "$DMG_PATH"

  echo "Stapling notarization ticket to ${DMG_PATH}..."
  xcrun stapler staple "$DMG_PATH"
  xcrun stapler validate "$DMG_PATH"
  spctl --assess --type open --context context:primary-signature --verbose=4 "$DMG_PATH"
fi

echo "Step 4/4: Generating SHA-256 checksums (${CHECKSUMS_PATH})..."
(
  cd "$DIST_DIR"
  shasum -a 256 "$(basename "$DMG_PATH")" "$(basename "$ZIP_PATH")" > "$(basename "$CHECKSUMS_PATH")"
)

cat "$CHECKSUMS_PATH"
echo "Release artifacts ready in ${DIST_DIR}:"
echo "  - ${DMG_PATH}"
echo "  - ${ZIP_PATH}"
echo "  - ${CHECKSUMS_PATH}"

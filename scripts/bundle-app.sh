#!/usr/bin/env sh
set -eu

CONFIG="${1:-release}"
ROOT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
APP_NAME="PetitMac"
APP_BUNDLE="${ROOT_DIR}/dist/${APP_NAME}.app"
if [ -z "${APP_VERSION:-}" ]; then
  GIT_TAG="$(git -C "$ROOT_DIR" describe --tags --abbrev=0 2>/dev/null || true)"
  if [ -n "$GIT_TAG" ]; then
    APP_VERSION="$(printf '%s' "$GIT_TAG" | sed 's/^v//')"
  else
    APP_VERSION="0.1.0"
  fi
fi
APP_BUILD="${APP_BUILD:-$(git -C "$ROOT_DIR" rev-list --count HEAD 2>/dev/null || echo '1')}"
CODESIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
SPARKLE_FEED_URL="${SPARKLE_FEED_URL:-https://github.com/SailorSnoW/petit-mac/releases/latest/download/appcast.xml}"
SPARKLE_PUBLIC_ED_KEY="${SPARKLE_PUBLIC_ED_KEY:-/CA2P4Tw2l3zzE6wj6nWgZZhGIiwgAOLAISb4P2s3KI=}"

cd "$ROOT_DIR"

sh "${ROOT_DIR}/scripts/build-rust.sh" release

echo "Building ${APP_NAME} (${CONFIG}, v${APP_VERSION} build ${APP_BUILD})..."
swift build -c "$CONFIG"
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"
EXECUTABLE="${BIN_DIR}/${APP_NAME}"

if [ ! -x "$EXECUTABLE" ]; then
  echo "Error: executable not found at ${EXECUTABLE}" >&2
  exit 1
fi

SPARKLE_FRAMEWORK=""
if [ -d "${BIN_DIR}/Sparkle.framework" ]; then
  SPARKLE_FRAMEWORK="${BIN_DIR}/Sparkle.framework"
else
  SPARKLE_FRAMEWORK="$(find "${ROOT_DIR}/.build/artifacts" -path "*/Sparkle.xcframework/macos-*/Sparkle.framework" -type d 2>/dev/null | head -n 1 || true)"
fi

if [ -z "$SPARKLE_FRAMEWORK" ] || [ ! -d "$SPARKLE_FRAMEWORK" ]; then
  echo "Error: Sparkle.framework not found in ${BIN_DIR} or .build/artifacts" >&2
  exit 1
fi

rm -rf "$APP_BUNDLE"
mkdir -p "${APP_BUNDLE}/Contents/MacOS" "${APP_BUNDLE}/Contents/Resources" "${APP_BUNDLE}/Contents/Frameworks"
cp "$EXECUTABLE" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
ditto "$SPARKLE_FRAMEWORK" "${APP_BUNDLE}/Contents/Frameworks/Sparkle.framework"

if [ -f "${ROOT_DIR}/THIRD_PARTY_LICENSES.md" ]; then
  cp "${ROOT_DIR}/THIRD_PARTY_LICENSES.md" "${APP_BUNDLE}/Contents/Resources/THIRD_PARTY_LICENSES.md"
fi

if ! otool -l "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}" | grep -q "@executable_path/../Frameworks"; then
  install_name_tool -add_rpath "@executable_path/../Frameworks" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
fi

echo "Generating app icon..."
swift "${ROOT_DIR}/scripts/generate-icon.swift" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"

cat > "${APP_BUNDLE}/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleDisplayName</key>
  <string>Petit Mac</string>
  <key>CFBundleExecutable</key>
  <string>PetitMac</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>dev.petitmac.launcher</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>Petit Mac</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>${APP_VERSION}</string>
  <key>CFBundleVersion</key>
  <string>${APP_BUILD}</string>
  <key>LSApplicationCategoryType</key>
  <string>public.app-category.utilities</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.6</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSHumanReadableCopyright</key>
  <string>GNU GPL v3.0 or later — Unofficial community tool, not affiliated with HoYoverse / Cognosphere.</string>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
  <key>SUEnableAutomaticChecks</key>
  <true/>
  <key>SUFeedURL</key>
  <string>${SPARKLE_FEED_URL}</string>
  <key>SUPublicEDKey</key>
  <string>${SPARKLE_PUBLIC_ED_KEY}</string>
  <key>SUScheduledCheckInterval</key>
  <integer>86400</integer>
</dict>
</plist>
EOF

sign_target() {
  target_path="$1"
  if [ "$CODESIGN_IDENTITY" = "-" ]; then
    codesign --force --sign - "$target_path"
  else
    set -- codesign --force --options runtime --timestamp --sign "$CODESIGN_IDENTITY"
    if [ -n "${KEYCHAIN_PATH:-}" ]; then
      set -- "$@" --keychain "$KEYCHAIN_PATH"
    fi
    "$@" "$target_path"
  fi
}

echo "Signing ${APP_BUNDLE} (identity: ${CODESIGN_IDENTITY})..."
SPARKLE_CURRENT="${APP_BUNDLE}/Contents/Frameworks/Sparkle.framework/Versions/Current"
if [ -d "${SPARKLE_CURRENT}/XPCServices/Installer.xpc" ]; then
  sign_target "${SPARKLE_CURRENT}/XPCServices/Installer.xpc"
fi
if [ -d "${SPARKLE_CURRENT}/XPCServices/Downloader.xpc" ]; then
  sign_target "${SPARKLE_CURRENT}/XPCServices/Downloader.xpc"
fi
if [ -f "${SPARKLE_CURRENT}/Autoupdate" ]; then
  sign_target "${SPARKLE_CURRENT}/Autoupdate"
fi
if [ -d "${SPARKLE_CURRENT}/Updater.app" ]; then
  sign_target "${SPARKLE_CURRENT}/Updater.app"
fi
sign_target "${APP_BUNDLE}/Contents/Frameworks/Sparkle.framework"
sign_target "$APP_BUNDLE"

echo "Verifying code signature..."
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"

echo "App bundle created at ${APP_BUNDLE}"

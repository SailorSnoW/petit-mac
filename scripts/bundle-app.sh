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

rm -rf "$APP_BUNDLE"
mkdir -p "${APP_BUNDLE}/Contents/MacOS" "${APP_BUNDLE}/Contents/Resources"
cp "$EXECUTABLE" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"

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
</dict>
</plist>
EOF

echo "Signing ${APP_BUNDLE} (identity: ${CODESIGN_IDENTITY})..."
if [ "$CODESIGN_IDENTITY" = "-" ]; then
  codesign --force --sign - "$APP_BUNDLE"
else
  set -- codesign --force --options runtime --timestamp --sign "$CODESIGN_IDENTITY"
  if [ -n "${KEYCHAIN_PATH:-}" ]; then
    set -- "$@" --keychain "$KEYCHAIN_PATH"
  fi
  "$@" "$APP_BUNDLE"
fi

echo "Verifying code signature..."
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"

echo "App bundle created at ${APP_BUNDLE}"

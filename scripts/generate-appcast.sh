#!/usr/bin/env sh
set -eu

# Generates a Sparkle 2 appcast.xml signed with an EdDSA private key.
#
# Required environment variables:
#   ARCHIVE_PATH               Path to the release .zip archive (e.g. dist/PetitMac-0.2.0-arm64.zip)
#   APP_VERSION                Short version string without leading 'v' (e.g. 0.2.0)
#   APP_BUILD                  Monotonic build number matching CFBundleVersion
#
# Optional environment variables:
#   RELEASE_TAG                Git tag name (defaults to v${APP_VERSION})
#   REPO_SLUG                  GitHub owner/repo (defaults to SailorSnoW/petit-mac)
#   MIN_SYSTEM_VERSION         Minimum macOS version (defaults to 14.6)
#   OUTPUT_PATH                Output appcast path (defaults to dist/appcast.xml)
#   SIGN_UPDATE_BIN            Path to Sparkle's sign_update CLI (defaults to sign_update on PATH)
#   SPARKLE_PRIVATE_ED_KEY     Raw EdDSA private key passed via stdin (preferred in CI)
#   SPARKLE_PRIVATE_ED_KEY_FILE Path to file containing the EdDSA private key
#   SPARKLE_KEYCHAIN_ACCOUNT   Keychain account name when signing locally (defaults to dev.petitmac.launcher)

if [ -z "${ARCHIVE_PATH:-}" ] || [ ! -f "$ARCHIVE_PATH" ]; then
  echo "Error: ARCHIVE_PATH must point to an existing release archive." >&2
  exit 1
fi

if [ -z "${APP_VERSION:-}" ]; then
  echo "Error: APP_VERSION is required." >&2
  exit 1
fi

if [ -z "${APP_BUILD:-}" ]; then
  echo "Error: APP_BUILD is required." >&2
  exit 1
fi

RELEASE_TAG="${RELEASE_TAG:-v${APP_VERSION}}"
REPO_SLUG="${REPO_SLUG:-SailorSnoW/petit-mac}"
MIN_SYSTEM_VERSION="${MIN_SYSTEM_VERSION:-14.6}"
OUTPUT_PATH="${OUTPUT_PATH:-dist/appcast.xml}"
SIGN_UPDATE_BIN="${SIGN_UPDATE_BIN:-sign_update}"
SPARKLE_KEYCHAIN_ACCOUNT="${SPARKLE_KEYCHAIN_ACCOUNT:-dev.petitmac.launcher}"

if ! command -v "$SIGN_UPDATE_BIN" >/dev/null 2>&1 && [ ! -x "$SIGN_UPDATE_BIN" ]; then
  echo "Error: Sparkle 'sign_update' tool not found (${SIGN_UPDATE_BIN})." >&2
  exit 1
fi

ARCHIVE_NAME="$(basename "$ARCHIVE_PATH")"
ARCHIVE_LENGTH="$(stat -f%z "$ARCHIVE_PATH")"
DOWNLOAD_URL="https://github.com/${REPO_SLUG}/releases/download/${RELEASE_TAG}/${ARCHIVE_NAME}"
RELEASE_NOTES_URL="https://github.com/${REPO_SLUG}/releases/tag/${RELEASE_TAG}"
RELEASES_INDEX_URL="https://github.com/${REPO_SLUG}/releases"
PUB_DATE="$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")"

if [ -n "${SPARKLE_PRIVATE_ED_KEY:-}" ]; then
  ED_SIGNATURE="$(printf '%s' "$SPARKLE_PRIVATE_ED_KEY" | "$SIGN_UPDATE_BIN" -p --ed-key-file - "$ARCHIVE_PATH")"
elif [ -n "${SPARKLE_PRIVATE_ED_KEY_FILE:-}" ]; then
  if [ ! -f "$SPARKLE_PRIVATE_ED_KEY_FILE" ]; then
    echo "Error: SPARKLE_PRIVATE_ED_KEY_FILE does not exist: ${SPARKLE_PRIVATE_ED_KEY_FILE}" >&2
    exit 1
  fi
  ED_SIGNATURE="$("$SIGN_UPDATE_BIN" -p --ed-key-file "$SPARKLE_PRIVATE_ED_KEY_FILE" "$ARCHIVE_PATH")"
else
  ED_SIGNATURE="$("$SIGN_UPDATE_BIN" -p --account "$SPARKLE_KEYCHAIN_ACCOUNT" "$ARCHIVE_PATH")"
fi

ED_SIGNATURE="$(printf '%s' "$ED_SIGNATURE" | tr -d '\r\n')"
if [ -z "$ED_SIGNATURE" ]; then
  echo "Error: sign_update returned an empty EdDSA signature." >&2
  exit 1
fi

mkdir -p "$(dirname "$OUTPUT_PATH")"

cat > "$OUTPUT_PATH" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <channel>
    <title>Petit Mac</title>
    <link>${RELEASES_INDEX_URL}</link>
    <description>Signed launcher updates for Petit Mac.</description>
    <language>en</language>
    <item>
      <title>Petit Mac ${APP_VERSION}</title>
      <pubDate>${PUB_DATE}</pubDate>
      <sparkle:version>${APP_BUILD}</sparkle:version>
      <sparkle:shortVersionString>${APP_VERSION}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>${MIN_SYSTEM_VERSION}</sparkle:minimumSystemVersion>
      <sparkle:releaseNotesLink>${RELEASE_NOTES_URL}</sparkle:releaseNotesLink>
      <enclosure
        url="${DOWNLOAD_URL}"
        sparkle:edSignature="${ED_SIGNATURE}"
        length="${ARCHIVE_LENGTH}"
        type="application/octet-stream" />
    </item>
  </channel>
</rss>
EOF

if command -v xmllint >/dev/null 2>&1; then
  xmllint --noout "$OUTPUT_PATH"
fi

echo "Generated Sparkle appcast at ${OUTPUT_PATH} (v${APP_VERSION}, build ${APP_BUILD}, ${ARCHIVE_LENGTH} bytes)."

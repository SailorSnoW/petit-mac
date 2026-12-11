# Releasing Petit Mac

Petit Mac uses **Cocogitto** (`cog`) for SemVer versioning and automated changelog generation, and **GitHub Actions** (`.github/workflows/release.yml`) to build, sign with **Developer ID Application** (Hardened Runtime), notarize with **Apple Notarization** (App Store Connect API Key), package `.dmg` + `.zip` + `SHA256SUMS.txt`, and publish GitHub Releases.

## 1. One-Time Apple Developer Setup

### A. Export a `Developer ID Application` Certificate (`.p12`)

1. Open [Apple Developer Certificates](https://developer.apple.com/account/resources/certificates/list) and create a **Developer ID Application** certificate (or use an existing one installed in your macOS Keychain).
2. Open **Keychain Access** -> **login** -> **My Certificates**.
3. Expand `Developer ID Application: <Your Name> (<TEAM_ID>)`, select both the certificate and its private key, right-click -> **Export 2 items...**, choose **Personal Information Exchange (.p12)**, and protect it with a strong password.
4. Base64-encode the `.p12` file for GitHub Secrets:

   ```sh
   base64 -i developer-id.p12 | pbcopy
   ```

### B. Create an App Store Connect API Key (`.p8`)

1. Open [App Store Connect -> Users and Access -> Integrations -> App Store Connect API](https://appstoreconnect.apple.com/access/integrations/api).
2. Generate a new **Team Key** (role: **Developer** or **App Manager**).
3. Download `AuthKey_<KEY_ID>.p8` (Apple only lets you download it once) and note:
   - **Issuer ID** (UUID shown at the top of the page)
   - **Key ID** (10-character ID next to the key)
4. Base64-encode the `.p8` file:

   ```sh
   base64 -i AuthKey_<KEY_ID>.p8 | pbcopy
   ```

### C. Generate a Sparkle EdDSA Signing Keypair

Inside the Nix dev shell (`direnv allow` or `nix develop`), Sparkle's CLI tools (`generate_keys`, `sign_update`, `generate_appcast`) are preinstalled:

1. Generate (or inspect) the Ed25519 keypair in your macOS Keychain:

   ```sh
   generate_keys --account "dev.petitmac.launcher"
   ```

2. Put the printed **public key** into `SPARKLE_PUBLIC_ED_KEY` in `scripts/bundle-app.sh` (it is safe to commit).
3. Export the **private key** directly to GitHub Secrets without leaving it on disk (and back it up in your password manager):

   ```sh
   (
     set -euo pipefail
     umask 077
     KEY_DIR="$(mktemp -d /tmp/sparkle-ed-key.XXXXXX)"
     trap 'rm -rf "$KEY_DIR"' EXIT
     generate_keys --account "dev.petitmac.launcher" -x "$KEY_DIR/private.key"
     gh secret set SPARKLE_PRIVATE_ED_KEY < "$KEY_DIR/private.key"
   )
   ```

### D. Configure GitHub Repository Secrets

Go to **Settings -> Secrets and variables -> Actions -> New repository secret** and add:

| Secret | Required | Description |
| --- | --- | --- |
| `APPLE_DEVELOPER_CERTIFICATE_P12_BASE64` | Yes | Base64-encoded `Developer ID Application` `.p12` certificate |
| `APPLE_DEVELOPER_CERTIFICATE_PASSWORD` | Yes | Password used when exporting the `.p12` file |
| `APP_STORE_CONNECT_API_KEY_P8_BASE64` | Yes | Base64-encoded `AuthKey_<KEY_ID>.p8` file |
| `APP_STORE_CONNECT_API_KEY_ID` | Yes | App Store Connect API Key ID |
| `APP_STORE_CONNECT_API_ISSUER_ID` | Yes | App Store Connect API Issuer UUID |
| `SPARKLE_PRIVATE_ED_KEY` | Yes | EdDSA private key exported via `generate_keys -x` to sign `appcast.xml` |
| `APPLE_CODESIGN_IDENTITY` | Optional | Explicit signing identity string (auto-detected from the `.p12` if omitted) |

## 2. Cutting a Release

Make sure you are in the Nix dev shell (`direnv allow` or `nix develop`) on a clean `main` branch.

```sh
# Preview the next version suggested from Conventional Commits
sh scripts/release.sh --dry-run

# Automatically bump SemVer, update CHANGELOG.md, commit, and tag vX.Y.Z
sh scripts/release.sh --auto

# Or specify an explicit version / pre-release
sh scripts/release.sh --version 0.1.0
sh scripts/release.sh --minor --pre beta.1
```

Review the generated `CHANGELOG.md` and release commit, then push `main` and the new tag (or pass `--push` to `scripts/release.sh`):

```sh
git push origin main && git push origin vX.Y.Z
```

Pushing a `v*` tag triggers `.github/workflows/release.yml`, which automatically:

1. Runs Rust (`cargo fmt`, `cargo clippy`, `cargo test`), builds `PetitZstdFFI.xcframework`, and runs `swift format lint --strict` and `swift test`.
2. Builds `PetitMac.app` in `release` mode for Apple Silicon (`arm64`) with Hardened Runtime and Developer ID signature.
3. Notarizes and staples `PetitMac.app` via `xcrun notarytool` + `xcrun stapler` and verifies with `spctl`.
4. Packages `PetitMac-<version>-arm64.zip` (containing the stapled `.app`) and `PetitMac-<version>-arm64.dmg` (via `create-dmg`), then signs, notarizes, and staples the `.dmg`.
5. Signs `PetitMac-<version>-arm64.zip` with `SPARKLE_PRIVATE_ED_KEY` via `scripts/generate-appcast.sh` to produce `appcast.xml` (served to existing installs from `/releases/latest/download/appcast.xml`).
6. Generates `SHA256SUMS.txt` and extracts the release changelog between the previous tag and `vX.Y.Z` via `cog changelog --at vX.Y.Z`.
7. Publishes the GitHub Release (automatically marked as pre-release for tags like `v0.1.0-beta.1`).

## 3. Manual / Dry-Run Builds

- **In GitHub Actions**: trigger **Actions -> Release -> Run workflow** with `tag` empty (and `allow_unsigned: true` if secrets are not configured yet) to validate packaging and download artifacts from the workflow run.
- **Locally**:

  ```sh
  sh scripts/package-release.sh
  ```

  Produces `dist/PetitMac-<version>-arm64.dmg`, `dist/PetitMac-<version>-arm64.zip`, and `dist/SHA256SUMS.txt` (ad-hoc signed unless `CODESIGN_IDENTITY` and notarization env vars are set).

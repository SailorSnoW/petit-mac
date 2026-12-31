# Petit Mac

**If you encounter any issue or would like to request a new feature, please [open an issue](../../issues).**

Unofficial, open-source native macOS launcher to download, verify, update, and play **Petit Planet** directly on Apple Silicon Macs without using the Terminal.

> **Disclaimer**: Unofficial community project — not affiliated with HoYoverse / Cognosphere or Apple Inc. No game files, proprietary installers, HoYoverse artwork, or Apple binaries (`D3DMetal`) are hosted or redistributed here. All artwork, announcements, and game files are fetched directly at runtime from HoYoverse's official public servers.

![Petit Mac Launcher](./docs/preview.png)

## Features

- **Native Sophon Game Delivery**: Installs, updates, verifies, and repairs **Petit Planet** directly from HoYoverse's official Sophon CDN with selectable voice packs (English, Japanese, Chinese, Korean), pause/resume, and MD5 integrity checks.
- **Direct Launch with Wine 11 + DXMT**: Manages a self-contained **Wine 11 + DXMT** (`MSync`) runtime and isolated Windows 11 prefix (SHA-256 verified downloads), launching `PetitPlanet.exe` directly with one click and tracking play time.
- **Live Petit Planet Launcher HUD**: Full-bleed widescreen animated video & artwork, Version Highlights, live announcements/events, and social links fetched at runtime from the official HoYoPlay public API (cached locally with an offline celestial starfield fallback).
- **Per-Game Controls & Storage Tools**: Frame rate limit (`Off / 30 / 60 / 90 / 120`), Metal Performance HUD, Retina Mode (HiDPI), MSync/ESync toggle, adopt existing installation, disk usage breakdown, cache cleanup, and live diagnostics logs.
- **Native Launcher Updates (Sparkle 2)**: EdDSA-signed, Apple-notarized in-app updates fetched from GitHub Releases without interrupting active game sessions or downloads.

## Requirements & Stack

- **macOS 14.6+** on Apple Silicon (Rosetta 2 guided setup)
- **Swift 6 + SwiftUI** with native Liquid Glass (`macOS 26+`) and frosted material fallback (`macOS 14–15`)
- **Pure-Rust Zstandard (`ruzstd`)** static XCFramework (`rust/`) for safe Sophon manifest & chunk decompression
- **Dev shell**: Nix Flake + `direnv` + `rustup` + Xcode toolchain (`swift`, `swift format`)

## Quick Start

```sh
direnv allow
sh scripts/build-rust.sh release
swift test
sh scripts/bundle-app.sh debug && open dist/PetitMac.app
```

### Common Fixes

[Install Xcode from App Store](https://apps.apple.com/us/app/xcode/id497799835)

[Install Rust](https://rust-lang.org/tools/install/) (this includes the `cargo` tool)

```sh
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
sudo xcodebuild -license
xcodebuild -runFirstLaunch
```

## Checks

```sh
cargo fmt --manifest-path rust/Cargo.toml --check
cargo clippy --manifest-path rust/Cargo.toml --all-targets -- -D warnings
cargo test --manifest-path rust/Cargo.toml
sh scripts/build-rust.sh release
swift format lint --strict --recursive Sources Tests Package.swift
swift test
nixfmt --check flake.nix
```

See [AGENTS.md](./AGENTS.md) for contributor, legal, and commit conventions, and [docs/RELEASING.md](./docs/RELEASING.md) for the release and Apple notarization workflow.

## License

**GNU GPL v3.0 or later** ([LICENSE](./LICENSE)), compatible with Sparkle (`MIT`, see [THIRD_PARTY_LICENSES.md](./THIRD_PARTY_LICENSES.md)), Wine/Sikarugir (`LGPL-2.1`), DXMT (`LGPL-2.1+`), `ruzstd` (`MIT`), and Proton's launcher shim (`BSD-3-Clause`). _Petit Planet_ and _HoYoPlay_ are the property of HoYoverse / Cognosphere.

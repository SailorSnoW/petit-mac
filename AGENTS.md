# AGENTS.md

Instructions for AI coding agents working on **Petit Mac** — an unofficial, open-source native macOS launcher (**Swift 6 + SwiftUI**, macOS 14.6+, Apple Silicon) for **Petit Planet** using native **Sophon** game delivery, **Wine 11 + DXMT** (`MSync`), and live **HoYoPlay** public API artwork & news.

## Legal & Compliance (Strict)

- **Zero proprietary redistribution**: never commit, host, mirror, or bundle HoYoverse/Cognosphere installers, game files, `.ipa` files, icons/artwork, Apple `D3DMetal`/`libd3dshared.dylib`, or Microsoft `vc_redist.x64.exe`. Fetch at runtime from official URLs.
- **No binary patching**: never modify `PetitPlanet.exe` or inject DLLs into the game process. Runtime Wine compatibility steps (optional Proton `steam64.exe` launcher shim and temporarily hiding `vulkan-1.dll` during launch for the login captcha WebView) must remain non-destructive, reversible, and toggleable.
- **Open-source compliance**: project is **GPL-3.0-or-later** (`LICENSE`), compatible with Wine/Sikarugir (`LGPL-2.1`), DXMT (`LGPL-2.1+`), `ruzstd` (`MIT`), and Proton's `steam64.exe` shim (`BSD-3-Clause`). Prefer runtime downloads with SHA-256 verification; if bundling any open-source source/binary, include license notices.
- **Unofficial branding**: keep the non-affiliation notice (*"Unofficial community launcher — not affiliated with HoYoverse / Cognosphere"*) and original visual assets only.

## Environment & Tooling

- Use the Nix dev shell (`flake.nix` via `direnv` or `nix develop --command ...`); `DEVELOPER_DIR` points to Xcode for native Apple `swift` / `swift format` / `xcodebuild`.
- Declare all non-Xcode CLI tools (`lefthook`, `cocogitto`, `nixfmt`, `create-dmg`, `rustup`) in `flake.nix` and update `flake.lock`.

## Git & Commit Rules (Strict)

- **English only**: all code, UI copy, logs, comments, docs, and commit messages.
- **Conventional Commits**: `type(optional-scope): concise summary` (`<= 72` chars; types: `feat`, `fix`, `refactor`, `perf`, `docs`, `style`, `test`, `build`, `ci`, `chore`, `revert`). Omit body unless a brief "why" is essential.
- **No LLM attribution**: never add `Co-Authored-By:` or AI tool trailers (`Generated with/by`, etc.). Never bypass hooks (`--no-verify`).

## Architecture & Conventions

- **Targets**:
  - `rust/`: pure-Rust `petit-zstd` crate (`ruzstd`, `#[forbid(unsafe_code)]` decoder with a minimal audited C ABI boundary packaged as `PetitZstdFFI.xcframework` via `scripts/build-rust.sh`) for Sophon manifest and chunk decompression.
  - `Sources/PetitMacCore/`: HoYoPlay public API service, native Sophon chunk downloader/verifier, Wine 11 + DXMT runtime manager, direct `PetitPlanet.exe` launcher, storage inspector, SHA-256 verification, protocol-abstracted process runner.
  - `Sources/PetitMac/`: SwiftUI floating glass HUD, full-bleed artwork backdrop, modal sheets, view model, macOS lifecycle.
  - `Tests/PetitMacCoreTests/`: **Swift Testing** (`import Testing`, `@Test`).
- **Safety**: Swift 6 strict concurrency; keep Rust decompression logic free of `unsafe` (`#[forbid(unsafe_code)]`); verify downloaded archives with SHA-256 before extraction; pass `Process` arguments as arrays (never shell-interpolate paths/URLs); keep changes modular and testable.

## Commands (Run Before Finishing)

```sh
cargo fmt --manifest-path rust/Cargo.toml --check
cargo clippy --manifest-path rust/Cargo.toml --all-targets -- -D warnings
cargo test --manifest-path rust/Cargo.toml
sh scripts/build-rust.sh release
swift format format --in-place --recursive Sources Tests Package.swift
swift format lint --strict --recursive Sources Tests Package.swift
nixfmt --check flake.nix
swift build && swift test
```

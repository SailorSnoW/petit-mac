# AGENTS.md

Instructions for AI coding agents working on **Petit Mac** — an unofficial, open-source native macOS launcher (**Swift 6 + SwiftUI**, macOS 14.6+, Apple Silicon) for **Petit Planet** using upstream **Sikarugir** Wine 11 + **DXMT** (`MSync`) and the official **HoYoPlay** client.

## Legal & Compliance (Strict)

- **Zero proprietary redistribution**: never commit, host, mirror, or bundle HoYoverse/Cognosphere installers, game files, `.ipa` files, icons/artwork, Apple `D3DMetal`/`libd3dshared.dylib`, or Microsoft `vc_redist.x64.exe`. Fetch at runtime from official URLs.
- **Zero patching**: never patch, inject DLLs into, or bypass `HoYoKProtect` or the Windows client.
- **Open-source compliance**: project is **GPL-3.0-or-later** (`LICENSE`), compatible with Wine/Sikarugir (`LGPL-2.1`) and DXMT (`LGPL-2.1+`). Prefer runtime downloads with SHA-256 verification; if bundling any LGPL binary, include license notices and corresponding source links.
- **Unofficial branding**: keep the non-affiliation notice (*"Unofficial community tool — not affiliated with HoYoverse / Cognosphere"*) and original visual assets only.

## Environment & Tooling

- Use the Nix dev shell (`flake.nix` via `direnv` or `nix develop --command ...`); `DEVELOPER_DIR` points to Xcode for native Apple `swift` / `swift format` / `xcodebuild`.
- Declare all non-Xcode CLI tools (`lefthook`, `cocogitto`, `nixfmt`, `create-dmg`) in `flake.nix` and update `flake.lock`.

## Git & Commit Rules (Strict)

- **English only**: all code, UI copy, logs, comments, docs, and commit messages.
- **Conventional Commits**: `type(optional-scope): concise summary` (`<= 72` chars; types: `feat`, `fix`, `refactor`, `perf`, `docs`, `style`, `test`, `build`, `ci`, `chore`, `revert`). Omit body unless a brief "why" is essential.
- **No LLM attribution**: never add `Co-Authored-By:` or AI tool trailers (`Generated with/by`, etc.). Never bypass hooks (`--no-verify`).

## Architecture & Conventions

- **Targets**:
  - `Sources/PetitMacCore/`: orchestration, downloads, SHA-256 verification, wrapper/plist management, protocol-abstracted process runner.
  - `Sources/PetitMac/`: SwiftUI views, view model, macOS lifecycle.
  - `Tests/PetitMacCoreTests/`: **Swift Testing** (`import Testing`, `@Test`).
- **Safety**: Swift 6 strict concurrency; verify downloaded archives with SHA-256 before extraction; pass `Process` arguments as arrays (never shell-interpolate paths/URLs); keep changes modular and testable.

## Commands (Run Before Finishing)

```sh
swift format format --in-place --recursive Sources Tests Package.swift
swift format lint --strict --recursive Sources Tests Package.swift
nixfmt --check flake.nix
swift build && swift test
```

# AGENTS.md

Instructions for AI coding agents working on **Petit Mac**.

## Project Goal

Unofficial, open-source native macOS launcher (**Swift + SwiftUI**) enabling non-technical Mac users (Apple Silicon, macOS 14.6+) to install and play **HoYoverse's Petit Planet** with minimal friction by orchestrating upstream **Sikarugir** Wine + **DXMT** (`MSync`) components and the official **HoYoPlay** Windows client.

Core pillars:
- **Zero-terminal UX**: guided one-click setup (Rosetta 2 check, upstream engine/template download with SHA-256 verification, prefix setup with `vc_redist`, official HoYoPlay install, direct Launch button, optional Metal Performance HUD toggle, log viewer).
- **Maintainable architecture**: clean separation between a testable pure-Swift core library (`PetitMacCore`) and the SwiftUI interface (`PetitMac`).
- **Strictly legal & patch-free**: zero proprietary redistribution, zero binary patching, zero anti-cheat circumvention.

## Legal & Compliance Rules (Strict)

- **Never commit, host, mirror, or redistribute** proprietary binaries or assets:
  - No HoYoverse / Cognosphere installers (`.exe`), game files, `.ipa` files, icons, or official artwork.
  - No Apple Game Porting Toolkit (`D3DMetal` / `libd3dshared.dylib`). *Petit Planet* runs natively on **DXMT** (`LGPL-2.1+`); never bundle `D3DMetal`.
  - No Microsoft `vc_redist.x64.exe` binaries in the repository or release bundles; fetch at runtime from official Microsoft/upstream URLs on the user's machine.
- **Never patch or bypass anti-cheat (`HoYoKProtect`)**: the Windows client runs unmodified under Wine 11 + DXMT. Do not add DLL injections, binary patches, or circumvention workarounds.
- **Respect open-source licenses**: this project is licensed under **GPL-3.0-or-later** (`LICENSE`), compatible with upstream Wine (`LGPL-2.1`), DXMT (`LGPL-2.1+`), and Sikarugir (`LGPL-2.1`). Prefer runtime downloads from official upstream GitHub releases with SHA-256 verification; if any LGPL binary is ever bundled in a distribution, include full license notices and exact corresponding source links.
- **Clear unofficial branding**: always maintain a clear non-affiliation notice (*"Unofficial community tool — not affiliated with HoYoverse / Cognosphere"*) and original visual assets.

## Development Environment (Nix + direnv + Xcode)

- Always rely on the Nix dev shell defined in `flake.nix` (loaded automatically via `.envrc` / `direnv`, or explicitly via `nix develop --command ...`).
- `flake.nix` uses `pkgs.mkShellNoCC` and points `DEVELOPER_DIR` to `/Applications/Xcode.app/Contents/Developer` so the native Apple Swift 6.4+ toolchain (`swift`, `swift format`, `xcodebuild`) is used without Nix SDK shadowing.
- Never assume globally installed `lefthook`, `cog`, `nixfmt`, or `create-dmg`; declare all non-Xcode CLI tools in `flake.nix` and update `flake.lock`.
- Format Nix files with `nixfmt`.

## Git & Commit Rules (Strict)

- **English only**: all code, UI copy, logs, comments, documentation, and commit messages must be written in English.
- **Conventional Commits only**: `type(optional-scope): concise summary`
  - Allowed types: `feat`, `fix`, `refactor`, `perf`, `docs`, `style`, `test`, `build`, `ci`, `chore`, `revert`.
- **Concise and direct**: short subject line (`<= 72` chars), no body or a very short body only when a non-obvious "why" is strictly necessary.
- **No LLM co-authors or attribution**: never add `Co-Authored-By:` or AI tool trailers (`Generated with/by`, etc.).
- Local hooks (`lefthook` + `scripts/check-commit-msg.sh`) enforce these rules automatically; never bypass hooks with `--no-verify`.

## Tech Stack & Code Conventions

- **Language & UI**: Swift 6 (strict concurrency checking) + SwiftUI, targeting **macOS 14.6+** (`arm64` primary).
- **Package layout**:
  - `Sources/PetitMacCore/`: platform orchestration, downloads, checksum verification, Sikarugir wrapper & plist management, process execution (protocol-abstracted for unit testing).
  - `Sources/PetitMac/`: SwiftUI app views, view models, and macOS lifecycle.
  - `Tests/PetitMacCoreTests/`: unit tests using **Swift Testing** (`import Testing`, `@Test`).
- **Formatting & Linting**:
  - Format Swift code with `swift format format --in-place --recursive Sources Tests Package.swift`.
  - Lint Swift code with `swift format lint --strict --recursive Sources Tests Package.swift`.
  - Format Nix files with `nixfmt flake.nix`.
  - Run `swift build`, `swift test`, and `swift format lint --strict` before finishing a task.
- **Safety & Reliability**:
  - Always verify downloaded archives with SHA-256 checksums before extraction.
  - Never shell-interpolate untrusted paths or URLs; pass arguments as arrays to `Process`.
  - Keep changes small, modular, and testable.

## Useful Commands

```sh
# Build & test
swift build
swift test

# Lint / format Swift files (built into Xcode Swift toolchain)
swift format lint --strict --recursive Sources Tests Package.swift
swift format format --in-place --recursive Sources Tests Package.swift

# Format Nix files
nixfmt flake.nix
```

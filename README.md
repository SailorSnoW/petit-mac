# Petit Mac

Unofficial, open-source native macOS launcher to set up and play **Petit Planet** on Apple Silicon Macs without touching the Terminal.

> **Disclaimer**: Unofficial community project — not affiliated with HoYoverse / Cognosphere. No game files, proprietary installers, or Apple binaries (`D3DMetal`) are hosted or redistributed in this repository.

## Stack

- **Native macOS**: Swift 6 + SwiftUI (targeting macOS 14.6+ / Apple Silicon)
- **Windows runtime**: on-the-fly orchestration of official **Sikarugir** releases (Wine 11 + **DXMT** + **MSync**, no `D3DMetal`, no client modification) + official **HoYoPlay** installer
- **Dev environment**: Nix Flake (`lefthook`, `cocogitto`, `nixfmt`, `create-dmg`) + `direnv` + Xcode toolchain (`swift`, `swift format`)
- **Quality**: local Git hooks (`lefthook` + Conventional Commits without LLM co-authors) + GitHub Actions CI

## Quick Start

```sh
direnv allow
swift build
swift test

# Build and launch the macOS .app bundle
sh scripts/bundle-app.sh debug
open dist/PetitMac.app
```

## Local Checks

```sh
swift format lint --strict --recursive Sources Tests Package.swift
swift test
nixfmt --check flake.nix
```

## Conventions

See [AGENTS.md](./AGENTS.md) for legal, architecture, style, language, and commit guidelines.

## License

Licensed under the **GNU GPL v3.0 or later** ([LICENSE](./LICENSE)), compatible with upstream open-source components (Wine `LGPL-2.1`, DXMT `LGPL-2.1+`, Sikarugir `LGPL-2.1`). *Petit Planet* and *HoYoPlay* remain the exclusive property of HoYoverse / Cognosphere.

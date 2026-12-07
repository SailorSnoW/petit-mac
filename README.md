# Petit Mac

**If you encounter any issue or would like to request a new feature, please [open an issue](../../issues).**

Unofficial, open-source native macOS launcher to install and play **Petit Planet** on Apple Silicon Macs without using the Terminal.

> **Disclaimer**: Unofficial community project — not affiliated with HoYoverse / Cognosphere. No game files, proprietary installers, or Apple binaries (`D3DMetal`) are hosted or redistributed here.

## Preview

![Petit Mac preview showing Guided Setup, Automated Install, and Ready to Play screens](./docs/preview.png)

## Requirements & Stack

- **macOS 14.6+** on Apple Silicon (Rosetta 2 guided setup)
- **Swift 6 + SwiftUI** orchestrating official **Sikarugir** releases (Wine 11 + **DXMT** + **MSync**, unmodified **HoYoPlay**)
- **Dev shell**: Nix Flake + `direnv` + Xcode toolchain (`swift`, `swift format`)

## Quick Start

```sh
direnv allow
swift test
sh scripts/bundle-app.sh debug && open dist/PetitMac.app
```

## Checks

```sh
swift format lint --strict --recursive Sources Tests Package.swift
swift test
nixfmt --check flake.nix
```

See [AGENTS.md](./AGENTS.md) for contributor, legal, and commit conventions, and [docs/RELEASING.md](./docs/RELEASING.md) for the release and Apple notarization workflow.

## License

**GNU GPL v3.0 or later** ([LICENSE](./LICENSE)), compatible with Wine (`LGPL-2.1`), DXMT (`LGPL-2.1+`), and Sikarugir (`LGPL-2.1`). _Petit Planet_ and _HoYoPlay_ are the property of HoYoverse / Cognosphere.

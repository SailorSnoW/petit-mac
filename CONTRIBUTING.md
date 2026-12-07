# Contributing to Petit Mac

Thank you for your interest in contributing to **Petit Mac**! This is an unofficial, community-driven open-source macOS launcher for **Petit Planet**, maintained primarily by [@SailorSnoW](https://github.com/SailorSnoW).

## Legal & Compliance Rules

All contributions must strictly adhere to the following rules:

- **Zero proprietary redistribution**: Never commit, upload, mirror, or link to redistributed HoYoverse / Cognosphere installers, game files, `.ipa` files, proprietary artwork/icons, Apple `D3DMetal` / `libd3dshared.dylib`, or Microsoft `vc_redist.x64.exe`. Runtime downloads must come from official upstream URLs only.
- **Zero patching or bypassing**: Never patch, inject DLLs into, or bypass `HoYoKProtect` or the official Windows client.
- **Open-source licensing**: Contributions are licensed under **GPL-3.0-or-later** ([LICENSE](./LICENSE)).
- **Unofficial branding**: Preserve the non-affiliation disclaimer and use original assets only.

## Ways to Contribute

- **Report bugs**: Open a [Bug Report](https://github.com/SailorSnoW/petit-mac/issues/new?template=bug_report.yml) with your macOS version, Apple Silicon chip, and relevant logs.
- **Suggest features**: Open a [Feature Request](https://github.com/SailorSnoW/petit-mac/issues/new?template=feature_request.yml) or start a topic in [Discussions](https://github.com/SailorSnoW/petit-mac/discussions).
- **Help the community**: Answer questions and share troubleshooting tips in [Discussions](https://github.com/SailorSnoW/petit-mac/discussions).
- **Submit code or docs**: Fork the repository, create a feature branch, and open a Pull Request.

## Development Setup

1. Install [Nix](https://nixos.org/) and `direnv` (or use `nix develop`), plus Xcode on an Apple Silicon Mac running macOS 14.6+.
2. Clone your fork and enter the dev shell:
   ```sh
   direnv allow
   ```
3. Build the Rust Zstd XCFramework and run tests:
   ```sh
   sh scripts/build-rust.sh release
   swift build
   swift test
   ```
4. Build and run the `.app` bundle locally:
   ```sh
   sh scripts/bundle-app.sh debug && open dist/PetitMac.app
   ```

## Pull Request Guidelines

- **English only**: All code, comments, UI strings, documentation, issues, PRs, and commit messages must be in English.
- **Conventional Commits**: Follow `type(optional-scope): concise summary` (`<= 72` characters). Allowed types: `feat`, `fix`, `refactor`, `perf`, `docs`, `style`, `test`, `build`, `ci`, `chore`, `revert`.
- **No AI/LLM trailers**: Do not include `Co-Authored-By:` or AI tool attribution trailers in commit messages.
- **Run checks before opening a PR**:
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
- Keep PRs focused and small when possible. Pull Requests are squash-merged into `main` once CI passes and a maintainer approves.

## Code of Conduct

Please read and follow our [Code of Conduct](./CODE_OF_CONDUCT.md) in all project interactions.

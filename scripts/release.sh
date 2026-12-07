#!/usr/bin/env sh
set -eu

# Local release helper powered by Cocogitto (cog).
# Runs quality checks, bumps SemVer, updates CHANGELOG.md, commits, and tags vX.Y.Z.
#
# Usage:
#   sh scripts/release.sh [--auto|--patch|--minor|--major|--version X.Y.Z] [--pre beta.1] [--dry-run] [--push]

ROOT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$ROOT_DIR"

BUMP_MODE="--auto"
TARGET_VERSION=""
PRE_RELEASE=""
DRY_RUN=0
PUSH_RELEASE=0

while [ $# -gt 0 ]; do
  case "$1" in
    --auto|--patch|--minor|--major)
      BUMP_MODE="$1"
      TARGET_VERSION=""
      shift
      ;;
    --version)
      if [ $# -lt 2 ]; then
        echo "Error: --version requires an argument (e.g. 0.1.0)." >&2
        exit 1
      fi
      BUMP_MODE="--version"
      TARGET_VERSION="$2"
      shift 2
      ;;
    --pre)
      if [ $# -lt 2 ]; then
        echo "Error: --pre requires an argument (e.g. beta.1)." >&2
        exit 1
      fi
      PRE_RELEASE="$2"
      shift 2
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    --push)
      PUSH_RELEASE=1
      shift
      ;;
    -h|--help)
      sed -n '3,9p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      echo "Error: unknown argument '$1'" >&2
      exit 1
      ;;
  esac
done

if ! command -v cog >/dev/null 2>&1; then
  echo "Error: 'cog' (cocogitto) is required. Enter the Nix dev shell first (direnv allow / nix develop)." >&2
  exit 1
fi

CURRENT_BRANCH="$(git rev-parse --abbrev-ref HEAD)"
if [ "$CURRENT_BRANCH" != "main" ]; then
  echo "Error: releases must be cut from 'main' (current branch: ${CURRENT_BRANCH})." >&2
  exit 1
fi

if [ -n "$(git status --porcelain)" ]; then
  echo "Error: working tree is not clean. Commit or stash your changes before releasing." >&2
  exit 1
fi

echo "Running pre-release checks..."
cargo fmt --manifest-path rust/Cargo.toml --check
cargo clippy --manifest-path rust/Cargo.toml --all-targets -- -D warnings
cargo test --manifest-path rust/Cargo.toml
sh "${ROOT_DIR}/scripts/build-rust.sh" release
swift format lint --strict --recursive Sources Tests Package.swift
if command -v nixfmt >/dev/null 2>&1; then
  nixfmt --check flake.nix
fi
swift test

set -- cog bump
if [ "$BUMP_MODE" = "--version" ]; then
  set -- "$@" --version "$TARGET_VERSION"
else
  set -- "$@" "$BUMP_MODE"
fi

if [ -n "$PRE_RELEASE" ]; then
  set -- "$@" --pre "$PRE_RELEASE"
fi

if [ "$DRY_RUN" -eq 1 ]; then
  set -- "$@" --dry-run
  echo "Dry-run target version:"
  "$@"
  exit 0
fi

echo "Running: $*"
"$@"

NEW_TAG="$(git describe --tags --abbrev=0)"
echo ""
echo "Release ${NEW_TAG} prepared locally (CHANGELOG.md updated, commit and tag created)."

if [ "$PUSH_RELEASE" -eq 1 ]; then
  echo "Pushing main and tag ${NEW_TAG} to origin..."
  git push origin main
  git push origin "$NEW_TAG"
  echo "Tag ${NEW_TAG} pushed. GitHub Actions will build, sign, notarize, and publish the release."
else
  echo "Next step: review the commit and CHANGELOG.md, then push to trigger the Release CI:"
  echo "  git push origin main && git push origin ${NEW_TAG}"
fi

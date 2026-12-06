## Summary

<!-- Briefly describe what this PR changes and why. -->

## Related Issues

<!-- Link related issues if applicable, e.g. Closes #123 -->

## Checklist

- [ ] Changes follow [CONTRIBUTING.md](./CONTRIBUTING.md) and [AGENTS.md](./AGENTS.md)
- [ ] Commit messages and PR title follow Conventional Commits (`<= 72` chars, English only, no LLM trailers)
- [ ] `swift format lint --strict --recursive Sources Tests Package.swift` passes
- [ ] `swift build && swift test` passes
- [ ] `nixfmt --check flake.nix` passes (if `flake.nix` was modified)
- [ ] No proprietary files, game assets, or client patches/bypasses are included

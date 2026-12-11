# Changelog
All notable changes to this project will be documented in this file. See [conventional commits](https://www.conventionalcommits.org/) for commit guidelines.

- - -
## [v0.2.5](https://github.com/SailorSnoW/petit-mac/compare/cc8a8deba61cf2344ce884a31619d9197d613661..v0.2.5) - 2026-12-11
#### Bug Fixes
- (**launcher**) provision Proton shim as system32/steam.exe - ([0b75972](https://github.com/SailorSnoW/petit-mac/commit/0b75972f4abdc19dd79b12dbeece9eb23598c5ec)) - SailorSnoW
- (**runtime**) update pinned Template to 1.0.30 with 404 fallback - ([cc8a8de](https://github.com/SailorSnoW/petit-mac/commit/cc8a8deba61cf2344ce884a31619d9197d613661)) - SailorSnoW
#### Documentation
- (**release**) use temp directory for Sparkle key export - ([79f32d6](https://github.com/SailorSnoW/petit-mac/commit/79f32d60128cb7aca02ae0990fd5bd415df6b911)) - SailorSnoW

- - -

## [v0.2.4](https://github.com/SailorSnoW/petit-mac/compare/26713498ab95963b86fa27a0585f94a37b02f26b..v0.2.4) - 2026-12-07
#### Features
- (**updater**) add native Sparkle 2 auto-updater and signed appcast - ([5fecc53](https://github.com/SailorSnoW/petit-mac/commit/5fecc53c5c6ab2c9750919d1a09746a1af4c0ff8)) - SailorSnoW

- - -

## [v0.2.3](https://github.com/SailorSnoW/petit-mac/compare/4bfe9ea6d72d005e0350499736aa33840f71d92e..v0.2.3) - 2026-12-07
#### Bug Fixes
- (**core**) serialize pipe I/O and prune stale HoYoPlay media cache - ([0c1200c](https://github.com/SailorSnoW/petit-mac/commit/0c1200cdcccc92be6e9897a2b412155fcd653df3)) - SailorSnoW
- (**runtime**) track template/shim upgrades and optimize registry edits - ([2736f24](https://github.com/SailorSnoW/petit-mac/commit/2736f247bbe6b9c54cc2bba68afa118ca3b9d6a8)) - SailorSnoW
- (**ui**) improve lifecycle state, space checks, and background video - ([afcd7fd](https://github.com/SailorSnoW/petit-mac/commit/afcd7fdeed1774060409b84702a42a9821a12415)) - SailorSnoW
#### Performance
- (**sophon**) zero-copy Zstd/Protobuf decoding and parallel MD5 verify - ([67adb4e](https://github.com/SailorSnoW/petit-mac/commit/67adb4e8ca255ca8d6fda04c63322d7112210e3e)) - SailorSnoW
#### Refactoring
- (**sophon**) migrate Zstd decompression from C to pure Rust - ([4bfe9ea](https://github.com/SailorSnoW/petit-mac/commit/4bfe9ea6d72d005e0350499736aa33840f71d92e)) - SailorSnoW

- - -

## [v0.2.2](https://github.com/SailorSnoW/petit-mac/compare/e25c551c17121ea2533232abc59f4466612326e0..v0.2.2) - 2026-12-07
#### Bug Fixes
- (**runtime**) install DXMT libraries and set Wine 11 runtime env - ([1a20e4a](https://github.com/SailorSnoW/petit-mac/commit/1a20e4a2fd21d72ec7eb405d7228acad310f0e15)) - SailorSnoW
- (**sophon**) keep interrupted downloads paused and write exe last - ([e25c551](https://github.com/SailorSnoW/petit-mac/commit/e25c551c17121ea2533232abc59f4466612326e0)) - SailorSnoW

- - -

## [v0.2.1](https://github.com/SailorSnoW/petit-mac/compare/f5e0f8c26ddf2018721669c86d9d190431315478..v0.2.1) - 2026-12-07
#### Features
- (**ui**) add looping WebM video backdrop and fix edge clipping - ([9a8b26f](https://github.com/SailorSnoW/petit-mac/commit/9a8b26fb3b80954bbe0de9c217675f1e2f1a5e79)) - SailorSnoW
#### Bug Fixes
- (**sophon**) verify manifest MD5 after Zstd decompression - ([f5e0f8c](https://github.com/SailorSnoW/petit-mac/commit/f5e0f8c26ddf2018721669c86d9d190431315478)) - SailorSnoW
#### Documentation
- update README with new launcher preview image - ([a0c9c16](https://github.com/SailorSnoW/petit-mac/commit/a0c9c1681afa6290e53c294fadacf93cf3502bd1)) - SailorSnoW

- - -

## [v0.2.0](https://github.com/SailorSnoW/petit-mac/compare/32afafa1db2fa942a57084e481613306a01f25f8..v0.2.0) - 2026-12-07
#### Features
- add native Sophon delivery, direct Wine launch, and glass HUD - ([6101e24](https://github.com/SailorSnoW/petit-mac/commit/6101e243387caa0b66e356fcc38993b1a20b3208)) - SailorSnoW
#### Bug Fixes
- (**setup**) reject Wine vcruntime stub and warn inside macOS VMs - ([32afafa](https://github.com/SailorSnoW/petit-mac/commit/32afafa1db2fa942a57084e481613306a01f25f8)) - SailorSnoW
#### Refactoring
- remove legacy wrapper code and fix Zstd, storage, and UI bugs - ([c020765](https://github.com/SailorSnoW/petit-mac/commit/c020765fa1eb131e1bf65678cedadd0062c8277c)) - SailorSnoW

- - -

## [v0.1.0](https://github.com/SailorSnoW/petit-mac/compare/39bf75c852a962e7ab1016b176c5b18a6a87c774..v0.1.0) - 2026-12-07
#### Features
- (**core**) auto-download latest HoYoPlay and drop dynamic updater - ([d212b43](https://github.com/SailorSnoW/petit-mac/commit/d212b430c504b37bba756fc587467e6655140ee2)) - SailorSnoW
- (**ui**) display app version in main window footer - ([66c4607](https://github.com/SailorSnoW/petit-mac/commit/66c4607a79da3f7873a3822941f5a5d17797adf6)) - SailorSnoW
- (**ui**) redesign macOS launcher UX and modularize views - ([5aa1cc9](https://github.com/SailorSnoW/petit-mac/commit/5aa1cc9a9646351eef562951c9fac7ccfd010c27)) - SailorSnoW
- (**ui**) redesign launcher in Petit Planet style and drop island - ([0160c25](https://github.com/SailorSnoW/petit-mac/commit/0160c2566b6e019831cc9e2e66d7f8442dff516b)) - SailorSnoW
- add Liquid Glass launcher UI, status island, and setup core - ([fc281b0](https://github.com/SailorSnoW/petit-mac/commit/fc281b087c29b54735f04f03caa0326dafc868b4)) - SailorSnoW
#### Bug Fixes
- harden launcher core, window lifecycle, and add core tests - ([069793f](https://github.com/SailorSnoW/petit-mac/commit/069793f044e5e6a9e53ee1fed2587eb722b6a9b8)) - SailorSnoW
#### Documentation
- (**github**) add community health files and templates - ([4b0c7d6](https://github.com/SailorSnoW/petit-mac/commit/4b0c7d6086f69b64d46ad9949669898d8997ffa6)) - SailorSnoW
- add app preview showcase to README - ([46bf216](https://github.com/SailorSnoW/petit-mac/commit/46bf2166e610378d2ea29b56c4c9702e9559da6f)) - SailorSnoW
- add issue and feature request link to README - ([d73c7cf](https://github.com/SailorSnoW/petit-mac/commit/d73c7cf8fd65c5fb1fee8a7b0953b46fbf2b34d5)) - SailorSnoW
- streamline README and AGENTS guidelines - ([91502cb](https://github.com/SailorSnoW/petit-mac/commit/91502cbb0515f101a7ce1b303fb39b50ce208fef)) - SailorSnoW
#### Build
- add app icon generation, codesigning, and macOS 26 CI - ([fefd8e7](https://github.com/SailorSnoW/petit-mac/commit/fefd8e7fe4f326d02c6cba640cd0c4b141c0876b)) - SailorSnoW
#### Refactoring
- (**ui**) simplify launcher to install, launch, and update - ([a397a78](https://github.com/SailorSnoW/petit-mac/commit/a397a78b83449f3d0653d650589d4b1f2cc76c38)) - SailorSnoW
- drop wrapper source option and translate repo to English - ([54c7575](https://github.com/SailorSnoW/petit-mac/commit/54c75753d9e33c1f2c4583c8fff307247fb18a41)) - SailorSnoW

- - -

Changelog generated by [cocogitto](https://github.com/cocogitto/cocogitto).
# Petit Mac

Lanceur macOS natif, open-source et non officiel permettant de configurer et lancer **Petit Planet** sur Mac Apple Silicon sans passer par le Terminal.

> **Avertissement** : Projet communautaire non officiel, sans affiliation avec HoYoverse / Cognosphere. Aucun fichier de jeu, installeur propriétaire ou binaire Apple (`D3DMetal`) n'est hébergé ni redistribué dans ce dépôt.

## Stack

- **macOS natif** : Swift 6 + SwiftUI (cible macOS 14.6+ / Apple Silicon)
- **Runtime Windows** : orchestration à la volée des releases officielles **Sikarugir** (Wine 11 + **DXMT** + **MSync**, sans `D3DMetal`, sans modification client) + installeur officiel **HoYoPlay**
- **Environnement de dev** : Nix Flake (`lefthook`, `cocogitto`, `nixfmt`, `create-dmg`) + `direnv` + toolchain Xcode (`swift`, `swift format`)
- **Qualité** : Hooks Git locaux (`lefthook` + Conventional Commits sans co-author LLM) + CI GitHub Actions

## Démarrage rapide

```sh
direnv allow
swift build
swift test

# Générer et lancer le bundle macOS .app
sh scripts/bundle-app.sh debug
open dist/PetitMac.app
```

## Vérifications locales

```sh
swift format lint --strict --recursive Sources Tests Package.swift
swift test
nixfmt --check flake.nix
```

## Conventions

Voir [AGENTS.md](./AGENTS.md) pour les règles légales, d'architecture, de style et de commits.

## Licence

Distribué sous licence **GNU GPL v3.0 ou ultérieure** ([LICENSE](./LICENSE)), compatible avec les composants open-source amont (Wine `LGPL-2.1`, DXMT `LGPL-2.1+`, Sikarugir `LGPL-2.1`) et protégeant le projet contre les forks fermés. *Petit Planet* et *HoYoPlay* restent la propriété exclusive de HoYoverse / Cognosphere.

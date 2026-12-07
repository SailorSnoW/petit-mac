{
  description = "Petit Mac - Unofficial macOS launcher for Petit Planet (SwiftUI + Wine 11/DXMT + Sophon)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs =
    {
      self,
      nixpkgs,
      flake-utils,
    }:
    flake-utils.lib.eachSystem
      [
        "aarch64-darwin"
        "x86_64-darwin"
      ]
      (
        system:
        let
          pkgs = import nixpkgs {
            inherit system;
          };

          sparkle = pkgs.stdenvNoCC.mkDerivation rec {
            pname = "sparkle";
            version = "2.10.1";

            src = pkgs.fetchurl {
              url = "https://github.com/sparkle-project/Sparkle/releases/download/${version}/Sparkle-${version}.tar.xz";
              sha256 = "1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27";
            };

            sourceRoot = ".";
            dontFixup = true;

            installPhase = ''
              runHook preInstall
              mkdir -p "$out/bin"
              for tool in generate_keys sign_update generate_appcast BinaryDelta; do
                if [ -x "bin/$tool" ]; then
                  cp -a "bin/$tool" "$out/bin/$tool"
                fi
              done
              runHook postInstall
            '';
          };
        in
        {
          formatter = pkgs.nixfmt;

          devShells.default = pkgs.mkShellNoCC {
            packages = with pkgs; [
              lefthook
              cocogitto
              nixfmt
              create-dmg
              rustup
              sparkle
            ];

            shellHook = ''
              if [ -d /Applications/Xcode.app/Contents/Developer ]; then
                export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
                unset SDKROOT
              fi

              if [ -d .git ] && [ -f lefthook.yml ]; then
                lefthook install >/dev/null 2>&1 || true
              fi
            '';
          };
        }
      );
}

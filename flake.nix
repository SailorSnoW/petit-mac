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

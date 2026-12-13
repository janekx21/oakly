{
  description = "MessagePack codecs for Koka, backed by msgpack-c";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
  inputs.flake-utils.url = "github:numtide/flake-utils";

  outputs =
    {
      self,
      nixpkgs,
      flake-utils,
    }:
    flake-utils.lib.eachDefaultSystem (
      system:
      let
        pkgs = nixpkgs.legacyPackages.${system};
      in
      {
        devShells.default = pkgs.mkShell {
          # nixpkgs' msgpack-c ships msgpack-c.pc; the Makefile picks it up
          # via pkg-config (and falls back to `msgpack` on Debian/Ubuntu).
          packages = with pkgs; [
            koka
            gcc
            gnumake
            pkg-config
            msgpack-c
            python3
            pnpm
            nodejs
          ];
          shellHook = ''
            export LANG=C.UTF-8 LC_ALL=C.UTF-8
            echo "koka: $(koka --version | head -1)"
          '';
        };
      }
    );
}

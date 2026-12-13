{
  description = "Oakly flake";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
  inputs.flake-utils.url = "github:numtide/flake-utils";

  outputs =
    {
      nixpkgs,
      flake-utils,
      ...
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
            just

            # Running example
            watchexec

            # Running dev server for frontend
            devd

          ];
          shellHook = ''
            export LANG=C.UTF-8 LC_ALL=C.UTF-8
            export MSGPACK_PKG=$(pkg-config --exists msgpack-c && echo msgpack-c || echo msgpack)
            export KFLAGS="--ccopts=\"-I. -I../../server $(pkg-config --cflags $MSGPACK_PKG)\" --cclinkopts=\"$(pkg-config --libs $MSGPACK_PKG)\""

            export KOKA_OPTIONS="-imsgpack;vdom;dbsp;server;"
          '';
        };
      }
    );
}

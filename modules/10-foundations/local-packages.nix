{inputs, ...}: {
  perSystem = {system, lib, ...}: let
    pkgs = inputs.nixpkgs-unstable.legacyPackages.${system};
    upstreamAviary = inputs.aviary.packages.${system}.default;
  in {
    packages = lib.optionalAttrs (system == "x86_64-linux") (
      pkgs.lib.filesystem.packagesFromDirectoryRecursive {
        inherit (pkgs) callPackage;
        directory = ../../pkgs;
      }
      // {
        skwir = import ../../lib/skwir-package.nix {
          inherit pkgs;
          upstream = inputs.skwir.packages.${system}.minimal;
        };
        # Do not override the upstream Rust derivation: its signed Cachix
        # object must remain substitutable. Adapt only the desktop entry.
        aviary = pkgs.symlinkJoin {
          name = "aviary-${upstreamAviary.version}";
          inherit (upstreamAviary) pname version meta;
          paths = [upstreamAviary];
          postBuild = ''
            rm "$out/share/applications/aviary.desktop"
            sed '/^MimeType=/d' "${upstreamAviary}/share/applications/aviary.desktop" > "$out/share/applications/aviary.desktop"
          '';
          passthru.upstream = upstreamAviary;
        };
      }
    );
  };
}

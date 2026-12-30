{...}: {
  perSystem = {
    inputs',
    lib,
    pkgs,
    system,
    ...
  }: let
    root = ../..;
    source = lib.fileset.toSource {
      inherit root;
      fileset = lib.fileset.fileFilter (file: file.hasExt "nix") root;
    };
  in {
    formatter = inputs'.nixpkgs.legacyPackages.alejandra;
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      formatting =
        pkgs.runCommand "check-nix-formatting" {
          nativeBuildInputs = [inputs'.nixpkgs.legacyPackages.alejandra];
        } ''
          alejandra --check ${source}
          touch "$out"
        '';
    };
  };
}

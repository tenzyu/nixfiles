{self, ...}: {
  perSystem = {
    lib,
    pkgs,
    system,
    ...
  }: let
    package = import ../../../tests/desktop/selected-package.nix {
      inherit lib;
      home = self.nixosConfigurations.neko5.config.home-manager.users.tenzyu;
    };
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      cclip-data-control =
        pkgs.runCommand "cclip-ext-data-control" {
          nativeBuildInputs = [pkgs.python3];
        } ''
          python3 ${../../../scripts/desktop/test-cclip-data-control.py} ${package "cclip"}/bin
          touch "$out"
        '';
    };
  };
}

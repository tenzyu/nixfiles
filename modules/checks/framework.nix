{
  inputs,
  self,
  ...
}: {
  perSystem = {
    pkgs,
    system,
    ...
  }: let
    inherit (inputs.nixpkgs) lib;
    suitesRoot = ../../tests/framework;
    suites =
      lib.mapAttrs' (file: _:
        lib.nameValuePair (lib.removeSuffix ".nix" file)
        (import (suitesRoot + "/${file}") {
          inherit lib;
          flake = self;
        }))
      (lib.filterAttrs (file: _: lib.hasSuffix ".nix" file) (builtins.readDir suitesRoot));
    suiteChecks =
      lib.mapAttrs (name: cases: let
        # runTests ordinarily filters by name and permits a selection list.
        # At the admission boundary every case is mandatory.
        failures = lib.runTests (cases // {tests = lib.attrNames cases;});
      in
        assert lib.assertMsg (cases != {} && !(cases ? tests)) ("Invalid or empty framework suite: " + name);
        assert lib.assertMsg (failures == [])
        ("Nix configuration regressions: " + builtins.toJSON (map (failure: name + "." + failure.name) failures));
          pkgs.runCommand ("framework-" + name) {} "touch $out")
      suites
      // {
        module-layout =
          pkgs.runCommand "framework-module-layout" {
            nativeBuildInputs = [pkgs.nix pkgs.gnugrep];
          } ''
            export NIX_STATE_DIR="$TMPDIR/nix-state"
            bash ${../../tests/framework/test-module-layout.sh} ${../default.nix} ${inputs.nixpkgs}/lib ${inputs.import-tree}
            touch "$out"
          '';
      };
    homeCollisions =
      lib.mapAttrs (name: host: let
        environment = host.config.systemd.services.home-manager-tenzyu.environment;
        probe = host.config.home-manager.users.tenzyu.home.activation.checkLinkTargets.data;
      in
        pkgs.runCommand "home-collisions-${name}"
        (lib.filterAttrs (key: _: lib.hasPrefix "HOME_MANAGER_BACKUP_" key) environment)
        ''
          export HOME="$TMPDIR/home"
          newGenPath="$TMPDIR/generation"
          mkdir -p "$HOME" "$newGenPath/home-files"
          echo managed > "$newGenPath/home-files/example"
          echo local > "$HOME/example"
          (
            ${probe}
          )
          backup="$HOME/example.$HOME_MANAGER_BACKUP_EXT"
          echo original > "$backup"
          if (
            ${probe}
          ); then
            exit 1
          fi
          test "$(cat "$HOME/example")" = local
          test "$(cat "$backup")" = original
          touch "$out"
        '')
      self.nixosConfigurations;
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      framework =
        (pkgs.linkFarm "framework-check" {
          suites = pkgs.linkFarm "framework-suites" suiteChecks;
          home-collisions = pkgs.linkFarm "home-collisions" homeCollisions;
        }).overrideAttrs (old: {
          passthru = (old.passthru or {}) // {suites = suiteChecks;};
        });
      composition-diagnostics =
        pkgs.runCommand "composition-diagnostics" {
          nativeBuildInputs = [pkgs.nix pkgs.gnugrep];
        } ''
          export NIX_STATE_DIR="$TMPDIR/nix-state"
          bash ${../../tests/framework/test-composition-diagnostics.sh} ${inputs.nixpkgs}/lib ${../../lib/composition.nix} ${../../tests/framework/fixtures/composition-diagnostics.nix}
          touch "$out"
        '';
    };
  };
}

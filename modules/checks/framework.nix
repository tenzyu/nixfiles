{
  inputs,
  self,
  ...
}: {
  perSystem = {
    config,
    pkgs,
    system,
    ...
  }: let
    inherit (inputs.nixpkgs) lib;
    # Exercise the native NixOS/HM adapter without installing the production
    # feature registry in every synthetic account and priority probe.
    frameworkBase = inputs.flake-parts.lib.evalFlakeModule {inherit inputs;} {
      imports = [
        ../framework/flake-parts.nix
        ../framework/configurations.nix
      ];
      systems = [system];
      flake.lib.nixfilesOverlays = self.lib.nixfilesOverlays;
    };
    suitesRoot = ../../tests/framework;
    sharedSuites =
      lib.mapAttrs' (file: _:
        lib.nameValuePair (lib.removeSuffix ".nix" file)
        (import (suitesRoot + "/${file}") {
          inherit lib frameworkBase;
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
      config.frameworkSuites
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
      lib.mapAttrs (name: host:
        pkgs.linkFarm "home-collisions-${name}" (lib.mapAttrs (user: home: let
            environment = host.config.systemd.services."home-manager-${user}".environment;
            probe = home.home.activation.checkLinkTargets.data;
          in
            pkgs.runCommand "home-collisions-${name}-${user}"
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
          host.config.home-manager.users))
      self.nixosConfigurations;
  in {
    options.frameworkSuites = lib.mkOption {
      type = lib.types.lazyAttrsOf (lib.types.lazyAttrsOf (lib.types.uniq lib.types.raw));
      default = {};
      description = "Behavioral cases grouped by the existing framework suite name.";
    };
    config._module.args.frameworkBase = frameworkBase;
    # Replay the native HM submodule with the same OS, projections and packages.
    # Use host.extendModules when a change feeds back into system policy.
    config._module.args.homeWith = host: user: settings: let
      users = host.options.home-manager.users;
      extra = {
        file = "homeWith";
        value.${user} = settings;
      };
      merged = users.type.merge users.loc (users.definitionsWithLocations ++ [extra]);
    in
      assert users.highestPrio == lib.modules.defaultOverridePriority;
        merged.${user};
    config._module.args.adapterFixture = import ../../tests/framework/fixtures/adapter.nix {
      inherit lib;
      flake = self;
    };
    config.frameworkSuites = sharedSuites;
    config.checks = lib.optionalAttrs (system == "x86_64-linux") {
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

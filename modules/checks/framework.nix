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
    frameworkBase = inputs.flake-parts.lib.evalFlakeModule {inherit inputs;} {
      imports = [
        ../framework/flake-parts.nix
        ../framework/configurations.nix
      ];
      systems = [system];
      flake.lib.nixfilesOverlays = self.lib.nixfilesOverlays;
    };
    homeWith = host: user: settings: let
      users = host.options.local.profiles;
      extra = {
        file = "homeWith";
        value.${user} = settings;
      };
      merged = users.type.merge users.loc (users.definitionsWithLocations ++ [extra]);
    in
      assert users.highestPrio == lib.modules.defaultOverridePriority;
        merged.${user};
    isolatedHome = ''
      export HOME="$TMPDIR/home"
      export XDG_CONFIG_HOME="$HOME/.config" XDG_CACHE_HOME="$HOME/.cache"
      export XDG_DATA_HOME="$HOME/.local/share" XDG_STATE_HOME="$HOME/.local/state"
      export XDG_CONFIG_DIRS="$TMPDIR/etc/xdg" XDG_DATA_DIRS="$TMPDIR/share"
      export XDG_RUNTIME_DIR="$TMPDIR/run"
      mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$XDG_CONFIG_DIRS" "$XDG_DATA_DIRS"
      mkdir -m 700 "$XDG_RUNTIME_DIR"
    '';
    suitesRoot = ../../tests/framework;
    sharedSuites =
      lib.mapAttrs' (file: _:
        lib.nameValuePair (lib.removeSuffix ".nix" file)
        (import (suitesRoot + "/${file}") {
          inherit lib frameworkBase homeWith;
          flake = self;
        }))
      (lib.filterAttrs (file: _: lib.hasSuffix ".nix" file) (builtins.readDir suitesRoot));
    suiteChecks =
      lib.mapAttrs (name: cases: let
        # runTests ordinarily filters by name and permits a selection list.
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
            ${isolatedHome}
            export NIX_STATE_DIR="$TMPDIR/nix-state"
            bash ${../../tests/framework/test-module-layout.sh} ${../default.nix} ${inputs.nixpkgs}/lib ${inputs.import-tree}
            touch "$out"
          '';
      };
    profileScripts = lib.fileset.toSource {
      root = ../framework/_configurations;
      fileset = lib.fileset.unions [
        ../framework/_configurations/apply-files.sh
        ../framework/_configurations/apply-files.py
        ../framework/_configurations/test-apply-files.sh
      ];
    };
    legacyFiles = pkgs.runCommand "home-manager-files" {} ''
      mkdir -p "$out/.config"
      touch "$out/.config/replaced" "$out/.config/retired"
    '';
    homeCollisions =
      pkgs.runCommand "home-collisions" {
        nativeBuildInputs = [pkgs.jq pkgs.python3];
      } ''
        ${isolatedHome}
        bash ${profileScripts}/test-apply-files.sh ${profileScripts}/apply-files.sh ${legacyFiles}
        touch "$out"
      '';
  in {
    options.frameworkSuites = lib.mkOption {
      type = lib.types.lazyAttrsOf (lib.types.lazyAttrsOf (lib.types.uniq lib.types.raw));
      default = {};
      description = "Behavioral cases grouped by the existing framework suite name.";
    };
    config._module.args.frameworkBase = frameworkBase;
    config._module.args.homeWith = homeWith;
    config._module.args.adapterFixture = import ../../tests/framework/fixtures/adapter.nix {
      base = self.debug;
      inherit lib homeWith;
    };
    config.frameworkSuites = sharedSuites;
    config.checks = lib.optionalAttrs (system == "x86_64-linux") {
      framework =
        (pkgs.linkFarm "framework-check" {
          suites = pkgs.linkFarm "framework-suites" suiteChecks;
          home-collisions = homeCollisions;
        }).overrideAttrs (old: {
          passthru =
            (old.passthru or {})
            // {
              inherit homeCollisions;
              suites = suiteChecks;
            };
        });
      composition-diagnostics =
        pkgs.runCommand "composition-diagnostics" {
          nativeBuildInputs = [pkgs.nix pkgs.gnugrep];
        } ''
          ${isolatedHome}
          export NIX_STATE_DIR="$TMPDIR/nix-state"
          bash ${../../tests/framework/test-composition-diagnostics.sh} ${inputs.nixpkgs}/lib ${../../lib/composition.nix} ${../../tests/framework/fixtures/composition-diagnostics.nix}
          touch "$out"
        '';
    };
  };
}

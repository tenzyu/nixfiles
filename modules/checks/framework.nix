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
    frameworkBase = config.frameworkTesting.frameworkBase;
    homeWith = config.frameworkTesting.homeWith;
    inherit (inputs.nixpkgs) lib;
    isolatedHome = ''
      export HOME="$TMPDIR/home"
      export XDG_CONFIG_HOME="$HOME/.config" XDG_CACHE_HOME="$HOME/.cache"
      export XDG_DATA_HOME="$HOME/.local/share" XDG_STATE_HOME="$HOME/.local/state"
      export XDG_CONFIG_DIRS="$TMPDIR/etc/xdg" XDG_DATA_DIRS="$TMPDIR/share"
      export XDG_RUNTIME_DIR="$TMPDIR/run"
      mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$XDG_CONFIG_DIRS" "$XDG_DATA_DIRS"
      mkdir -m 700 "$XDG_RUNTIME_DIR"
    '';
    suitesRoot = ./_framework;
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
            bash ${./_framework/test-module-layout.sh} ${../default.nix} ${../framework/_configurations/hosts.nix} ${inputs.nixpkgs}/lib ${inputs.import-tree}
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
    frameworkSuites = sharedSuites;
    checks = lib.optionalAttrs (system == "x86_64-linux") {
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
          bash ${./_framework/test-composition-diagnostics.sh} ${inputs.nixpkgs}/lib ${../../public/lib/composition.nix} ${./_framework/fixtures/composition-diagnostics.nix}
          touch "$out"
        '';
    };
  };
}

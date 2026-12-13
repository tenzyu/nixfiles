{inputs, self, ...}: {
  perSystem = {pkgs, system, ...}: let
    inherit (inputs.nixpkgs) lib;
    suitesRoot = ../../tests/framework;
    # Every direct .nix entry is a suite. Fixtures live below fixtures/.
    suites = lib.mapAttrs' (file: _: lib.nameValuePair (lib.removeSuffix ".nix" file)
      (import (suitesRoot + "/${file}") {inherit lib; flake = self;}))
      (lib.filterAttrs (file: _: lib.hasSuffix ".nix" file) (builtins.readDir suitesRoot));
    suiteChecks = lib.mapAttrs (name: cases: let
      # runTests ordinarily filters by name and permits a selection list.
      # At the admission boundary every case is mandatory.
      failures = lib.runTests (cases // {tests = lib.attrNames cases;});
    in
      assert lib.assertMsg (cases != {} && !(cases ? tests)) ("Invalid or empty framework suite: " + name);
      assert lib.assertMsg (failures == [])
        ("Nix configuration regressions: " + builtins.toJSON (map (failure: name + "." + failure.name) failures));
      pkgs.runCommand ("framework-" + name) {} "touch $out")
      suites;
    types = let
      inherit (self.debug.options.configurations) nixos homeManager;
      localOptions = kind: name: (((kind.type.getSubOptions [name]).module.type.getSubOptions []).local);
      os = localOptions nixos "neko7";
      user = os.users.type.getSubOptions ["tenzyu"];
      hm = localOptions homeManager "standalone";
    in [
      nixos.type.name
      homeManager.type.name
      os.features.ssh.enable.type.name
      user.features.steam.enable.type.name
      hm.features.steam.enable.type.name
    ];
    # Use the adapter's own public registration boundary; internal helpers
    # and misspelled feature names cannot own package admissibility policy.
    modulesLib = import ../_internal/configurations/lib/modules.nix {inherit lib;};
    registered = lib.unique (
      lib.attrNames (modulesLib.publicModuleAttrs (self.modules.nixos or {}))
      ++ lib.attrNames (modulesLib.publicModuleAttrs (self.modules.homeManager or {}))
    );
    orphanPolicies = lib.subtractLists registered (lib.attrNames self.local.featurePolicies);
    failures = map (name: "unregistered feature policy: " + name) orphanPolicies
      ++ lib.optional
      (types != ["attrsOf" "attrsOf" "nullOr" "nullOr" "nullOr"])
      "typed host and user feature options";
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      framework =
      assert lib.assertMsg (failures == []) ("Nix configuration regressions: " + builtins.toJSON failures);
      (pkgs.linkFarm "framework-check" (lib.mapAttrsToList (name: path: {
        inherit name path;
      }) suiteChecks)).overrideAttrs (old: {
        passthru = (old.passthru or {}) // {suites = suiteChecks;};
      });
      composition-diagnostics = pkgs.runCommand "composition-diagnostics" {
        nativeBuildInputs = [pkgs.nix pkgs.gnugrep];
      } ''
        export NIX_STATE_DIR="$TMPDIR/nix-state"
        bash ${../../tests/framework/test-composition-diagnostics.sh} ${inputs.nixpkgs}/lib ${../../lib/composition.nix} ${../../tests/framework/fixtures/composition-diagnostics.nix}
        touch "$out"
      '';
    };
  };
}

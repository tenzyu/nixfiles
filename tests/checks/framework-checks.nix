{inputs, self, ...}: {
  perSystem = {pkgs, system, ...}: let
    inherit (inputs.nixpkgs) lib;
    suitesRoot = ../../tests/framework;
    suites = {
      shared = import (suitesRoot + "/shared.nix") {inherit lib;};
      features = import (suitesRoot + "/features.nix") {inherit lib;};
      users = import (suitesRoot + "/users.nix") {inherit lib;};
      policies = import (suitesRoot + "/policies.nix") {inherit lib;};
      seed = import (suitesRoot + "/seed.nix") {
        inherit lib;
        composition = import ../../modules/10-foundations/composition.lib.nix {inherit lib;};
      };
      modules = import (suitesRoot + "/modules.nix") {inherit lib;};
      steam = import (suitesRoot + "/integrations-steam.nix") {
        inherit lib;
        integrationModule = (import ../../modules/60-integrations/desktop/hyprland/steam.nix).flake.modules.homeManager.steam;
      };
      parsec = import (suitesRoot + "/integrations.nix") {
        inherit lib;
        integrationModule = (import ../../modules/60-integrations/desktop/hyprland/parsec.nix).flake.modules.homeManager.parsec;
      };
    };
    unitFailures = lib.concatLists (lib.mapAttrsToList
      (suite: tests: map (failure: suite + "." + failure.name) (lib.runTests tests))
      suites);
    adapterFailures = map (failure: failure.name)
      (import (suitesRoot + "/configurations.nix") {flake = self;}).failures;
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
    modulesLib = import ../../modules/10-foundations/configuration-adapter/module-registry.lib.nix {inherit lib;};
    registered = lib.unique (
      lib.attrNames (modulesLib.publicModuleAttrs (self.modules.nixos or {}))
      ++ lib.attrNames (modulesLib.publicModuleAttrs (self.modules.homeManager or {}))
    );
    orphanPolicies = lib.subtractLists registered (lib.attrNames self.local.featurePolicies);
    failures = map (name: "unregistered feature policy: " + name) orphanPolicies
      ++ unitFailures ++ adapterFailures ++ lib.optional
      (types != ["attrsOf" "attrsOf" "nullOr" "nullOr" "nullOr"])
      "typed host and user feature options";
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      framework =
      assert lib.assertMsg (failures == []) ("Nix configuration regressions: " + builtins.toJSON failures);
      pkgs.runCommand "framework-check" {nativeBuildInputs = [pkgs.nix pkgs.gnugrep];} ''
          export NIX_STATE_DIR="$TMPDIR/nix-state"
          bash ${../framework/test-composition-diagnostics.sh} ${inputs.nixpkgs}/lib ${../../modules/10-foundations/composition.lib.nix} ${../framework/composition-diagnostics.nix}
          touch "$out"
        '';
    };
  };
}

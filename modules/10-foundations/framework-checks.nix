{inputs, self, ...}: {
  perSystem = {pkgs, system, ...}: let
    inherit (inputs.nixpkgs) lib;
    suitesRoot = ../../tests/framework;
    shared = ../../lib;
    suites = {
      shared = import (shared + "/tests.nix") {inherit lib;};
      features = import (suitesRoot + "/features.nix") {inherit lib;};
      users = import (suitesRoot + "/users.nix") {inherit lib;};
      policies = import (suitesRoot + "/policies.nix") {inherit lib;};
      seed = import (suitesRoot + "/seed.nix") {
        inherit lib;
        composition = import (shared + "/composition.nix") {inherit lib;};
      };
      modules = import (suitesRoot + "/modules.nix") {inherit lib;};
      steam = import (suitesRoot + "/integrations-steam.nix") {
        inherit lib;
        integrationModule = (import ../60-integrations/desktop/steam-hyprland.nix).flake.modules.homeManager.steam;
      };
      parsec = import (suitesRoot + "/integrations.nix") {
        inherit lib;
        integrationModule = (import ../60-integrations/desktop/parsec-hyprland.nix).flake.modules.homeManager.parsec;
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
    modulesLib = import ../_internal/configurations/lib/modules.nix {inherit lib;};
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
      pkgs.runCommand "framework-check" {} "touch $out";
      composition-diagnostics = pkgs.runCommand "composition-diagnostics" {
        nativeBuildInputs = [pkgs.nix pkgs.gnugrep];
      } ''
        export NIX_STATE_DIR="$TMPDIR/nix-state"
        bash ${../../tests/framework/test-composition-diagnostics.sh} ${inputs.nixpkgs}/lib ${../../lib/composition.nix} ${../../tests/framework/composition-diagnostics.nix}
        touch "$out"
      '';
    };
  };
}

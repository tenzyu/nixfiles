{self, ...}: {
  flake.modules.nixos.neko5-hardware = {
    config,
    lib,
    pkgs,
    ...
  }: let
    enabled = config.local.features.neko5-hardware.enable;
    dbusPaths = ["/etc/dbus-1" "/share/dbus-1"];
    legacyProfile = pkgs.buildEnv {
      name = "neko5-legacy-dbus-projection";
      paths = config.environment.systemPackages;
      inherit (config.environment) extraOutputsToInstall;
      pathsToLink = dbusPaths;
      ignoreCollisions = true;
    };
    contract =
      pkgs.runCommand "neko5-dbus-activation-contract" {
        nativeBuildInputs = [pkgs.python3];
        providers = map toString config.services.dbus.packages;
      } ''
        python3 ${../../../../scripts/hardware/check-dbus-activation.py} ${legacyProfile} $providers
        touch "$out"
      '';
  in {
    # Backport the ownership boundary from nixpkgs#549241 without vendoring the
    # upstream module. Transform the merged values, not individual definitions.
    options.environment.pathsToLink = lib.mkOption {
      apply = paths:
        if enabled
        then
          assert lib.assertMsg (!lib.any (p: lib.elem p ["/" "/etc" "/share"]) paths)
          "A broad system profile link bypasses explicit D-Bus activation ownership";
            lib.filter (p: !lib.any (root: p == root || lib.hasPrefix "${root}/" p) dbusPaths) paths
        else paths;
    };
    options.services.dbus.packages = lib.mkOption {
      apply = packages:
        if enabled
        then
          lib.foldl' (acc: p:
            if lib.any (q: toString p == toString q) acc
            then acc
            else acc ++ [p]) []
          (lib.filter (p: toString p != toString config.system.path) packages)
        else packages;
    };

    config = lib.mkIf enabled {
      services.dbus.packages =
        [config.systemd.package]
        ++ lib.optional config.programs.gamemode.enable config.programs.gamemode.package
        ++ lib.optional config.i18n.inputMethod.enable config.i18n.inputMethod.package;
      # The contract is a build dependency, not a runtime closure dependency.
      system.checks = [contract];
    };
  };

  perSystem = {
    lib,
    pkgs,
    system,
    ...
  }: let
    hosts = self.nixosConfigurations;
    primary = self.nixosConfigurations.neko5.config;
  in {
    deferredChecks = lib.optionalAttrs (system == "x86_64-linux") {
      neko5-dbus-activation-contract.reason = "Full neko5 profile activation coverage (also required by the system build)";
      neko5-dbus-activation-contract.check =
        lib.findFirst
        (p: p.name == "neko5-dbus-activation-contract")
        (throw "Missing neko5 D-Bus activation contract")
        primary.system.checks;
    };
    hostContracts = lib.optionalAttrs (system == "x86_64-linux") {
      neko5-dbus-activation =
        lib.all (host: let
          c = hosts.${host}.config;
          active = host == "neko5";
        in
          (lib.any (p: p.name == "neko5-dbus-activation-contract") c.system.checks) == active)
        (lib.attrNames hosts)
        && !lib.any (p: toString p == toString primary.system.path) primary.services.dbus.packages
        && !(lib.elem "/share/dbus-1" primary.environment.pathsToLink)
        && !(lib.elem "/etc/dbus-1" primary.environment.pathsToLink);
    };
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      neko5-dbus-activation-fixtures =
        pkgs.runCommand "neko5-dbus-activation-fixtures" {
          nativeBuildInputs = [pkgs.python3];
        } ''
          python3 ${../../../../tests/hardware/dbus-activation.py} ${../../../../scripts/hardware/check-dbus-activation.py}
          touch "$out"
        '';
    };
  };
}

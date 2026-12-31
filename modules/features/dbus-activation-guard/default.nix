{...}: {
  flake.modules.nixos.dbus-activation-guard = {
    config,
    lib,
    pkgs,
    ...
  }: let
    enabled = config.local.features.dbus-activation-guard.enable;
    inherit (config.local.dbusActivationGuard) derivationPrefix;
    dbusPaths = ["/etc/dbus-1" "/share/dbus-1"];
    legacyProfile = pkgs.buildEnv {
      name = "${derivationPrefix}-legacy-dbus-projection";
      paths = config.environment.systemPackages;
      inherit (config.environment) extraOutputsToInstall;
      pathsToLink = dbusPaths;
      ignoreCollisions = true;
    };
    contract =
      pkgs.runCommand "${derivationPrefix}-dbus-activation-contract" {
        nativeBuildInputs = [pkgs.python3];
        providers = map toString config.services.dbus.packages;
      } ''
        python3 ${./_assets/check-dbus-activation.py} ${legacyProfile} $providers
        touch "$out"
      '';
  in {
    options.local.dbusActivationGuard.derivationPrefix = lib.mkOption {
      type = lib.types.strMatching "[A-Za-z0-9][A-Za-z0-9_.-]*";
      default = "system";
      description = "Prefix for the legacy D-Bus projection and contract derivations.";
    };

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
      # Keep the core activation providers ahead of application packages.
      services.dbus.packages = lib.mkBefore (
        [config.systemd.package]
        ++ lib.optional config.programs.gamemode.enable config.programs.gamemode.package
        ++ lib.optional config.i18n.inputMethod.enable config.i18n.inputMethod.package
      );
      # The contract is a build dependency, not a runtime closure dependency.
      system.checks = [contract];
    };
  };
}

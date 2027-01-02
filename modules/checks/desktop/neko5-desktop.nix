{self, ...}: {
  perSystem = {
    lib,
    pkgs,
    system,
    ...
  }: let
    host = self.nixosConfigurations.neko5;
    user = "tenzyu";
    gamescope =
      (host.extendModules {
        modules = [
          {
            local.features.jay.enable = lib.mkForce false;
            local.features.gamescope.enable = true;
            local.users.${user} = {
              features.jay.enable = lib.mkForce false;
              homeModule.local.osuLazer.disableIntelCcs = lib.mkForce false;
            };
          }
        ];
      }).config;
    session = c: let
      home = c.local.profiles.${user};
    in {
      inherit (c.networking) hostName;
      inherit (c.system) stateVersion;
      inherit (home.home) homeDirectory sessionVariables sessionPath;
      history = {
        inherit (home.xdg) stateHome;
        inherit (home.local.zsh.history) path size save;
      };
      firefox = home.local.firefox.configPath;
      inherit (c.networking.firewall) interfaces;
      mimeApps = home.xdg.configFile."mimeapps.list";
    };
    launchers = host:
      lib.filter (name: lib.elem name ["start-jay" "start-gamescope"])
      (map (p: p.name or "") host.environment.systemPackages);
    hasJay = c: lib.any (p: lib.getName p == "start-jay") c.local.profiles.${user}.home.packages;
    primary = host.config;
  in {
    packages = lib.optionalAttrs (system == "x86_64-linux") {
      neko5-gamescope = gamescope.system.build.toplevel;
    };
    deferredChecks = lib.optionalAttrs (system == "x86_64-linux") {
      neko5-dbus-activation-contract.runBy = "neko5-system";
      neko5-dbus-activation-contract.reason = "Full neko5 profile activation coverage (also required by the system build)";
      neko5-dbus-activation-contract.check =
        lib.findFirst
        (p: p.name == "neko5-dbus-activation-contract")
        (throw "Missing neko5 D-Bus activation contract")
        primary.system.checks;
    };
    hostContractsByHost.neko5 = lib.optionalAttrs (system == "x86_64-linux") {
      neko5-dbus-activation =
        !lib.any (p: toString p == toString primary.system.path) primary.services.dbus.packages
        && !(lib.elem "/share/dbus-1" primary.environment.pathsToLink)
        && !(lib.elem "/etc/dbus-1" primary.environment.pathsToLink);
      neko5-gamescope =
        launchers primary == []
        && hasJay primary
        && !hasJay gamescope
        && launchers gamescope == ["start-gamescope"]
        && !lib.any (p: lib.getName p == "swaylock") gamescope.local.profiles.${user}.home.packages
        && session primary == session gamescope
        && primary.local.profiles.${user}.local.osuLazer.disableIntelCcs
        && !gamescope.local.profiles.${user}.local.osuLazer.disableIntelCcs;
    };
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      neko5-dbus-activation-fixtures =
        pkgs.runCommand "neko5-dbus-activation-fixtures" {
          nativeBuildInputs = [pkgs.python3];
        } ''
          python3 ${./_neko5-desktop/test-dbus-activation.py} ${../../features/dbus-activation-guard/_assets/check-dbus-activation.py}
          touch "$out"
        '';
    };
  };
}

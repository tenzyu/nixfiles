{
  self,
  lib,
  ...
}: {
  perSystem = {system, ...}: let
    daily = self.nixosConfigurations.neko5.config;
    gamescope = self.lib.neko5Gamescope;
    session = c: let
      home = c.home-manager.users.tenzyu;
    in {
      inherit (c.networking) hostName;
      inherit (c.system) stateVersion;
      inherit (home.home) homeDirectory sessionVariables sessionPath;
      homeVersion = home.home.stateVersion;
      history = home.programs.zsh.history.path;
      firefox = home.programs.firefox.configPath;
      inherit (c.networking.firewall) interfaces;
      inherit (home.xdg.mimeApps) defaultApplications;
    };
    launchers = host:
      lib.filter (name: lib.elem name ["start-jay" "start-gamescope"])
      (map (p: p.name or "") host.environment.systemPackages);
  in
    lib.mkIf (system == "x86_64-linux") {
      packages.neko5-gamescope = gamescope.system.build.toplevel;
      hostContracts.neko5-gamescope =
        launchers daily
        == ["start-jay"]
        && launchers gamescope == ["start-gamescope"]
        && session daily == session gamescope
        && daily.home-manager.users.tenzyu.local.osuLazer.disableIntelCcs
        && !gamescope.home-manager.users.tenzyu.local.osuLazer.disableIntelCcs;
    };

  flake.lib.neko5Gamescope =
    (self.nixosConfigurations.neko5.extendModules {
      modules = [
        {
          local.features.jay.enable = lib.mkForce false;
          local.users.tenzyu.features.jay.enable = lib.mkForce false;
          local.features.gamescope.enable = true;
          local.users.tenzyu.homeModule.local.osuLazer.disableIntelCcs = lib.mkForce false;
        }
      ];
    }).config;
}

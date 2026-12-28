{lib, ...}: {
  perSystem = {
    desktopFixture,
    system,
    ...
  }: let
    inherit (desktopFixture) host user;
    daily = host.config;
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
      home = c.home-manager.users.${user};
    in {
      inherit (c.networking) hostName;
      inherit (c.system) stateVersion;
      inherit (home.home) homeDirectory sessionVariables sessionPath;
      homeVersion = home.home.stateVersion;
      history = {
        inherit (home.xdg) stateHome;
        inherit (home.programs.zsh.history) path size save;
      };
      firefox = home.programs.firefox.configPath;
      inherit (c.networking.firewall) interfaces;
      inherit (home.xdg.mimeApps) defaultApplications;
    };
    launchers = host:
      lib.filter (name: lib.elem name ["start-jay" "start-gamescope"])
      (map (p: p.name or "") host.environment.systemPackages);
  in
    lib.mkIf (system == "x86_64-linux") {
      _module.args.gamescopeFixture = gamescope;
      packages.neko5-gamescope = gamescope.system.build.toplevel;
      hostContracts.neko5-gamescope =
        launchers daily
        == ["start-jay"]
        && launchers gamescope == ["start-gamescope"]
        && !lib.any (p: lib.getName p == "swaylock") gamescope.home-manager.users.${user}.home.packages
        && session daily == session gamescope
        && daily.home-manager.users.${user}.local.osuLazer.disableIntelCcs
        && !gamescope.home-manager.users.${user}.local.osuLazer.disableIntelCcs;
    };
}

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
  in
    lib.mkIf (system == "x86_64-linux") {
      _module.args.gamescopeFixture = gamescope;
      packages.neko5-gamescope = gamescope.system.build.toplevel;
      hostContracts.neko5-gamescope =
        launchers daily
        == ["start-jay"]
        && launchers gamescope == ["start-gamescope"]
        && !lib.any (p: lib.getName p == "swaylock") gamescope.local.profiles.${user}.home.packages
        && session daily == session gamescope
        && daily.local.profiles.${user}.local.osuLazer.disableIntelCcs
        && !gamescope.local.profiles.${user}.local.osuLazer.disableIntelCcs;
    };
}

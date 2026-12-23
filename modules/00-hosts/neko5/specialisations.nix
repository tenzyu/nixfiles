{
  self,
  lib,
  ...
}: {
  perSystem = {system, ...}:
    lib.mkIf (system == "x86_64-linux") {
      packages.neko5-gamescope =
        (self.nixosConfigurations.neko5.extendModules {
          modules = [self.lib.neko5GamescopeModule];
        }).config.system.build.toplevel;
    };

  flake.lib.neko5GamescopeModule = {lib, ...}: {
    local.features.jay.enable = lib.mkForce false;
    local.users.tenzyu.features.jay.enable = lib.mkForce false;
    local.features.gamescope.enable = true;
    local.users.tenzyu.homeModule.local.osuLazer.disableIntelCcs = lib.mkForce false;
  };
}

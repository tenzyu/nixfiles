{
  config,
  inputs,
  self,
  ...
}: let
  computeHostName = config.local.compute.host;
in {
  perSystem = {
    ...
  }: let
    inherit (inputs.nixpkgs) lib;
    desktopHost = self.nixosConfigurations.neko5;
    desktopUser = "tenzyu";
    desktopHm = desktopHost.config.local.profiles.${desktopUser};
    desktopPackage = name:
      lib.findFirst (p: lib.getName p == name)
      (throw "Missing selected desktop package: ${name}")
      desktopHm.home.packages;
    gamescope =
      (desktopHost.extendModules {
        modules = [
          {
            local.features.jay.enable = lib.mkForce false;
            local.features.gamescope.enable = true;
            local.users.${desktopUser} = {
              features.jay.enable = lib.mkForce false;
              homeModule.local.osuLazer.disableIntelCcs = lib.mkForce false;
            };
          }
        ];
      }).config;
  in {
    _module.args = {
      computeFixture = {
        host = self.nixosConfigurations.${computeHostName};
        user = "tenzyu";
      };
      desktopFixture = {
        host = desktopHost;
        user = desktopUser;
        hm = desktopHm;
        package = desktopPackage;
      };
      gamescopeFixture = gamescope;
    };
  };
}

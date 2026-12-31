{
  config,
  inputs,
  self,
  ...
}: let
  computeHostName = config.local.compute.host;
in {
  perSystem = {...}: let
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
    fixture = type: value:
      lib.mkOption {
        inherit type;
        default = value;
        readOnly = true;
        internal = true;
      };
    inherit (lib) types;
  in {
    options.hostFixtures = {
      compute = {
        host = fixture types.raw self.nixosConfigurations.${computeHostName};
        user = fixture types.str "tenzyu";
      };
      desktop = {
        host = fixture types.raw desktopHost;
        user = fixture types.str desktopUser;
        hm = fixture types.raw desktopHm;
        package = fixture (types.functionTo types.package) desktopPackage;
      };
      gamescope = fixture types.raw gamescope;
    };
  };
}

{
  flake,
  lib,
  ...
}: let
  f = flake;
  hm = features: extra:
    ((f.debug.extendModules {
      modules = [
        {
          configurations.homeManager.audit.module = lib.mkMerge [
            {
              home = {
                username = "fixture";
                homeDirectory = "/fixture/home";
                stateVersion = "26.11";
              };
              local.features = lib.genAttrs features (_: {enable = true;});
            }
            extra
          ];
        }
      ];
    }).config.flake.homeConfigurations.audit).config;
  os = features: extra:
    ((f.debug.extendModules {
      modules = [
        {
          configurations.nixos.audit.module = lib.mkMerge [
            {
              system.stateVersion = "26.11";
              local.features = lib.genAttrs features (_: {enable = true;});
            }
            extra
          ];
        }
      ];
    }).config.flake.nixosConfigurations.audit).config;
  has = name: ps: lib.any (p: lib.getName p == name) ps;
  homeOff = hm [] {};
  sysOff = os [] {};
  homePolicy = h: name:
    h.nixpkgs.config.allowUnfreePredicate {
      pname = name;
      version = "1";
    };
  offPkg = name: !(has name homeOff.home.packages);
in {
  inherit hm os has homeOff sysOff homePolicy offPkg;
}

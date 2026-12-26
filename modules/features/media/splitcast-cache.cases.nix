{
  lib,
  self,
  ...
}: {
  perSystem.frameworkSuites.configurations = {
    testSplitcastCacheIsScopedToEnabledConsumerRoles = let
      cache = capture: production: let
        host =
          (self.nixosConfigurations.neko7.extendModules {
            modules = [
              {
                local.features = {
                  splitcast-capture.enable = lib.mkForce capture;
                  splitcast-production.enable = lib.mkForce production;
                };
              }
            ];
          }).config;
        settings = host.nix.settings;
      in {
        urls = builtins.length (builtins.filter (lib.hasPrefix "https://github.com/tenzyu/splitcast/releases/download/") settings.extra-substituters);
        keys = builtins.length (builtins.filter (lib.hasPrefix "splitcast-1:") settings.extra-trusted-public-keys);
      };
    in {
      expr = {
        disabled = cache false false;
        capture = cache true false;
        production = cache false true;
      };
      expected = {
        disabled = {
          urls = 0;
          keys = 0;
        };
        capture = {
          urls = 1;
          keys = 1;
        };
        production = {
          urls = 1;
          keys = 1;
        };
      };
    };
  };
}

{
  base,
  homeWith,
  lib,
}: let
  fixture = base.extendModules {
    modules = [
      {
        flake.modules.nixos.adapter-check = {config, ...}: {
          config = lib.mkIf config.local.features.adapter-check.enable {
            environment.variables.ADAPTER_SYSTEM = "enabled";
          };
        };
        flake.modules.user.adapter-check = {
          config,
          osConfig,
          pkgs,
          configurationName,
          ...
        }: {
          config = lib.mkIf config.local.features.adapter-check.enable {
            home.sessionVariables.ADAPTER_HOME = "enabled";
            local.user.email = lib.mkDefault "fallback@example.invalid";
            home.sessionVariables.ADAPTER_SCOPE = osConfig.networking.hostName;
            home.sessionVariables.ADAPTER_CONFIGURATION = configurationName;
            home.packages = [pkgs.hello];
          };
        };
        flake.modules.user.adapter-home-default.local.features.adapter-home-default.enable =
          lib.mkDefault true;
        flake.modules.user.adapter-unselected-on.local.features.adapter-unselected-on.enable =
          lib.mkDefault true;
        flake.modules.user.adapter-unselected-off.local.features.adapter-unselected-off.enable =
          lib.mkDefault false;
        flake.modules.user.adapter-unselected-empty = {};
        flake.local.featurePolicies.adapter-check = {
          unfree = ["adapter-unfree"];
          permittedInsecure = ["adapter-insecure-1"];
        };

        configurations.nixos = {
          adapter-active.module = {
            imports = [
              ({config, ...}: {
                config = lib.mkIf config.local.features.adapter-check.enable {
                  environment.variables.ADAPTER_IMPORT = "included";
                  users.users.alice.linger = lib.mkDefault false;
                };
              })
            ];
            users.users.alice = {
              linger = true;
              openssh.authorizedKeys.keys = ["fixture-key"];
            };
            local.profiles.alice.home.sessionVariables.ADAPTER_DIRECT = "direct";
            local.context.flakePath = "/fixture";
            system.stateVersion = "24.05";
            local.users.alice = {
              accountModule = {
                home = "/fixture/alice";
                extraGroups = ["wheel"];
              };
              homeModule = {
                local.user.email = "alice@example.invalid";
                xdg.stateHome = "/fixture/state";
              };
              features = {
                adapter-check.enable = lib.mkDefault false;
                adapter-home-default.enable = false;
              };
            };
          };
          adapter-conflict.module = {
            system.stateVersion = lib.mkDefault "26.11";
            local.features.adapter-check.enable = false;
            local.users.alice.features.adapter-check.enable = true;
          };
          adapter-disabled.module.local = {
            users.alice = {
              enable = false;
              features.adapter-check.enable = true;
              accountModule.extraGroups = ["wheel"];
              homeModule.home.sessionVariables.DISABLED_USER_PROBE = "must-not-materialize";
            };
          };
          adapter-defaults.module = {
            system.stateVersion = lib.mkDefault "26.11";
            local.users = {
              alice = {
                accountModule.home = "/fixture/alice";
                homeModule.local.features.adapter-check.enable = true;
              };
              bob = {
                accountModule.home = "/fixture/bob";
                homeModule.local.features.adapter-check.enable = true;
              };
            };
          };
        };
      }
      {
        flake.modules.user.adapter-check = {config, ...}: {
          config = lib.mkIf config.local.features.adapter-check.enable {
            home.sessionVariables.ADAPTER_EXTRA = "included";
          };
        };
        configurations.nixos.adapter-active.module.local.users.alice.features.adapter-check.enable =
          true;
        configurations.nixos.adapter-active.module.system.stateVersion =
          lib.mkDefault "23.11";
      }
    ];
  };
  outputs = fixture.config.flake;
  active = outputs.nixosConfigurations.adapter-active;
in {
  inherit fixture outputs active;
  embedded = active.config.local.profiles.alice;
  profileWith = homeWith outputs.nixosConfigurations.adapter-defaults "alice";
}

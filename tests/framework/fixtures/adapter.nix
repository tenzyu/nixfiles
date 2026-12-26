{
  flake,
  lib,
}: let
  fixture = flake.debug.extendModules {
    modules = [
      {
        flake.modules.nixos.adapter-check = {config, ...}: {
          config = lib.mkIf config.local.features.adapter-check.enable {
            environment.variables.ADAPTER_SYSTEM = "enabled";
          };
        };
        flake.modules.homeManager.adapter-check = {
          config,
          osConfig,
          ...
        }: {
          config = lib.mkIf config.local.features.adapter-check.enable {
            home.sessionVariables.ADAPTER_HOME = "enabled";
            # A native default applies when the host has no explicit metadata.
            local.user.email = lib.mkDefault "fallback@example.invalid";
            home.sessionVariables.ADAPTER_SCOPE =
              if osConfig == null
              then "standalone"
              else "embedded";
          };
        };
        flake.modules.homeManager.adapter-home-default.local.features.adapter-home-default.enable =
          lib.mkDefault true;
        # Registered Home Manager modules with no host selection.
        flake.modules.homeManager.adapter-unselected-on.local.features.adapter-unselected-on.enable =
          lib.mkDefault true;
        flake.modules.homeManager.adapter-unselected-off.local.features.adapter-unselected-off.enable =
          lib.mkDefault false;
        flake.modules.homeManager.adapter-unselected-empty = {};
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
            home-manager.users.alice.home.sessionVariables.ADAPTER_DIRECT = "direct";
            local.context.flakePath = "/fixture";
            system.stateVersion = "24.05";
            local.users.alice = {
              accountModule = {
                home = "/fixture/alice";
                extraGroups = ["wheel"];
              };
              homeModule = {
                local.user.email = "alice@example.invalid";
                home.stateVersion = "25.11";
              };
              features = {
                adapter-check.enable = lib.mkDefault false;
                adapter-home-default.enable = false;
              };
            };
          };
          adapter-conflict.module = {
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
        };

        configurations.homeManager.adapter-standalone.module = {
          local.features.adapter-check.enable = true;
          home = {
            username = "alice";
            homeDirectory = "/fixture/alice";
            stateVersion = "25.11";
          };
        };
      }
      {
        # A second contribution to the same registered aspect.
        flake.modules.homeManager.adapter-check = {config, ...}: {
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
  embedded = active.config.home-manager.users.alice;
  standaloneWith = module:
    (fixture.extendModules {
      modules = [{configurations.homeManager.adapter-standalone = {inherit module;};}];
    }).config.flake.homeConfigurations.adapter-standalone.config;
}

{
  lib,
  frameworkBase,
  ...
}: let
  featuresLib = import ../../../public/lib/features.nix {inherit lib;};
  usersLib = import ../../../public/lib/users.nix {
    inherit lib;
    features = featuresLib;
  };
  scoped =
    (frameworkBase.extendModules {
      modules = [
        {
          configurations.nixos = {
            laptop = {
              module = {
                system.stateVersion = "26.11";
                local.users = {
                  alice.enable = true;
                  bob.enable = true;
                  disabled.enable = false;
                };
              };
              homeModules = [{home.sessionVariables.HOST_FIXTURE = "laptop";}];
            };
            server.module = {
              system.stateVersion = "26.11";
              local.users.alice.enable = true;
            };
          };
        }
      ];
    }).config.flake.nixosConfigurations;
  selections = host:
    lib.mapAttrs (_: profile: profile.home.sessionVariables.HOST_FIXTURE or null)
    host.config.local.profiles;
in {
  testHostHomeModulesApplyToEnabledUsersOnOneHost = {
    expr = lib.mapAttrs (_: selections) scoped;
    expected = {
      laptop = {
        alice = "laptop";
        bob = "laptop";
      };
      server.alice = null;
    };
  };

  testEnabledUsersExcludesExplicitFalse = {
    expr = usersLib.enabledUsers {
      alice = {enable = false;};
      bob = {enable = true;};
    };
    expected = {
      bob = {enable = true;};
    };
  };

  testEnabledUsersIncludesImplicitEnabled = {
    expr = usersLib.enabledUsers {
      alice = {};
      carol = {enable = true;};
    };
    expected = {
      alice = {};
      carol = {enable = true;};
    };
  };
}

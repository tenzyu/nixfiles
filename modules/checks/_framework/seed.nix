{
  frameworkBase,
  flake,
  lib,
  ...
}: let
  fixture =
    (flake.debug.extendModules {
      modules = [
        {
          configurations.nixos.native-priority.module = {
            local.users.alice = {
              accountModule.home = "/fixture/alice";
              homeModule = {
                home.sessionVariables = {
                  CODEX_HOME = lib.mkForce "/fixture/agent";
                  CARGO_HOME = lib.mkForce "/fixture/native-cargo";
                  ANDROID_USER_HOME = lib.mkForce "/fixture/native-android";
                  GOBIN = "/fixture/go-bin";
                  GOMODCACHE = "/fixture/go-mod";
                  HISTFILE = lib.mkForce "/fixture/history";
                  UNRELATED_SHELL_VAR = "shell-only";
                };
                local.features = {
                  common.enable = true;
                  home-layout.enable = true;
                  android-mic.enable = true;
                };
                xdg.cacheHome = "/fixture/cache";
                xdg.dataHome = "/fixture/data";
              };
            };
            system.stateVersion = lib.mkDefault "24.05";
            environment.variables.NATIVE_MODULE = lib.mkDefault "fallback";
            boot.kernelParams = lib.mkAfter ["deferred-after"];
          };
        }
        {
          configurations.nixos.native-priority.module = {
            config,
            lib,
            ...
          }: {
            system.stateVersion = "25.11";
            environment.variables.NATIVE_MODULE = lib.mkForce config.system.stateVersion;
            boot.kernelParams = lib.mkBefore ["deferred-before"];
          };
        }
      ];
    }).config.flake;
  home = os.config.local.profiles.alice;
  os = fixture.nixosConfigurations.native-priority;
in {
  testNativeConfigurationPrioritiesAndFunctionArguments = {
    expr = {
      state = os.config.system.stateVersion;
      variable = os.config.environment.variables.NATIVE_MODULE;
      ordering = builtins.filter (lib.hasPrefix "deferred-") os.config.boot.kernelParams;
    };
    expected = {
      state = "25.11";
      variable = "25.11";
      ordering = ["deferred-before" "deferred-after"];
    };
  };
  testNativeSessionOverridesAndExportBoundary = {
    expr = {
      inherit (home.systemd.user.sessionVariables) CODEX_HOME BUN_INSTALL_CACHE_DIR DOTNET_CLI_HOME CARGO_HOME ANDROID_USER_HOME GOBIN GOMODCACHE;
      shellHistory = home.systemd.user.sessionVariables ? HISTFILE;
      unrelated = home.systemd.user.sessionVariables ? UNRELATED_SHELL_VAR;
      cargoPath = builtins.elem "/fixture/native-cargo/bin" home.home.sessionPath;
      goPath = builtins.elem "/fixture/go-bin" home.home.sessionPath;
    };
    expected = {
      CODEX_HOME = "/fixture/agent";
      BUN_INSTALL_CACHE_DIR = "/fixture/cache/bun/install";
      DOTNET_CLI_HOME = "/fixture/data/dotnet";
      CARGO_HOME = "/fixture/native-cargo";
      ANDROID_USER_HOME = "/fixture/native-android";
      GOBIN = "/fixture/go-bin";
      GOMODCACHE = "/fixture/go-mod";
      shellHistory = false;
      unrelated = false;
      cargoPath = true;
      goPath = true;
    };
  };
  testNativeSamePriorityConflictIsRejected = {
    expr = let
      resolve = other:
        (frameworkBase.extendModules {
          modules = [
            {
              configurations.nixos.conflict.module = {
                system.stateVersion = lib.mkDefault "26.11";
                environment.variables.PROBE = "a";
              };
            }
            {configurations.nixos.conflict.module.environment.variables.PROBE = other;}
          ];
        }).config.flake.nixosConfigurations.conflict.config;
    in {
      same = (resolve "a").environment.variables.PROBE;
      different = (builtins.tryEval (resolve "b").environment.variables.PROBE).success;
    };
    expected = {
      same = "a";
      different = false;
    };
  };
  testUnknownLocalFieldRejectedByActualTarget = {
    expr = let
      resolve = field:
        (frameworkBase.extendModules {
          modules = [
            {
              configurations.nixos.invalid-local.module = {
                system.stateVersion = lib.mkDefault "26.11";
                local.users.alice.homeModule.local.user.${field} = "alice@example.invalid";
              };
            }
          ];
        }).config.flake.nixosConfigurations.invalid-local.config.local.profiles.alice;
    in {
      email = (resolve "email").local.user.email;
      unknown = (builtins.tryEval (builtins.deepSeq (resolve "unknown").local true)).success;
    };
    expected = {
      email = "alice@example.invalid";
      unknown = false;
    };
  };
}

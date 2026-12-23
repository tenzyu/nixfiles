{
  flake,
  lib,
  ...
}: let
  fixture =
    (flake.debug.extendModules {
      modules = [
        {
          configurations.homeManager.native-priority.module = {
            home = {
              username = "alice";
              homeDirectory = "/fixture/alice";
              stateVersion = "25.11";
              sessionVariables = {
                CARGO_HOME = lib.mkForce "/fixture/native-cargo";
                ANDROID_USER_HOME = lib.mkForce "/fixture/native-android";
                GOBIN = "/fixture/go-bin";
                GOMODCACHE = "/fixture/go-mod";
                HISTFILE = lib.mkForce "/fixture/history";
                UNRELATED_SHELL_VAR = "shell-only";
              };
            };
            local.features = {
              common.enable = true;
              home-layout.enable = true;
              android-mic.enable = true;
            };
            xdg.dataHome = "/fixture/data";
          };
          configurations.nixos.native-priority.module = {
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
  home = fixture.homeConfigurations.native-priority.config;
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
      inherit (home.systemd.user.sessionVariables) CARGO_HOME ANDROID_USER_HOME GOBIN GOMODCACHE;
      shellHistory = home.systemd.user.sessionVariables ? HISTFILE;
      unrelated = home.systemd.user.sessionVariables ? UNRELATED_SHELL_VAR;
      cargoPath = builtins.elem "/fixture/native-cargo/bin" home.home.sessionPath;
      goPath = builtins.elem "/fixture/go-bin" home.home.sessionPath;
    };
    expected = {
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
      bad =
        (flake.debug.extendModules {
          modules = [
            {configurations.nixos.conflict.module.environment.variables.PROBE = "a";}
            {configurations.nixos.conflict.module.environment.variables.PROBE = "b";}
          ];
        }).config.flake.nixosConfigurations.conflict.config;
    in
      (builtins.tryEval bad.environment.variables.PROBE).success;
    expected = false;
  };
  testUnknownLocalFieldRejectedByActualTarget = {
    expr = let
      bad =
        (flake.debug.extendModules {
          modules = [
            {
              configurations.homeManager.invalid-local.module = {
                home = {
                  username = "alice";
                  homeDirectory = "/fixture/alice";
                };
                local.user.unknown = "not silently dropped";
              };
            }
          ];
        }).config.flake.homeConfigurations.invalid-local.config;
    in
      (builtins.tryEval (builtins.deepSeq bad.local true)).success;
    expected = false;
  };
}

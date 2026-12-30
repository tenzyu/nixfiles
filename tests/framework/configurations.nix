{
  flake,
  frameworkBase,
  ...
}: let
  inherit (flake.inputs.nixpkgs) lib;
  inherit (import ./fixtures/adapter.nix {
    inherit flake lib;
    base = frameworkBase;
  }) fixture outputs active embedded;
  conflict = outputs.nixosConfigurations.adapter-conflict.config;
  disabledHost = outputs.nixosConfigurations.adapter-disabled;
  disabled = disabledHost.config;
  standalone = outputs.homeConfigurations.adapter-standalone.config;
  # Replay the winning definitions with their native priority and type.
  # Lower priorities already lost and adding one definition cannot revive them.
  nativeStateVersion = definition: let
    option = active.options.system.stateVersion;
    original = map (d: d // {value = lib.mkOverride option.highestPrio d.value;}) option.definitionsWithLocations;
  in
    (lib.modules.mergeDefinitions option.loc option.type
      (original
        ++ [
          {
            file = "priority-probe";
            value = definition;
          }
        ])).mergedValue;
  crossScopeFailures = config:
    builtins.filter
    (entry:
      !entry.assertion
      && lib.hasPrefix "A Home Manager user enabled feature 'adapter-check'," entry.message)
    config.assertions;
  queryPolicy = config: {
    inherit (config.nixpkgs.config) permittedInsecurePackages;
    allowed = config.nixpkgs.config.allowUnfreePredicate {pname = "adapter-unfree";};
    unrelatedAllowed = config.nixpkgs.config.allowUnfreePredicate {pname = "unrelated";};
  };
  unknownUserFeatures =
    (frameworkBase.extendModules {
      modules = [
        {
          configurations.nixos.adapter-unknown.module.local.users.alice.features.adapter-unregistered.enable = true;
        }
      ];
    }).config.flake.nixosConfigurations.adapter-unknown.config.local.users.alice.features;
  activePolicy = {
    permittedInsecurePackages = ["adapter-insecure-1"];
    allowed = true;
    unrelatedAllowed = false;
  };
in {
  testPublicFeatureOrigins = let
    probe =
      (fixture.extendModules {
        modules = [
          {
            flake.modules.nixos._private-probe = throw "private module imported";
            flake.modules.nixos.origin-probe.environment.variables.NIXFILES_PROBE = "ok";
          }
        ];
      }).config.flake.nixosConfigurations.adapter-active;
  in {
    expr = {
      value = probe.config.environment.variables.NIXFILES_PROBE;
      private = probe.config.local.features ? _private-probe;
      origin = lib.any (lib.hasInfix "flake.modules.nixos.origin-probe") probe.options.environment.variables.files;
    };
    expected = {
      value = "ok";
      private = false;
      origin = true;
    };
  };
  testNativeStateVersionScopes = {
    expr = {
      system = active.config.system.stateVersion;
      home = embedded.home.stateVersion;
      unset = (disabledHost.extendModules {modules = [{system.stateVersion = lib.mkDefault "23.05";}];}).config.system.stateVersion;
    };
    expected = {
      system = "24.05";
      home = "25.11";
      unset = "23.05";
    };
  };

  testSystemStateVersionNativePriorities = {
    expr = {
      default = nativeStateVersion (lib.mkDefault "23.11");
      invalid = (builtins.tryEval (nativeStateVersion (lib.mkForce 2405))).success;
      same = nativeStateVersion "24.05";
      conflict = (builtins.tryEval (nativeStateVersion "23.11")).success;
      force = nativeStateVersion (lib.mkForce "23.11");
    };
    expected = {
      default = "24.05";
      invalid = false;
      same = "24.05";
      conflict = false;
      force = "23.11";
    };
  };

  testUnregisteredUserFeatureIsRejected = {
    expr = {
      known = active.config.home-manager.users.alice.home.sessionVariables.ADAPTER_HOME;
      unknown = (builtins.tryEval (builtins.deepSeq unknownUserFeatures true)).success;
    };
    expected = {
      known = "enabled";
      unknown = false;
    };
  };

  testUserFeatureProjectsAndKeepsDirectOptions = {
    expr = {
      systemFeature = active.config.local.features.adapter-check.enable;
      inherit (active.config.local.users.alice.features.adapter-home-default) enable;
      embeddedDefault = embedded.local.features.adapter-home-default.enable;
      assertions = crossScopeFailures active.config;
      inherit (active.config.environment.variables) ADAPTER_SYSTEM ADAPTER_IMPORT;
      inherit (active.config.home-manager) useGlobalPkgs useUserPackages;
      inherit (active.config.users.users.alice) linger home extraGroups;
      homeDirectory = embedded.home.homeDirectory;
      authorizedKeys = active.config.users.users.alice.openssh.authorizedKeys.keys;
      inherit (embedded.home.sessionVariables) ADAPTER_HOME ADAPTER_EXTRA ADAPTER_DIRECT ADAPTER_SCOPE;
      inherit (embedded.local) user context;
    };
    expected = {
      systemFeature = true;
      enable = false;
      embeddedDefault = false;
      assertions = [];
      ADAPTER_SYSTEM = "enabled";
      ADAPTER_IMPORT = "included";
      useGlobalPkgs = true;
      useUserPackages = true;
      linger = true;
      home = "/fixture/alice";
      homeDirectory = "/fixture/alice";
      extraGroups = ["wheel"];
      authorizedKeys = ["fixture-key"];
      ADAPTER_HOME = "enabled";
      ADAPTER_EXTRA = "included";
      ADAPTER_DIRECT = "direct";
      ADAPTER_SCOPE = "embedded";
      user.email = "alice@example.invalid";
      context = {
        flakePath = "/fixture";
      };
    };
  };

  testEmbeddedHomeTriStateNativeDefaults = {
    expr = {
      unselectedOn = embedded.local.features.adapter-unselected-on.enable;
      unselectedOff = embedded.local.features.adapter-unselected-off.enable;
      unselectedEmpty = embedded.local.features.adapter-unselected-empty.enable;
      explicitFalse = embedded.local.features.adapter-home-default.enable;
      explicitTrue = embedded.local.features.adapter-check.enable;
      selectedNull = active.config.local.users.alice.features.adapter-unselected-on.enable;
      selectedFalse = active.config.local.users.alice.features.adapter-home-default.enable;
    };
    expected = {
      unselectedOn = true;
      unselectedOff = false;
      unselectedEmpty = false;
      explicitFalse = false;
      explicitTrue = true;
      selectedNull = null;
      selectedFalse = false;
    };
  };

  testEmbeddedHomeNativePriorities = {
    expr = let
      selections = priority:
        (active.extendModules {
          modules = [
            {
              home-manager.users.alice.local.features = {
                adapter-home-default.enable = priority true;
                adapter-check.enable = priority false;
              };
            }
          ];
        }).config.home-manager.users.alice.local.features;
      forced = selections lib.mkForce;
      normal = selections lib.id;
    in {
      forceOverExplicitFalse = forced.adapter-home-default.enable;
      forceOverExplicitTrue = forced.adapter-check.enable;
      normalTrueConflictsWithFalse = (builtins.tryEval normal.adapter-home-default.enable).success;
      normalFalseConflictsWithTrue = (builtins.tryEval normal.adapter-check.enable).success;
    };
    expected = {
      forceOverExplicitFalse = true;
      forceOverExplicitTrue = false;
      normalTrueConflictsWithFalse = false;
      normalFalseConflictsWithTrue = false;
    };
  };

  testEmbeddedHomeRespectsNativeUserEvaluation = {
    expr = let
      selected =
        (active.extendModules {
          modules = [
            {
              local.users.alice.features = {
                adapter-home-default.enable = lib.mkForce true;
                adapter-check.enable = lib.mkForce false;
                adapter-unselected-empty.enable = lib.mkDefault true;
                adapter-unselected-on.enable = lib.mkForce false;
              };
            }
          ];
        }).config.home-manager.users.alice.local.features;
      reset =
        (active.extendModules {
          modules = [{local.users.alice.features.adapter-home-default.enable = lib.mkForce null;}];
        }).config.home-manager.users.alice.local.features;
    in {
      forceTrueOverHostFalse = selected.adapter-home-default.enable;
      forceFalseOverHostTrue = selected.adapter-check.enable;
      nativePositiveWithoutHostSelection = selected.adapter-unselected-empty.enable;
      nativeFalseWithoutHostSelectionSuppressesHmDefault = selected.adapter-unselected-on.enable;
      resetSelectionToHomeDefault = reset.adapter-home-default.enable;
    };
    expected = {
      resetSelectionToHomeDefault = true;
      forceTrueOverHostFalse = true;
      forceFalseOverHostTrue = false;
      nativePositiveWithoutHostSelection = true;
      nativeFalseWithoutHostSelectionSuppressesHmDefault = false;
    };
  };

  testNativeForceOverridesHostDefinition = let
    effect = host: host.config.environment.variables.ADAPTER_SYSTEM or null;
  in {
    expr = {
      selected = effect active;
      forcedOff = effect (active.extendModules {
        modules = [{local.users.alice.features.adapter-check.enable = lib.mkForce false;}];
      });
    };
    expected = {
      selected = "enabled";
      forcedOff = null;
    };
  };

  testSystemFalseRejectsUserFeature = {
    expr = {
      enable = conflict.local.features.adapter-check.enable;
      assertions = map (entry: entry.assertion) (crossScopeFailures conflict);
      assertionCheck =
        (builtins.tryEval (
          lib.asserts.checkAssertWarn (crossScopeFailures conflict) [] true
        )).success;
    };
    expected = {
      enable = false;
      assertions = [false];
      assertionCheck = false;
    };
  };

  testManagedUserRenameAndNativePriority = {
    expr = let
      observe = name: let
        h =
          (frameworkBase.extendModules {
            modules = [
              {
                configurations.nixos.managed-user-probe.module.local.users.${name} = {
                  accountModule = {name, ...}: {
                    description = name;
                  };
                  homeModule = {
                    name,
                    lib,
                    ...
                  }: {
                    home.sessionVariables = {
                      MANAGED_NAME = name;
                      MANAGED_VALUE = lib.mkDefault "fallback";
                    };
                  };
                };
              }
              {configurations.nixos.managed-user-probe.module.local.users.${name}.homeModule.home.sessionVariables.MANAGED_VALUE = "selected";}
            ];
          }).config.flake.nixosConfigurations.managed-user-probe.config;
        u = h.users.users.${name};
        hm = h.home-manager.users.${name};
      in {
        inherit (u) group home description;
        inherit (hm.home) username homeDirectory;
        inherit (hm.home.sessionVariables) MANAGED_NAME MANAGED_VALUE;
      };
    in {
      alice = observe "alice";
      bob = observe "bob";
    };
    expected = lib.genAttrs ["alice" "bob"] (name: {
      group = name;
      home = "/home/${name}";
      description = name;
      username = name;
      homeDirectory = "/home/${name}";
      MANAGED_NAME = name;
      MANAGED_VALUE = "selected";
    });
  };

  testDisabledManagedUserRejectsNativeBypass = {
    expr = let
      h =
        (disabledHost.extendModules {
          modules = [{users.users.alice.isNormalUser = true;}];
        }).config;
      assertions = lib.filter (a: !a.assertion && lib.hasPrefix "Disabled managed user 'alice'" a.message) h.assertions;
    in {
      normal = active.config.users.users.alice.home;
      bypass = (builtins.tryEval (lib.asserts.checkAssertWarn assertions [] true)).success;
    };
    expected = {
      normal = "/fixture/alice";
      bypass = false;
    };
  };

  testNativeHomeOverridesAccountDefault = {
    expr = let
      h =
        (frameworkBase.extendModules {
          modules = [{configurations.nixos.account-default-probe.module.local.users.alice = {};}];
        }).config.flake.nixosConfigurations.account-default-probe;
      c = (h.extendModules {modules = [{users.users.alice.home = "/native/alice";}];}).config;
    in {
      account = c.users.users.alice.home;
      home = c.home-manager.users.alice.home.homeDirectory;
    };
    expected = {
      account = "/native/alice";
      home = "/native/alice";
    };
  };

  testDisabledUserDoesNotMaterialize = {
    expr = {
      systemFeature = disabled.local.features.adapter-check.enable;
      account = disabled.users.users ? alice;
      group = disabled.users.groups ? alice;
      home = disabled.home-manager.users ? alice;
      assertions = crossScopeFailures disabled;
    };
    expected = {
      systemFeature = false;
      account = false;
      group = false;
      home = false;
      assertions = [];
    };
  };

  testPackagePolicyAndOverlays = {
    expr = {
      active = queryPolicy active.config;
      standalone = queryPolicy standalone;
      disabled = queryPolicy disabled;
      overlays = lib.filter (name: builtins.hasAttr name active.pkgs) ["llm-agents" "stable" "unstable"];
    };
    expected = {
      active = activePolicy;
      standalone = activePolicy;
      disabled = {
        permittedInsecurePackages = [];
        allowed = false;
        unrelatedAllowed = false;
      };
      overlays = ["llm-agents" "stable"];
    };
  };

  testPackageAdmissionUsesEffectiveHomeFeature = {
    expr = let
      host =
        (frameworkBase.extendModules {
          modules = [
            {
              flake.modules.homeManager.policy-probe.local.features.policy-probe.enable = lib.mkDefault true;
              flake.local.featurePolicies.policy-probe = {
                unfree = ["policy-probe-unfree"];
                permittedInsecure = ["policy-probe-insecure"];
              };
              configurations.nixos.policy-host.module.local.users.alice = {};
            }
          ];
        }).config.flake.nixosConfigurations.policy-host;
      observe = modules: let
        c =
          if modules == []
          then host.config
          else (host.extendModules {inherit modules;}).config;
      in {
        enabled = c.home-manager.users.alice.local.features.policy-probe.enable;
        unfree = c.nixpkgs.config.allowUnfreePredicate {pname = "policy-probe-unfree";};
        insecure = lib.elem "policy-probe-insecure" c.nixpkgs.config.permittedInsecurePackages;
      };
    in {
      defaultOn = observe [];
      selectedOff = observe [{local.users.alice.features.policy-probe.enable = false;}];
      nativeOn = observe [
        {
          local.users.alice.features.policy-probe.enable = false;
          home-manager.users.alice.local.features.policy-probe.enable = lib.mkForce true;
        }
      ];
      nativeOff = observe [
        {
          local.users.alice.features.policy-probe.enable = true;
          home-manager.users.alice.local.features.policy-probe.enable = lib.mkForce false;
        }
      ];
    };
    expected = let
      on = {
        enabled = true;
        unfree = true;
        insecure = true;
      };
      off = {
        enabled = false;
        unfree = false;
        insecure = false;
      };
    in {
      defaultOn = on;
      selectedOff = off;
      nativeOn = on;
      nativeOff = off;
    };
  };

  testPolicyRegistrationUsesNativeOptionBoundary = {
    expr = let
      probe = name: registration: let
        policies =
          (frameworkBase.extendModules {
            modules = [registration {flake.local.featurePolicies.${name}.unfree = ["probe"];}];
          }).config.flake.local.featurePolicies;
      in
        (builtins.tryEval (builtins.deepSeq (builtins.attrNames policies) true)).success;
    in {
      public = probe "registered-policy-probe" {flake.modules.homeManager.registered-policy-probe = {};};
      missing = probe "missing-policy-probe" {};
      private = probe "_private-policy-probe" {flake.modules.homeManager._private-policy-probe = {};};
    };
    expected = {
      public = true;
      missing = false;
      private = false;
    };
  };

  testEmbeddedHomeUsesNativeAccountIdentity = {
    expr = let
      host =
        (active.extendModules {
          modules = [
            {
              users.users.alice.home = lib.mkForce "/native/alice";
              home-manager.users.alice.home.stateVersion = lib.mkForce "24.11";
            }
          ];
        }).config;
      home = host.home-manager.users.alice;
    in {
      accountHome = host.users.users.alice.home;
      inherit (home.home) username homeDirectory stateVersion;
      metadata = home.local.user;
    };
    expected = {
      accountHome = "/native/alice";
      username = "alice";
      homeDirectory = "/native/alice";
      stateVersion = "24.11";
      metadata.email = "alice@example.invalid";
    };
  };

  testStandaloneModuleProvidesNativeDefaults = {
    expr = let
      projected =
        (fixture.extendModules {
          modules = [
            {
              configurations.homeManager.adapter-defaults.module = {
                home = {
                  username = "bob";
                  homeDirectory = "/fixture/bob";
                };
                local.features.adapter-check.enable = true;
              };
            }
          ];
        }).config.flake.homeConfigurations.adapter-defaults.config;
    in {
      inherit (projected.home) username homeDirectory stateVersion;
      scope = projected.home.sessionVariables.ADAPTER_SCOPE;
      metadata = projected.local.user;
    };
    expected = {
      username = "bob";
      homeDirectory = "/fixture/bob";
      stateVersion = "26.11";
      scope = "standalone";
      metadata.email = "fallback@example.invalid";
    };
  };

  testStandaloneHomeOptions = {
    expr = {
      inherit (standalone.home) username homeDirectory stateVersion preferXdgDirectories;
      inherit (standalone.local) user context;
      inherit (standalone.home.sessionVariables) ADAPTER_HOME ADAPTER_EXTRA ADAPTER_SCOPE;
      xdg = standalone.xdg.enable;
      homeManager = standalone.programs.home-manager.enable;
    };
    expected = {
      username = "alice";
      homeDirectory = "/fixture/alice";
      stateVersion = "25.11";
      preferXdgDirectories = true;
      user.email = "fallback@example.invalid";
      context = {
        flakePath = null;
      };
      ADAPTER_HOME = "enabled";
      ADAPTER_EXTRA = "included";
      ADAPTER_SCOPE = "standalone";
      xdg = true;
      homeManager = true;
    };
  };
}

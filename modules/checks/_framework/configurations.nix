{
  lib,
  frameworkBase,
  homeWith,
  ...
}: let
  inherit (import ../../framework/_testing/adapter.nix {
    base = frameworkBase;
    inherit lib homeWith;
  }) fixture outputs active embedded;
  conflict = outputs.nixosConfigurations.adapter-conflict.config;
  disabledHost = outputs.nixosConfigurations.adapter-disabled;
  disabled = disabledHost.config;
  defaults = outputs.nixosConfigurations.adapter-defaults.config;
  profile = defaults.local.profiles.alice;
  mergeStateVersionDefinition = definition: let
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
      && lib.hasInfix "enabled feature 'adapter-check'," entry.message)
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
          configurations.nixos.adapter-unknown.module = {
            system.stateVersion = lib.mkDefault "26.11";
            local.users.alice.features.adapter-unregistered.enable = true;
          };
        }
      ];
    }).config.flake.nixosConfigurations.adapter-unknown.config.local.users.alice.features;
  activePolicy = {
    permittedInsecurePackages = ["adapter-insecure-1"];
    allowed = true;
    unrelatedAllowed = false;
  };
in {
  testConfiguredPackagesFollowMergedProfiles = let
    variant = pkgs: pkgs.hello.overrideAttrs (_: {postInstall = "touch $out/variant";});
    tool = pkgs:
      (variant pkgs).overrideAttrs (old: {
        passthru =
          (old.passthru or {})
          // {
            nixfiles = {
              feature = "fixture";
              key = "tool";
            };
          };
      });
    selection =
      (fixture.extendModules {
        modules = [
          {
            configurations.nixos.adapter-defaults.module.local.profiles = {
              alice = {pkgs, ...}: {
                home.packages = lib.mkForce [
                  ((tool pkgs).overrideAttrs (_: {}))
                  pkgs.zlib.dev
                  (lib.hiPrio (tool pkgs))
                  pkgs.zlib.out
                ];
              };
              bob = {pkgs, ...}: {
                xdg.mime.enable = false;
                home.packages = lib.mkMerge [
                  (lib.mkAfter [pkgs.zlib.dev])
                  (lib.mkBefore [(tool pkgs)])
                ];
              };
            };
            configurations.nixos.adapter-active.module.local.profiles.alice = {pkgs, ...}: {
              home.packages = lib.mkForce [pkgs.hello (variant pkgs)];
            };
          }
        ];
      }).config.flake;
    host = selection.nixosConfigurations.adapter-defaults;
    inherit (host) pkgs;
    inherit (selection.configured.adapter-defaults) alice bob;
    paths = user: map (entry: entry.package.outPath) user.entries;
    ambiguous = selection.configured.adapter-active.alice;
  in {
    expr = {
      forced = paths alice;
      keys = map (entry: entry.key) alice.entries;
      selected = alice.packages."zlib.dev".outPath;
      duplicate = alice.packages."fixture.tool".outPath;
      ordinary = bob.packages.hello.outPath;
      variant = bob.packages."fixture.tool".outPath;
      reordered = map (entry: entry.key) bob.entries;
      ordered = paths bob == map (package: package.outPath) host.config.local.profiles.bob.home.packages;
      complete = alice.validate;
      reorderedValid = bob.validate;
      collision = (builtins.tryEval ambiguous.validate).success;
      ambiguous = (builtins.tryEval ambiguous.packages.hello).success;
      disabled = selection.configured.adapter-disabled ? alice;
    };
    expected = {
      forced = map (package: package.outPath) [(variant pkgs) pkgs.zlib.dev (variant pkgs) pkgs.zlib.out];
      keys = ["fixture.tool" "zlib.dev" "fixture.tool" "zlib"];
      selected = pkgs.zlib.dev.outPath;
      duplicate = (variant pkgs).outPath;
      ordinary = pkgs.hello.outPath;
      variant = (variant pkgs).outPath;
      reordered = ["fixture.tool" "hello" "zlib.dev"];
      ordered = true;
      complete = true;
      reorderedValid = true;
      collision = false;
      ambiguous = false;
      disabled = false;
    };
  };

  testConfiguredDiscoveryLeavesHostsLazy = let
    probe = fixture.extendModules {
      modules = [
        {
          configurations.nixos.unused.module.local.users.alice.homeModule.home.packages =
            throw "unused profile evaluated";
          flake.packages.x86_64-linux.standalone = active.pkgs.hello;
        }
      ];
    };
    flake = probe.config.flake;
  in {
    expr = {
      standalone = flake.packages.x86_64-linux.standalone.outPath;
      users = builtins.attrNames flake.configured.adapter-defaults;
    };
    expected = {
      standalone = active.pkgs.hello.outPath;
      users = ["alice" "bob"];
    };
  };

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
      stateHome = embedded.xdg.stateHome;
      unset = (disabledHost.extendModules {modules = [{system.stateVersion = lib.mkDefault "23.05";}];}).config.system.stateVersion;
    };
    expected = {
      system = "24.05";
      stateHome = "/fixture/state";
      unset = "23.05";
    };
  };

  testSystemStateVersionNativePriorities = {
    expr = {
      default = mergeStateVersionDefinition (lib.mkDefault "23.11");
      invalid = (builtins.tryEval (mergeStateVersionDefinition (lib.mkForce 2405))).success;
      same = mergeStateVersionDefinition "24.05";
      conflict = (builtins.tryEval (mergeStateVersionDefinition "23.11")).success;
      force = mergeStateVersionDefinition (lib.mkForce "23.11");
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
      known = active.config.local.profiles.alice.home.sessionVariables.ADAPTER_HOME;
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
      profilePackage = builtins.elem active.pkgs.hello embedded.home.packages;
      accountPackage = builtins.elem embedded.home.profilePackage active.config.users.users.alice.packages;
      inherit (active.config.users.users.alice) linger home extraGroups;
      homeDirectory = embedded.home.homeDirectory;
      authorizedKeys = active.config.users.users.alice.openssh.authorizedKeys.keys;
      inherit (embedded.home.sessionVariables) ADAPTER_HOME ADAPTER_EXTRA ADAPTER_DIRECT ADAPTER_SCOPE ADAPTER_CONFIGURATION;
      inherit (embedded.local) user context;
    };
    expected = {
      systemFeature = true;
      enable = false;
      embeddedDefault = false;
      assertions = [];
      ADAPTER_SYSTEM = "enabled";
      ADAPTER_IMPORT = "included";
      profilePackage = true;
      accountPackage = true;
      linger = true;
      home = "/fixture/alice";
      homeDirectory = "/fixture/alice";
      extraGroups = ["wheel"];
      authorizedKeys = ["fixture-key"];
      ADAPTER_HOME = "enabled";
      ADAPTER_EXTRA = "included";
      ADAPTER_DIRECT = "direct";
      ADAPTER_SCOPE = "adapter-active";
      ADAPTER_CONFIGURATION = "adapter-active";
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
        (homeWith active "alice" {
          local.features = {
            adapter-home-default.enable = priority true;
            adapter-check.enable = priority false;
          };
        }).local.features;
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
        }).config.local.profiles.alice.local.features;
      reset =
        (active.extendModules {
          modules = [{local.users.alice.features.adapter-home-default.enable = lib.mkForce null;}];
        }).config.local.profiles.alice.local.features;
    in {
      forceTrueOverHostFalse = selected.adapter-home-default.enable;
      forceFalseOverHostTrue = selected.adapter-check.enable;
      nativePositiveWithoutHostSelection = selected.adapter-unselected-empty.enable;
      nativeFalseWithoutHostSelectionSuppressesProfileDefault = selected.adapter-unselected-on.enable;
      resetSelectionToHomeDefault = reset.adapter-home-default.enable;
    };
    expected = {
      resetSelectionToHomeDefault = true;
      forceTrueOverHostFalse = true;
      forceFalseOverHostTrue = false;
      nativePositiveWithoutHostSelection = true;
      nativeFalseWithoutHostSelectionSuppressesProfileDefault = false;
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
                configurations.nixos.managed-user-probe.module = {
                  system.stateVersion = lib.mkDefault "26.11";
                  local.users.${name} = {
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
                };
              }
              {configurations.nixos.managed-user-probe.module.local.users.${name}.homeModule.home.sessionVariables.MANAGED_VALUE = "selected";}
            ];
          }).config.flake.nixosConfigurations.managed-user-probe.config;
        u = h.users.users.${name};
        managed = h.local.profiles.${name};
      in {
        inherit (u) group home description;
        inherit (managed.home) username homeDirectory;
        inherit (managed.home.sessionVariables) MANAGED_NAME MANAGED_VALUE;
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
          modules = [
            {
              configurations.nixos.account-default-probe.module = {
                system.stateVersion = lib.mkDefault "26.11";
                local.users.alice = {};
              };
            }
          ];
        }).config.flake.nixosConfigurations.account-default-probe;
      c = (h.extendModules {modules = [{users.users.alice.home = "/native/alice";}];}).config;
    in {
      account = c.users.users.alice.home;
      home = c.local.profiles.alice.home.homeDirectory;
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
      home = disabled.local.profiles ? alice;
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

  testNativeProfileReconciliationStartsWithManager = let
    unit = "nixfiles-profile-alice-reconcile";
    apply = active.config.systemd.services.nixfiles-profile-alice.serviceConfig.ExecStart;
    reconcile = active.config.systemd.user.services.${unit};
    commands = map (lib.splitString " ") [apply reconcile.serviceConfig.ExecStart];
    manifest = parts: builtins.elemAt parts (builtins.length parts - 2);
  in {
    expr = {
      inherit (reconcile) after wantedBy;
      inherit (reconcile.unitConfig) ConditionUser DefaultDependencies;
      reconcileOnly = lib.hasInfix " --reconcile-only " reconcile.serviceConfig.ExecStart;
      sameManifest = manifest (builtins.elemAt commands 0) == manifest (builtins.elemAt commands 1);
      disabled = disabled.systemd.user.services ? ${unit};
    };
    expected = {
      after = ["default.target"];
      wantedBy = ["default.target"];
      ConditionUser = "alice";
      DefaultDependencies = false;
      reconcileOnly = true;
      sameManifest = true;
      disabled = false;
    };
  };

  testPackagePolicyAndOverlays = {
    expr = {
      active = queryPolicy active.config;
      defaults = queryPolicy defaults;
      disabled = queryPolicy disabled;
      overlays = lib.filter (name: builtins.hasAttr name active.pkgs) ["llm-agents" "stable" "unstable"];
    };
    expected = {
      active = activePolicy;
      defaults = activePolicy;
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
      probes = ["policy-probe" "policy-other"];
      host =
        (frameworkBase.extendModules {
          modules = [
            {
              flake.modules.user = lib.genAttrs probes (name: {
                local.features.${name}.enable = lib.mkDefault true;
              });
              flake.local.featurePolicies = lib.genAttrs probes (name: {
                unfree = ["${name}-unfree"];
                permittedInsecure = ["${name}-insecure"];
              });
              configurations.nixos.policy-host.module = {
                system.stateVersion = lib.mkDefault "26.11";
                local.users.alice.features.policy-other.enable = false;
              };
            }
          ];
        }).config.flake.nixosConfigurations.policy-host;
      native =
        (host.extendModules {
          modules = [
            {
              local.users.alice.features.policy-probe.enable = true;
              local.profiles.alice.local.features = {
                policy-probe.enable = lib.mkForce false;
                policy-other.enable = lib.mkForce true;
              };
            }
          ];
        }).config;
      observe = c: name: {
        enabled = c.local.profiles.alice.local.features.${name}.enable;
        unfree = c.nixpkgs.config.allowUnfreePredicate {pname = "${name}-unfree";};
        insecure = lib.elem "${name}-insecure" c.nixpkgs.config.permittedInsecurePackages;
      };
    in {
      defaultOn = observe host.config "policy-probe";
      selectedOff = observe host.config "policy-other";
      nativeOn = observe native "policy-other";
      nativeOff = observe native "policy-probe";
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
      public = probe "registered-policy-probe" {flake.modules.user.registered-policy-probe = {};};
      missing = probe "missing-policy-probe" {};
      private = probe "_private-policy-probe" {flake.modules.user._private-policy-probe = {};};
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
              local.profiles.alice.xdg.stateHome = lib.mkForce "/native/state";
            }
          ];
        }).config;
      home = host.local.profiles.alice;
    in {
      accountHome = host.users.users.alice.home;
      inherit (home.home) username homeDirectory;
      inherit (home.xdg) stateHome;
      metadata = home.local.user;
    };
    expected = {
      accountHome = "/native/alice";
      username = "alice";
      homeDirectory = "/native/alice";
      stateHome = "/native/state";
      metadata.email = "alice@example.invalid";
    };
  };

  testUserModuleProvidesNativeDefaults = let
    projected = defaults.local.profiles.bob;
  in {
    expr = {
      inherit (projected.home) username homeDirectory;
      inherit (projected.xdg) stateHome;
      scope = projected.home.sessionVariables.ADAPTER_SCOPE;
      metadata = projected.local.user;
    };
    expected = {
      username = "bob";
      homeDirectory = "/fixture/bob";
      stateHome = "/fixture/bob/.local/state";
      scope = "adapter-defaults";
      metadata.email = "fallback@example.invalid";
    };
  };

  testNativeProfileOptions = {
    expr = {
      inherit (profile.home) username homeDirectory;
      inherit (profile.local) user context;
      inherit (profile.home.sessionVariables) ADAPTER_HOME ADAPTER_EXTRA ADAPTER_SCOPE;
      inherit (profile.xdg) configHome dataHome cacheHome stateHome;
    };
    expected = {
      username = "alice";
      homeDirectory = "/fixture/alice";
      user.email = "fallback@example.invalid";
      context.flakePath = null;
      ADAPTER_HOME = "enabled";
      ADAPTER_EXTRA = "included";
      ADAPTER_SCOPE = "adapter-defaults";
      configHome = "/fixture/alice/.config";
      dataHome = "/fixture/alice/.local/share";
      cacheHome = "/fixture/alice/.cache";
      stateHome = "/fixture/alice/.local/state";
    };
  };

  testLocalAiContractTypesAndAssertions = let
    sampleProxy = {
      unitName = "headroom";
      address = "127.0.0.1";
      port = 8787;
      upstreamUrl = "http://127.0.0.1:2455";
      readyFile = "headroom/ready";
      package = active.pkgs.hello;
      probe = "curl";
    };
    withAi = ai: homeWith active "alice" {local.ai = ai;};
    evalOk = value: (builtins.tryEval (builtins.deepSeq value true)).success;
    assertionsOk = ai:
      (builtins.tryEval (
        lib.asserts.checkAssertWarn (withAi ai).assertions [] true
      )).success;
    validHome = withAi {
      capabilities.headroom = true;
      proxies.default = sampleProxy;
      clients.demo = {
        enable = true;
        guidePath = ".demo/AGENTS.md";
      };
    };
  in {
    expr = {
      derivedUrl = validHome.local.ai.proxies.default.url;
      clientProxyUrl = validHome.local.ai.clients.demo.proxy.url;
      validAssertions = assertionsOk {
        capabilities.headroom = true;
        proxies.default = sampleProxy;
        clients.demo = {
          enable = true;
          guidePath = ".demo/AGENTS.md";
        };
      };
      mismatchedUrl =
        evalOk
        (withAi {
          capabilities.headroom = true;
          proxies.default = sampleProxy // {url = "http://127.0.0.1:9999";};
        }).local.ai.proxies.default.url;
      badUpstreamUrl =
        evalOk
        (withAi {
          capabilities.headroom = true;
          proxies.default = sampleProxy // {upstreamUrl = "not-a-url";};
        }).local.ai.proxies.default.upstreamUrl;
      unknownToolSlot =
        evalOk
        (withAi {
          tools.bogus = active.pkgs.hello;
        }).local.ai.tools;
      absoluteGuidePath =
        evalOk
        (withAi {
          clients.demo = {
            enable = true;
            guidePath = "/etc/AGENTS.md";
          };
        }).local.ai.clients.demo.guidePath;
      traversalGuidePath =
        evalOk
        (withAi {
          clients.demo = {
            enable = true;
            guidePath = "../AGENTS.md";
          };
        }).local.ai.clients.demo.guidePath;
      emptyRetrieveHint =
        evalOk
        (withAi {
          clients.demo = {
            enable = true;
            retrieveHint = "";
          };
        }).local.ai.clients.demo.retrieveHint;
      headroomWithoutProxy = assertionsOk {capabilities.headroom = true;};
      rtkWithoutPackage = assertionsOk {capabilities.rtk = true;};
      duplicateProxyPort = assertionsOk {
        capabilities.headroom = true;
        proxies = {
          default = sampleProxy;
          alt =
            sampleProxy
            // {
              unitName = "headroom-alt";
              readyFile = "headroom-alt/ready";
            };
        };
      };
      duplicateGuidePath = assertionsOk {
        clients = {
          a = {
            enable = true;
            guidePath = ".shared/AGENTS.md";
          };
          b = {
            enable = true;
            guidePath = ".shared/AGENTS.md";
          };
        };
      };
    };
    expected = {
      derivedUrl = "http://127.0.0.1:8787";
      clientProxyUrl = "http://127.0.0.1:8787";
      validAssertions = true;
      mismatchedUrl = false;
      badUpstreamUrl = false;
      unknownToolSlot = false;
      absoluteGuidePath = false;
      traversalGuidePath = false;
      emptyRetrieveHint = false;
      headroomWithoutProxy = false;
      rtkWithoutPackage = false;
      duplicateProxyPort = false;
      duplicateGuidePath = false;
    };
  };

  testProfileFileExclusivity = let
    samplePath = active.pkgs.writeText "fixture-file" "hello";
    withFile = entry: homeWith active "alice" {xdg.configFile."probe" = entry;};
    contentOk = entry:
      (builtins.tryEval (builtins.deepSeq (withFile entry).xdg.configFile."probe".content true)).success;
    assertionsOk = entry:
      (builtins.tryEval (
        lib.asserts.checkAssertWarn (withFile entry).assertions [] true
      )).success;
    validText = withFile {text = "hello";};
    validSource = withFile {
      source = samplePath;
      recursive = true;
    };
  in {
    expr = {
      validTextTag = validText.xdg.configFile."probe".content ? text;
      validTextAssertions = assertionsOk {text = "hello";};
      validSourceTag = validSource.xdg.configFile."probe".content ? source;
      validSourceRecursive = validSource.xdg.configFile."probe".content.source.recursive;
      validSourceAssertions = assertionsOk {
        source = samplePath;
        recursive = true;
      };
      disabledEmptyAssertions = assertionsOk {enable = false;};
      textAndSourceContent = contentOk {
        text = "hello";
        source = samplePath;
      };
      textAndSourceAssertions = assertionsOk {
        text = "hello";
        source = samplePath;
      };
      textAndRecursiveContent = contentOk {
        text = "hello";
        recursive = true;
      };
      textAndRecursiveAssertions = assertionsOk {
        text = "hello";
        recursive = true;
      };
      neitherContent = contentOk {};
      neitherAssertions = assertionsOk {};
    };
    expected = {
      validTextTag = true;
      validTextAssertions = true;
      validSourceTag = true;
      validSourceRecursive = true;
      validSourceAssertions = true;
      disabledEmptyAssertions = true;
      textAndSourceContent = false;
      textAndSourceAssertions = false;
      textAndRecursiveContent = false;
      textAndRecursiveAssertions = false;
      neitherContent = false;
      neitherAssertions = false;
    };
  };
}

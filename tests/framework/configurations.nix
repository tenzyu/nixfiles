{flake, ...}: let
  inherit (flake.inputs.nixpkgs) lib;
  fixture = flake.debug.extendModules {
      modules = [
        {
          flake.modules.nixos.adapter-check = {config, ...}: {
            config = lib.mkIf config.local.features.adapter-check.enable {
              environment.variables.ADAPTER_SYSTEM = "enabled";
            };
          };
          flake.modules.homeManager.adapter-check = {config, osConfig, ...}: {
            config = lib.mkIf config.local.features.adapter-check.enable {
              home.sessionVariables.ADAPTER_HOME = "enabled";
              # Standalone seed defaults already win over these target defaults.
              local.user.email = lib.mkDefault "fallback@example.invalid";
              home.sessionVariables.ADAPTER_SCOPE = if osConfig == null then "standalone" else "embedded";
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
            local.features.nh.enable = true;
            local.features.zed-editor.enable = true;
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
            lib.mkForce true;
          configurations.nixos.adapter-active.module.system.stateVersion =
            lib.mkDefault "23.11";
        }
      ];
    };
  outputs = fixture.config.flake;
  active = outputs.nixosConfigurations.adapter-active;
  conflict = outputs.nixosConfigurations.adapter-conflict.config;
  disabledHost = outputs.nixosConfigurations.adapter-disabled;
  disabled = disabledHost.config;
  embedded = active.config.home-manager.users.alice;
  standalone = outputs.homeConfigurations.adapter-standalone.config;
  nativeStateVersion = definition:
    (active.extendModules {
      modules = [{system.stateVersion = definition;}];
    }).config.system.stateVersion;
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
  hostSeeds = flake.debug.config.configurations.nixos;
  unknownUserFeatures =
    (flake.debug.extendModules {
      modules = [
        {
          configurations.nixos.adapter-unknown.module.local.users.alice.features.adapter-unregistered.enable = true;
        }
      ];
    }).config.configurations.nixos.adapter-unknown.module.local.users.alice.features;
  activePolicy = {
    permittedInsecurePackages = ["adapter-insecure-1"];
    allowed = true;
    unrelatedAllowed = false;
  };
in
  {
    testStandaloneWifiAliasHasOneOwner = {
      expr = let
        wifi = enabled: (flake.debug.extendModules {
          modules = [{
            configurations.homeManager.wifi-fixture.module = {
              home = {username = "alice"; homeDirectory = "/fixture/alice";};
              home.stateVersion = "25.11";
              local.features = {zsh.enable = true; iwd.enable = enabled;};
            };
          }];
        }).config.flake.homeConfigurations.wifi-fixture.config.programs.zsh.shellAliases.wifi or null;
      in {selected = wifi true; unspecified = wifi false;};
      expected = {selected = "iwctl"; unspecified = null;};
    };
    testWorkloadAdmissionFollowsEffectiveHomeFeatures = {
      expr = let
        probe = seed: effective: let
          host = (flake.nixosConfigurations.neko7.extendModules {
            modules = [{
              local.users.tenzyu.features.t3code-neko7.enable = lib.mkForce seed;
              home-manager.users.tenzyu.local.features.t3code-neko7.enable = lib.mkForce effective;
            }];
          }).config;
        in lib.hasInfix "/t3-runtime/bin/t3" host.system.preSwitchChecks.neko7-workload-profiles;
      in {
        nativeEnable = probe false true;
        nativeDisable = probe true false;
      };
      expected = {nativeEnable = true; nativeDisable = false;};
    };

    testSystemStateVersionIsNative = {
      expr = {
        native = active.config.system.stateVersion;
        home = embedded.home.stateVersion;
        definitions = map (definition: definition.value)
          active.options.system.stateVersion.definitionsWithLocations;
      };
      expected = {native = "24.05"; home = "25.11"; definitions = ["24.05"];};
    };

    testUnsetSystemStateVersionUsesNixpkgsDefault = {
      expr = {
        inherit (disabled.system) stateVersion;
        priority = disabledHost.options.system.stateVersion.highestPrio;
        absent = conflict.system.stateVersion;
      };
      expected = {
        stateVersion = disabledHost.options.system.stateVersion.default;
        priority = (lib.mkOptionDefault null).priority;
        absent = outputs.nixosConfigurations.adapter-conflict.options.system.stateVersion.default;
      };
    };

    testSystemStateVersionNativePriorities = {
      expr = {
        default = nativeStateVersion (lib.mkDefault "23.11");
        same = nativeStateVersion "24.05";
        conflict = (builtins.tryEval (nativeStateVersion "23.11")).success;
        force = nativeStateVersion (lib.mkForce "23.11");
      };
      expected = {
        default = "24.05";
        same = "24.05";
        conflict = false;
        force = "23.11";
      };
    };

    testNoShadowStateVersionOption = {
      expr = let
        c = (active.extendModules {modules = [{local.context.systemStateVersion = "24.05";}];}).config;
      in {
        native = active.options.system.stateVersion.type.check "24.05";
        rejectsNumber = !(active.options.system.stateVersion.type.check 2405);
        shadow = (builtins.tryEval (builtins.deepSeq c.local.context true)).success;
      };
      expected = {native = true; rejectsNumber = true; shadow = false;};
    };

    testQemuGuestCapabilityIsExplicitRatherThanHiddenInAProfile = {
      expr = {
        hiddenAliases = lib.intersectLists ["proxmox-guest" "qemu-guest-agent"] (lib.attrNames flake.modules.nixos);
        selected = lib.mapAttrs (_: host: host.config.local.features.qemu-guest-profile.enable) flake.nixosConfigurations;
        agentEnabled = flake.nixosConfigurations.neko7.config.services.qemuGuest.enable;
        virtioAvailable = builtins.all
          (name: builtins.elem name flake.nixosConfigurations.neko7.config.boot.initrd.availableKernelModules)
          ["virtio_pci" "virtio_scsi" "virtio_blk" "virtio_net"];
        virtioEarly = builtins.all
          (name: builtins.elem name flake.nixosConfigurations.neko7.config.boot.initrd.kernelModules)
          ["virtio_balloon" "virtio_console"];
      };
      expected = {
        hiddenAliases = [];
        selected = {neko5 = false; neko6 = false; neko7 = true;};
        agentEnabled = true;
        virtioAvailable = true;
        virtioEarly = true;
      };
    };

    testNeko7SerialConsoleIsHostScoped = {
      expr = lib.mapAttrs (_: host:
        builtins.filter
          (param: builtins.elem param ["console=tty0" "console=ttyS0,115200n8"])
          host.config.boot.kernelParams
      ) flake.nixosConfigurations;
      expected = {
        neko5 = [];
        neko6 = [];
        neko7 = ["console=tty0" "console=ttyS0,115200n8"];
      };
    };

    testGameContainersDeclareTheirOwnStateVersion = {
      expr =
        lib.mapAttrs (_: container: container.config.system.stateVersion)
        flake.nixosConfigurations.neko7.config.containers;
      expected = {
        neko7-mc = "26.11";
      };
    };

    testNativeHomeLayoutProjectionPreservesSessionValues = {
      expr = let
        home = flake.nixosConfigurations.neko5.config.home-manager.users.tenzyu;
        vars = home.home.sessionVariables;
        exported = home.systemd.user.sessionVariables;
      in {
        cargo = exported.CARGO_HOME == vars.CARGO_HOME;
        bunCache = exported.BUN_INSTALL_CACHE_DIR == vars.BUN_INSTALL_CACHE_DIR;
        codex = exported.CODEX_HOME == vars.CODEX_HOME;
        dotnet = exported.DOTNET_CLI_HOME == vars.DOTNET_CLI_HOME;
      };
      expected = {
        cargo = true;
        bunCache = true;
        codex = true;
        dotnet = true;
      };
    };

    testNativeHomeActivationWithoutMigration = {
      expr = lib.mapAttrs (_: host: let
        user = host.config.home-manager.users.tenzyu;
        activation = user.home.activation;
        names = map (entry: entry.name) (user.lib.dag.topoSort activation).result;
        relevant = ["checkLinkTargets" "writeBoundary" "linkGeneration"];
      in {
        order = builtins.filter (name: builtins.elem name relevant) names;
        migrationCheck = activation ? checkHomeMigration;
        automaticMigration = activation ? migrateHomeLayout;
        migrationPreSwitch = lib.any (lib.hasPrefix "home-migration") (builtins.attrNames host.config.system.preSwitchChecks);
        backup = host.config.home-manager.backupFileExtension;
      }) flake.nixosConfigurations;
      expected = lib.genAttrs ["neko5" "neko6" "neko7"] (_: {
        order = ["checkLinkTargets" "writeBoundary" "linkGeneration"];
        migrationCheck = false;
        automaticMigration = false;
        migrationPreSwitch = false;
        backup = "hm-backup";
      });
    };

    testNativeHomeRoutes = {
      expr = let
        user = (active.extendModules {
          modules = [{
            local.users.alice.features = {
              common.enable = true;
              home-layout.enable = true;
              firefox.enable = true;
              zsh.enable = true;
              android-mic.enable = true;
            };
            home-manager.users.alice = {
              xdg = {
                configHome = "/fixture/alice/settings";
                dataHome = "/fixture/alice/data";
                stateHome = "/fixture/alice/history";
              };
              home.sessionVariables.GOBIN = "/fixture/alice/go/custom-bin";
              home.sessionVariables.GOMODCACHE = "/fixture/alice/go/custom-mod";
            };
          }];
        }).config.home-manager.users.alice;
        vars = user.home.sessionVariables;
      in {
        inherit (vars) CODEX_HOME CLAUDE_CONFIG_DIR GOPATH ANDROID_USER_HOME;
        firefox = user.programs.firefox.configPath;
        zsh = user.programs.zsh.history.path;
        goBinInPath = builtins.elem vars.GOBIN user.home.sessionPath;
        codexService = user.systemd.user.sessionVariables.CODEX_HOME;
        goService = user.systemd.user.sessionVariables.GOMODCACHE;
      };
      expected = {
        CODEX_HOME = "/fixture/alice/data/codex";
        CLAUDE_CONFIG_DIR = "/fixture/alice/settings/claude";
        GOPATH = "/fixture/alice/data/go";
        ANDROID_USER_HOME = "/fixture/alice/data/android";
        firefox = "/fixture/alice/settings/mozilla/firefox";
        zsh = "/fixture/alice/history/zsh/history";
        goBinInPath = true;
        codexService = "/fixture/alice/data/codex";
        goService = "/fixture/alice/go/custom-mod";
      };
    };

      testNhFlakePathFollowsUserFeature = {
      expr = let
        withNh =
          (active.extendModules {
            modules = [{local.users.alice.features.nh.enable = true;}];
          }).config.home-manager.users.alice;
      in {
        nixToolsEnabled = withNh.local.features.nix-tools.enable;
        withNh = withNh.home.sessionVariables.NH_OS_FLAKE;
        withoutNh = embedded.home.sessionVariables ? NH_OS_FLAKE;
        withoutPath = standalone.home.sessionVariables ? NH_OS_FLAKE;
      };
      expected = {
        nixToolsEnabled = false;
        withNh = "/fixture";
        withoutNh = false;
        withoutPath = false;
      };
    };

    testUserNativeModuleEditorOptions = {
      expr = let
        configuration = flake.debug.options.configurations.nixos.type.getSubOptions ["fixture"];
        localOptions = (configuration.module.type.getSubOptions []).local;
        userOptions = localOptions.users.type.getSubOptions ["alice"];
      in
        {
          account = userOptions.accountModule.type.name;
          home = userOptions.homeModule.type.name;
          shadowContext = userOptions ? context;
        };
      expected = {account = "deferredModule"; home = "deferredModule"; shadowContext = false;};
    };

    testConfiguredHostsAndStandaloneOutput = {
      expr = {
        nixos = builtins.attrNames flake.nixosConfigurations;
        home = builtins.attrNames flake.homeConfigurations;
        standalone = builtins.attrNames outputs.homeConfigurations;
      };
      expected = {
        nixos = ["neko5" "neko6" "neko7"];
        home = [];
        standalone = ["adapter-standalone"];
      };
    };

    testSplitcastCacheIsScopedToEnabledConsumerRoles = {
      expr = lib.mapAttrs (_: host: let
        settings = host.config.nix.settings;
      in {
        urls = builtins.filter (url: lib.hasInfix "/tenzyu/splitcast/releases/download/nix-cache-" url) settings.extra-substituters;
        keys = builtins.filter (key: lib.hasPrefix "splitcast-1:" key) settings.extra-trusted-public-keys;
      }) flake.nixosConfigurations;
      expected = {
        neko5 = {urls = []; keys = [];};
        neko6 = {urls = []; keys = [];};
        neko7 = {
          urls = ["https://github.com/tenzyu/splitcast/releases/download/nix-cache-b6fcf1588fec4c42b0e22df58f3bca53c2f51b6f-45916419238-1"];
          keys = ["splitcast-1:vTbhAaBTWjRfVHQekUUYwSb9GBftwHNgBUhXGk0jGwM="];
        };
      };
    };

    testNeko5MakoOwnsSingleBusProvider = {
      expr = let
        home = flake.nixosConfigurations.neko5.config.home-manager.users.tenzyu;
        makoPackages = builtins.filter
          (package: (package.pname or "") == "mako")
          home.home.packages;
      in {
        enabled = home.services.mako.enable;
        noDuplicateHmDbusInstallation = home.services.mako.package == null
          && lib.all
            (package: (package.pname or "") != "mako")
            home.dbus.packages;
        oneUserProfilePackage = builtins.length makoPackages == 1;
        gamemodeMode = home.services.mako.settings."mode=hyprland-gamemode".invisible == 1;
        gamingCliMode = home.services.mako.settings."mode=hyprland-gaming-cli".invisible == 1;
        otherHostsUnselected = lib.all
          (name:
            !flake.nixosConfigurations.${name}.config.home-manager.users.tenzyu.services.mako.enable)
          ["neko6" "neko7"];
      };
      expected = {
        enabled = true;
        noDuplicateHmDbusInstallation = true;
        oneUserProfilePackage = true;
        gamemodeMode = true;
        gamingCliMode = true;
        otherHostsUnselected = true;
      };
    };

    testNeko5SteamProjectsFromUserSelection = {
      expr = let
        seed = hostSeeds.neko5.module.local;
        os = flake.nixosConfigurations.neko5.config;
      in {
        systemSeed = seed.features.steam.enable;
        userSeed = seed.users.tenzyu.features.steam.enable;
        systemFeature = os.local.features.steam.enable;
        systemProgram = os.programs.steam.enable;
        homeFeature = os.home-manager.users.tenzyu.local.features.steam.enable;
      };
      expected = {
        systemSeed = null;
        userSeed = true;
        systemFeature = true;
        systemProgram = true;
        homeFeature = true;
      };
    };

    testNeko5NsncdDoesNotRestartOnResolverUpdates = {
      expr = let
        os = flake.nixosConfigurations.neko5.config;
        conf = os.environment.etc."resolvconf.conf".text;
        # The last assignment wins when openresolv sources resolvconf.conf.
        restartAssignments = builtins.filter
          (line: lib.hasInfix "libc_restart=" line)
          (lib.splitString "\n" conf);
      in {
        nsncdEnabled = os.services.nscd.enable && os.services.nscd.enableNsncd;
        resolverUpdatesEnabled = os.networking.resolvconf.enable;
        policySelected = os.local.features.nsncd-resolver-lifecycle.enable;
        otherHostsUnselected = lib.all
          (name: !flake.nixosConfigurations.${name}.config.local.features.nsncd-resolver-lifecycle.enable)
          ["neko6" "neko7"];
        libcSubscriberEnabled = !(lib.hasInfix "libc=NO" conf);
        cacheInvalidationIsNoop =
          restartAssignments != []
          && lib.hasSuffix "libc_restart=':'" (lib.last restartAssignments);
      };
      expected = {
        nsncdEnabled = true;
        resolverUpdatesEnabled = true;
        policySelected = true;
        otherHostsUnselected = true;
        libcSubscriberEnabled = true;
        cacheInvalidationIsNoop = true;
      };
    };

    testUnregisteredUserFeatureIsRejected = {
      expr = (builtins.tryEval (builtins.deepSeq unknownUserFeatures true)).success;
      expected = false;
    };

    testSshAccessKeysAreScopedToTheirTargetHost = {
      expr = lib.mapAttrs (_: host:
        builtins.any (key: lib.hasSuffix "neko7-to-neko5" key)
        host.config.users.users.tenzyu.openssh.authorizedKeys.keys
      ) flake.nixosConfigurations;
      expected = {
        neko5 = true;
        neko6 = false;
        neko7 = false;
      };
    };

    testNativeOptionOwnershipAndAccessBoundaries = {
      expr = lib.mapAttrs (_: host: let
        hm = host.config.home-manager.users.tenzyu;
      in {
        zshXdgConfig = hm.xdg.configFile ? "zsh/zshrc.d";
        networkmanagerGroup = builtins.elem "networkmanager" host.config.users.users.tenzyu.extraGroups;
        tabletRules = builtins.any
          (pkg: lib.hasInfix "wacom-browser-udev-rules" (toString pkg))
          host.config.services.udev.packages;
      }) flake.nixosConfigurations;
      expected = {
        neko5 = {
          zshXdgConfig = true;
          networkmanagerGroup = false;
          tabletRules = true;
        };
        neko6 = {
          zshXdgConfig = true;
          networkmanagerGroup = false;
          tabletRules = false;
        };
        neko7 = {
          zshXdgConfig = true;
          networkmanagerGroup = false;
          tabletRules = false;
        };
      };
    };

    testHostZshLoginShells = {
      expr =
        lib.mapAttrs (name: host: {
          seed = hostSeeds.${name}.module.local.users.tenzyu.features.zsh.enable;
          systemFeature = host.config.local.features.zsh.enable;
          systemProgram = host.config.programs.zsh.enable;
          home = host.config.home-manager.users.tenzyu.programs.zsh.enable;
          shell = lib.getName host.config.users.users.tenzyu.shell;
        })
        flake.nixosConfigurations;
      expected = {
        neko5 = {
          seed = true;
          systemFeature = true;
          systemProgram = true;
          home = true;
          shell = "zsh";
        };
        neko6 = {
          seed = null;
          systemFeature = false;
          systemProgram = false;
          home = true;
          shell = "bash-interactive";
        };
        neko7 = {
          seed = true;
          systemFeature = true;
          systemProgram = true;
          home = true;
          shell = "zsh";
        };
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
        selectedNull = fixture.config.configurations.nixos.adapter-active.module.local.users.alice.features.adapter-unselected-on.enable;
        selectedFalse = fixture.config.configurations.nixos.adapter-active.module.local.users.alice.features.adapter-home-default.enable;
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
        withModule = module:
          (active.extendModules {modules = [module];}).config.home-manager.users.alice.local.features;
      in {
        forceOverExplicitFalse =
          (withModule {home-manager.users.alice.local.features.adapter-home-default.enable = lib.mkForce true;})
          .adapter-home-default.enable;
        forceOverExplicitTrue =
          (withModule {home-manager.users.alice.local.features.adapter-check.enable = lib.mkForce false;})
          .adapter-check.enable;
        normalTrueConflictsWithFalse =
          (builtins.tryEval (
            (withModule {home-manager.users.alice.local.features.adapter-home-default.enable = true;})
            .adapter-home-default.enable
          )).success;
        normalFalseConflictsWithTrue =
          (builtins.tryEval (
            (withModule {home-manager.users.alice.local.features.adapter-check.enable = false;})
            .adapter-check.enable
          )).success;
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
        withModule = module:
          (active.extendModules {modules = [module];}).config.home-manager.users.alice.local.features;
      in {
        forceTrueOverSeedFalse =
          (withModule {local.users.alice.features.adapter-home-default.enable = lib.mkForce true;})
          .adapter-home-default.enable;
        forceFalseOverSeedTrue =
          (withModule {local.users.alice.features.adapter-check.enable = lib.mkForce false;})
          .adapter-check.enable;
        nativePositiveWithoutHostSelection =
          (withModule {local.users.alice.features.adapter-unselected-empty.enable = lib.mkDefault true;})
          .adapter-unselected-empty.enable;
        nativeFalseWithoutHostSelectionSuppressesHmDefault =
          (withModule {local.users.alice.features.adapter-unselected-on.enable = lib.mkForce false;})
          .adapter-unselected-on.enable;
        resetSelectionToHomeDefault =
          (withModule {local.users.alice.features.adapter-home-default.enable = lib.mkForce null;})
          .adapter-home-default.enable;
      };
      expected = {
        resetSelectionToHomeDefault = true;
        forceTrueOverSeedFalse = true;
        forceFalseOverSeedTrue = false;
        nativePositiveWithoutHostSelection = true;
        nativeFalseWithoutHostSelectionSuppressesHmDefault = false;
      };
    };

    testNeko5SteamDependencyRemainsSoftDefault = {
      expr = let
        host = flake.nixosConfigurations.neko5;
        off = (host.extendModules {
          modules = [{local.features.gaming-core.enable = false;}];
        }).config;
      in {
        system = host.config.local.features.gaming-core.enable;
        home = host.config.home-manager.users.tenzyu.local.features.gaming-core.enable;
        hostSystemChoice = hostSeeds.neko5.module.local.features.gaming-core.enable;
        hostHomeChoice = hostSeeds.neko5.module.local.users.tenzyu.features.gaming-core.enable;
        explicitSystemOff = off.local.features.gaming-core.enable;
      };
      expected = {
        system = true;
        home = true;
        hostSystemChoice = null;
        hostHomeChoice = null;
        explicitSystemOff = false;
      };
    };

    testSopsUsesProvisionedAgeIdentityOnNeko5AndNeko7 = {
      expr = lib.genAttrs ["neko5" "neko7"] (host: let
        inherit (flake.nixosConfigurations.${host}) config;
      in {
        enabled = config.local.features.sops-nix.enable;
        inherit (config.sops.age) keyFile generateKey sshKeyPaths;
        gnupgSshKeyPaths = config.sops.gnupg.sshKeyPaths;
      });
      expected = lib.genAttrs ["neko5" "neko7"] (_: {
        enabled = true;
        keyFile = "/var/lib/sops-nix/key.txt";
        generateKey = false;
        sshKeyPaths = [];
        gnupgSshKeyPaths = [];
      });
    };

    testWaybarDoesNotAdvertiseDisabledProviders = {
      expr = let
        hm = (flake.nixosConfigurations.neko5.extendModules {
          modules = [{home-manager.users.tenzyu.local.features.waybar.enable = lib.mkForce true;}];
        }).config.home-manager.users.tenzyu;
        bar = lib.head hm.programs.waybar.settings;
      in {
        workspaces = bar.modules-left;
        hasWorkspaceConfig = bar ? "hyprland/workspaces";
        hasLock = lib.elem "custom/lock" bar.modules-right;
        hasPower = lib.elem "custom/power" bar.modules-right;
        backlight = bar.backlight.device;
      };
      expected = {
        workspaces = [];
        hasWorkspaceConfig = false;
        hasLock = false;
        hasPower = true;
        backlight = "intel_backlight";
      };
    };

    testMinecraftCanonicalDataAndProtection = {
      expr = let
        host = flake.nixosConfigurations.neko7.config;
        guest = host.containers.neko7-mc.config;
      in {
        data = guest.services.minecraft-servers.dataDir;
        protectHome = guest.systemd.services.minecraft-server-survival.serviceConfig.ProtectHome;
      };
      expected = {data = "/srv/minecraft"; protectHome = true;};
    };

    testGameServerCapabilitiesAreIndependentlySelected = {
      expr = let
        host = flake.nixosConfigurations.neko7.config;
      in {
        ark = host.local.features.game-ark.enable;
        rust = host.local.features.game-rust.enable;
        minecraft = host.local.features.game-minecraft.enable;
        tools = host.local.features.game-server-tools.enable;
        containerNames = lib.attrNames host.containers;
        minecraftAutoStart = host.containers.neko7-mc.autoStart;
        natEnabled = host.networking.nat.enable;
        externalInterface = host.networking.nat.externalInterface;
        minecraftVethPresent = lib.elem "ve-neko7-mc" host.networking.nat.internalInterfaces;
        disabledVethsAbsent = lib.all (name: !(lib.elem name host.networking.nat.internalInterfaces)) [
          "ve-neko7-ark"
          "ve-neko7-rust"
        ];
      };
      expected = {
        ark = false;
        rust = false;
        minecraft = true;
        tools = true;
        containerNames = ["neko7-mc"];
        minecraftAutoStart = true;
        natEnabled = true;
        externalInterface = "ens18";
        minecraftVethPresent = true;
        disabledVethsAbsent = true;
      };
    };

    testZshWithoutOptionalProgramsDoesNotShadowCommands = {
      expr = let
        hm = (active.extendModules {
          modules = [{home-manager.users.alice.local.features.zsh.enable = true;}];
        }).config.home-manager.users.alice;
        aliases = hm.programs.zsh.shellAliases;
      in lib.filter (name: builtins.hasAttr name aliases) ["lg" "ta" "tn" "tls" "nf" "cd" "yy" "v" "n"];
      expected = [];
    };

    testNativeForceOverridesCompactedSeed = {
      expr =
        (active.extendModules {
          modules = [
            {
              local.users.alice.features.adapter-check.enable = lib.mkForce false;
            }
          ];
        }).config.local.features.adapter-check.enable;
      expected = false;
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
          h = (flake.debug.extendModules {
            modules = [
              {
                configurations.nixos.managed-user-probe.module.local.users.${name} = {
                  accountModule = {name, ...}: {
                    description = name;
                  };
                  homeModule = {name, lib, ...}: {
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
      in {alice = observe "alice"; bob = observe "bob";};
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
        h = (disabledHost.extendModules {
          modules = [{users.users.alice.isNormalUser = true;}];
        }).config;
        assertions = lib.filter (a: !a.assertion && lib.hasPrefix "Disabled managed user 'alice'" a.message) h.assertions;
      in (builtins.tryEval (lib.asserts.checkAssertWarn assertions [] true)).success;
      expected = false;
    };

    testNativeHomeOverridesAccountDefaultWithoutShadowOption = {
      expr = let
        h = (flake.debug.extendModules {
          modules = [{configurations.nixos.account-default-probe.module.local.users.alice = {};}];
        }).config.flake.nixosConfigurations.account-default-probe;
        c = (h.extendModules {modules = [{users.users.alice.home = "/native/alice";}];}).config;
      in {
        account = c.users.users.alice.home;
        home = c.home-manager.users.alice.home.homeDirectory;
      };
      expected = {account = "/native/alice"; home = "/native/alice";};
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
        overlays = lib.filter (name: builtins.hasAttr name active.pkgs) ["llm-agents" "unstable"];
      };
      expected = {
        active = activePolicy;
        standalone = activePolicy;
        disabled = {
          permittedInsecurePackages = [];
          allowed = false;
          unrelatedAllowed = false;
        };
        overlays = ["llm-agents" "unstable"];
      };
    };

    testPackageAdmissionUsesEffectiveHomeFeature = {
      expr = let
        host = (flake.debug.extendModules {
          modules = [{
            flake.modules.homeManager.policy-probe.local.features.policy-probe.enable = lib.mkDefault true;
            flake.local.featurePolicies.policy-probe = {
              unfree = ["policy-probe-unfree"];
              permittedInsecure = ["policy-probe-insecure"];
            };
            configurations.nixos.policy-host.module.local.users.alice = {};
          }];
        }).config.flake.nixosConfigurations.policy-host;
        observe = modules: let
          c = (host.extendModules {inherit modules;}).config;
        in {
          enabled = c.home-manager.users.alice.local.features.policy-probe.enable;
          unfree = c.nixpkgs.config.allowUnfreePredicate {pname = "policy-probe-unfree";};
          insecure = lib.elem "policy-probe-insecure" c.nixpkgs.config.permittedInsecurePackages;
        };
      in {
        defaultOn = observe [];
        selectedOff = observe [{local.users.alice.features.policy-probe.enable = false;}];
        nativeOn = observe [{
          local.users.alice.features.policy-probe.enable = false;
          home-manager.users.alice.local.features.policy-probe.enable = lib.mkForce true;
        }];
        nativeOff = observe [{
          local.users.alice.features.policy-probe.enable = true;
          home-manager.users.alice.local.features.policy-probe.enable = lib.mkForce false;
        }];
      };
      expected = let
        on = {enabled = true; unfree = true; insecure = true;};
        off = {enabled = false; unfree = false; insecure = false;};
      in {defaultOn = on; selectedOff = off; nativeOn = on; nativeOff = off;};
    };

    testPolicyRegistrationUsesNativeOptionBoundary = {
      expr = let
        probe = name: registration: let
          policies = (flake.debug.extendModules {
            modules = [registration {flake.local.featurePolicies.${name}.unfree = ["probe"];}];
          }).config.flake.local.featurePolicies;
        in (builtins.tryEval (builtins.deepSeq (builtins.attrNames policies) true)).success;
      in {
        public = probe "registered-policy-probe" {flake.modules.homeManager.registered-policy-probe = {};};
        missing = probe "missing-policy-probe" {};
        private = probe "_private-policy-probe" {flake.modules.homeManager._private-policy-probe = {};};
      };
      expected = {public = true; missing = false; private = false;};
    };

    testNoIndependentPackageAdmissionList = {
      expr = let
        c = (active.extendModules {
          modules = [{local.nixpkgsPolicy.unfree = ["foreign-package"];}];
        }).config;
      in (builtins.tryEval (c.nixpkgs.config.allowUnfreePredicate {pname = "foreign-package";})).success;
      expected = false;
    };

    # The actual HM integration derives the account identity from native
    # NixOS users. No local.user.{name,homeDirectory,stateVersion} can drift.
    testEmbeddedHomeUsesNativeAccountIdentity = {
      expr = let
        host = (active.extendModules {
          modules = [{
            users.users.alice.home = lib.mkForce "/native/alice";
            home-manager.users.alice.home.stateVersion = lib.mkForce "24.11";
          }];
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

    testStandaloneSeedProvidesNativeDefaults = {
      expr = let
        projected = (fixture.extendModules {
          modules = [{
            configurations.homeManager.adapter-defaults.module = {
              home = {
                username = "bob";
                homeDirectory = "/fixture/bob";
              };
              local.features.adapter-check.enable = true;
            };
          }];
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
        metadata.email = "";
      };
    };

    testEditorUsesActualConfigurationScope = {
      expr = let
        embeddedEditor = (active.extendModules {
          modules = [{
            local.users.alice.features.zed-editor.enable = true;
            users.users.alice.name = lib.mkForce "alice-login";
            networking.hostName = lib.mkForce "physical-host-name";
          }];
        }).config.home-manager.users.alice;
        editorOptions = home: home.programs.zed-editor.userSettings.lsp.nixd.settings.options;
        standaloneOptions = editorOptions standalone;
        embeddedOptions = editorOptions embeddedEditor;
      in {
        standaloneScope = lib.attrNames standaloneOptions;
        standaloneTarget = lib.hasSuffix ''.homeConfigurations."adapter-standalone".options'' standaloneOptions.standalone-home.expr;
        embeddedKey = lib.hasSuffix ''getSubOptions [ "alice" ]'' embeddedOptions.embedded-home-current-user.expr;
        embeddedTarget = lib.hasSuffix ''.nixosConfigurations."adapter-active".options'' embeddedOptions.nixos-current.expr;
        spoof = let
          c = (active.extendModules {modules = [{local.context.nixosConfigurationName = "wrong-output";}];}).config;
        in (builtins.tryEval (builtins.deepSeq c.local.context true)).success;
      };
      expected = {
        standaloneScope = ["flake-parts" "standalone-home"];
        standaloneTarget = true;
        embeddedKey = true;
        embeddedTarget = true;
        spoof = false;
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
        user.email = "";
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

{
  lib,
  flake,
}: let
  neko7 = flake.nixosConfigurations.neko7;
  neko5 = flake.nixosConfigurations.neko5;
  neko6 = flake.nixosConfigurations.neko6;

  summarize = cfg: let
    home = cfg.home-manager.users.tenzyu;
    etc = cfg.environment.etc."codex/config.toml" or null;
  in {
    enabled = cfg.local.features.codex-rtk.enable;
    systemFile = cfg.environment.etc ? "codex/config.toml";
    systemSource = etc.source or null;
    systemText = etc.text or null;
    agents = home.home.file.".codex/AGENTS.md".text or null;
    rtkFile = home.home.file ? ".codex/RTK.md";
    rtkName = home.home.file.".codex/RTK.md".source.name or null;
    rtkConfig = home.xdg.configFile."rtk/config.toml".source.name or null;
    managedHook = home.home.file ? ".codex/hooks.json";
    managedConfig = home.home.file ? ".codex/config.toml";
    codexPackage = lib.any (p: lib.getName p == "codex") home.home.packages;
    rtkPackage = lib.any (p: lib.getName p == "rtk") home.home.packages;
  };

  extend = modules: (neko7.extendModules {inherit modules;}).config;

  splitFixture =
    (flake.debug.extendModules {
      modules = [
        {
          configurations.nixos.codex-rtk-split.module = {
            system.stateVersion = "26.11";
            local.features.codex-rtk.enable = true;
            local.users = {
              codexonly = {
                features = {
                  codex.enable = true;
                  rtk.enable = false;
                };
              };
              rtkonly = {
                features = {
                  codex.enable = false;
                  rtk.enable = true;
                };
              };
            };
          };
        }
      ];
    }).config.flake.nixosConfigurations.codex-rtk-split.config;

  priorityFixture =
    (flake.debug.extendModules {
      modules = [
        {
          configurations.nixos.codex-rtk-priority.module = {
            system.stateVersion = "26.11";
            local.features.codex-rtk.enable = lib.mkDefault false;
            local.users.alice.features = {
              codex.enable = true;
              rtk.enable = true;
            };
          };
        }
        {
          configurations.nixos.codex-rtk-priority.module.local.features.codex-rtk.enable = lib.mkForce true;
        }
      ];
    }).config.flake.nixosConfigurations.codex-rtk-priority.config;

  standaloneFixture =
    (flake.debug.extendModules {
      modules = [
        {
          configurations.homeManager.codex-rtk-standalone.module = {
            home = {
              username = "alice";
              homeDirectory = "/home/alice";
              stateVersion = "26.11";
            };
            local.features = {
              codex.enable = true;
              rtk.enable = true;
            };
          };
        }
      ];
    }).config.flake.homeConfigurations.codex-rtk-standalone.config;

  conflictFixture = extend [
    {environment.etc."codex/config.toml".text = "fixture";}
  ];

  summaryOf = cfg: {
    enabled = cfg.local.features.codex-rtk.enable;
    systemFile = cfg.environment.etc ? "codex/config.toml";
    agents =
      lib.mapAttrs (_: home: home.home.file ? ".codex/AGENTS.md")
      cfg.home-manager.users;
  };
in {
  testNeko7EnablesCodexRtk = {
    expr = let
      observed = summarize neko7.config;
    in {
      inherit (observed) enabled systemFile agents rtkFile rtkName rtkConfig codexPackage rtkPackage;
      systemHasSource = observed.systemSource != null && observed.systemText == null;
      systemName = neko7.config.environment.etc."codex/config.toml".source.name or null;
      noManagedHook = !observed.managedHook;
      noManagedConfig = !observed.managedConfig;
    };
    expected = {
      enabled = true;
      systemFile = true;
      systemHasSource = true;
      systemName = "codex-system.toml";
      agents = "@/home/tenzyu/.codex/RTK.md\n";
      rtkFile = true;
      rtkName = "rtk-codex-instructions";
      rtkConfig = "rtk.toml";
      codexPackage = true;
      rtkPackage = true;
      noManagedHook = true;
      noManagedConfig = true;
    };
  };

  testNeko5AndNeko6StayDisabled = {
    expr = {
      neko5 = summarize neko5.config;
      neko6 = summarize neko6.config;
    };
    expected = {
      neko5 = {
        enabled = false;
        systemFile = false;
        systemSource = null;
        systemText = null;
        agents = null;
        rtkFile = false;
        rtkName = null;
        rtkConfig = null;
        managedHook = false;
        managedConfig = false;
        codexPackage = false;
        rtkPackage = false;
      };
      neko6 = {
        enabled = false;
        systemFile = false;
        systemSource = null;
        systemText = null;
        agents = null;
        rtkFile = false;
        rtkName = null;
        rtkConfig = null;
        managedHook = false;
        managedConfig = false;
        codexPackage = false;
        rtkPackage = false;
      };
    };
  };

  testHostPriorityDisablesIntegration = {
    expr = summarize (extend [{local.features.codex-rtk.enable = lib.mkForce false;}]);
    expected = {
      enabled = false;
      systemFile = false;
      systemSource = null;
      systemText = null;
      agents = null;
      rtkFile = false;
      rtkName = null;
      rtkConfig = "rtk.toml";
      managedHook = false;
      managedConfig = false;
      codexPackage = true;
      rtkPackage = true;
    };
  };

  testNoEligibleUserDisablesIntegration = {
    expr = summarize (extend [
      {
        home-manager.users.tenzyu.local.features.codex.enable = lib.mkForce false;
        home-manager.users.tenzyu.local.features.rtk.enable = lib.mkForce false;
      }
    ]);
    expected = {
      enabled = true;
      systemFile = false;
      systemSource = null;
      systemText = null;
      agents = null;
      rtkFile = false;
      rtkName = null;
      rtkConfig = null;
      managedHook = false;
      managedConfig = false;
      codexPackage = false;
      rtkPackage = false;
    };
  };

  testSplitSelectionIsNotEligible = {
    expr = let
      codexOnly = summarize (extend [
        {home-manager.users.tenzyu.local.features.rtk.enable = lib.mkForce false;}
      ]);
      rtkOnly = summarize (extend [
        {home-manager.users.tenzyu.local.features.codex.enable = lib.mkForce false;}
      ]);
      split = summaryOf splitFixture;
    in {
      codexOnly = {
        inherit (codexOnly) enabled systemFile agents rtkFile codexPackage rtkPackage;
      };
      rtkOnly = {
        inherit (rtkOnly) enabled systemFile agents rtkFile codexPackage rtkPackage;
      };
      split = {
        inherit (split) enabled systemFile;
        codexonly = let
          features = splitFixture.home-manager.users.codexonly.local.features;
        in {
          codex = features.codex.enable;
          rtk = features.rtk.enable;
        };
        rtkonly = let
          features = splitFixture.home-manager.users.rtkonly.local.features;
        in {
          codex = features.codex.enable;
          rtk = features.rtk.enable;
        };
        codexonlyAgents = split.agents.codexonly;
        rtkonlyAgents = split.agents.rtkonly;
      };
    };
    expected = {
      codexOnly = {
        enabled = true;
        systemFile = false;
        agents = null;
        rtkFile = false;
        codexPackage = true;
        rtkPackage = false;
      };
      rtkOnly = {
        enabled = true;
        systemFile = false;
        agents = null;
        rtkFile = false;
        codexPackage = false;
        rtkPackage = true;
      };
      split = {
        enabled = true;
        systemFile = false;
        codexonly = {
          codex = true;
          rtk = false;
        };
        rtkonly = {
          codex = false;
          rtk = true;
        };
        codexonlyAgents = false;
        rtkonlyAgents = false;
      };
    };
  };

  testNativePriorityOverrideWins = {
    expr = {
      enabled = priorityFixture.local.features.codex-rtk.enable;
      systemFile = priorityFixture.environment.etc ? "codex/config.toml";
      agents = priorityFixture.home-manager.users.alice.home.file ? ".codex/AGENTS.md";
      rtkFile = priorityFixture.home-manager.users.alice.home.file ? ".codex/RTK.md";
    };
    expected = {
      enabled = true;
      systemFile = true;
      agents = true;
      rtkFile = true;
    };
  };

  testStandaloneHomeManagerHasNoSystemGrant = {
    expr = {
      codex = standaloneFixture.local.features.codex.enable;
      rtk = standaloneFixture.local.features.rtk.enable;
      agents = standaloneFixture.home.file ? ".codex/AGENTS.md";
      rtkFile = standaloneFixture.home.file ? ".codex/RTK.md";
      rtkConfig = standaloneFixture.xdg.configFile."rtk/config.toml".source.name;
    };
    expected = {
      codex = true;
      rtk = true;
      agents = false;
      rtkFile = false;
      rtkConfig = "rtk.toml";
    };
  };

  testCompetingSystemConfigSurfacesConflict = {
    expr = (builtins.tryEval (builtins.deepSeq conflictFixture.environment.etc."codex/config.toml".source true)).success;
    expected = false;
  };
}

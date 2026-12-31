{
  lib,
  self,
  ...
}: {
  perSystem = {
    computeFixture,
    frameworkBase,
    ...
  }: {
    frameworkSuites.codex-rtk = let
      inherit (computeFixture) user;
      summarize = cfg: let
        home = cfg.home-manager.users.${user};
      in {
        enabled = cfg.local.features.codex-rtk.enable;
        systemFile = cfg.environment.etc ? "codex/config.toml";
        agents = let
          text = home.home.file.".codex/AGENTS.md".text or "";
        in
          lib.hasInfix "rtk bypass" text;
        rtkFile = home.home.file ? ".codex/RTK.md";
        rtkConfig = home.xdg.configFile ? "rtk/config.toml";
        managedHook = home.home.file ? ".codex/hooks.json";
        managedConfig = home.home.file ? ".codex/config.toml";
        codexPackage = lib.any (p: lib.getName p == "codex") home.home.packages;
        rtkPackage = lib.any (p: lib.getName p == "rtk") home.home.packages;
      };

      extend = modules: (probe.extendModules {inherit modules;}).config;
      probe = providers.nixosConfigurations.codex-rtk-probe;
      splitFixture = providers.nixosConfigurations.codex-rtk-split.config;
      priorityFixture = providers.nixosConfigurations.codex-rtk-priority.config;
      standaloneFixture = providers.homeConfigurations.codex-rtk-standalone.config;

      providers =
        (frameworkBase.extendModules {
          modules = [
            {
              flake.modules = {
                homeManager = {inherit (self.modules.homeManager) codex rtk headroom codex-headroom;};
                nixos = {inherit (self.modules.nixos) codex-rtk;};
              };
              configurations.nixos.codex-rtk-probe.module = {
                system.stateVersion = computeFixture.host.config.system.stateVersion;
                local.features.codex-rtk.enable = true;
                local.users.${user}.features = {
                  codex.enable = true;
                  rtk.enable = true;
                  headroom.enable = true;
                  codex-headroom.enable = true;
                };
              };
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
              configurations.nixos.codex-rtk-priority.module = {
                system.stateVersion = "26.11";
                local.features.codex-rtk.enable = lib.mkDefault false;
                home-manager.users.alice.home.sessionVariables.CODEX_HOME = "/home/alice/.local/share/codex";
                local.users.alice.features = {
                  codex.enable = true;
                  rtk.enable = true;
                };
              };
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
            {configurations.nixos.codex-rtk-priority.module.local.features.codex-rtk.enable = lib.mkForce true;}
          ];
        }).config.flake;

      conflictFixture = extend [
        {environment.etc."codex/config.toml".text = "fixture";}
      ];

      guideTools = text:
        lib.filter (tool: lib.hasInfix tool text) [
          "cce-search"
          "graphify-search"
          "diff-blast"
          "headroom_retrieve"
          "rtk bypass"
        ];

      summaryOf = cfg: {
        enabled = cfg.local.features.codex-rtk.enable;
        systemFile = cfg.environment.etc ? "codex/config.toml";
        agents =
          lib.mapAttrs (_: home: home.home.file ? ".codex/AGENTS.md")
          cfg.home-manager.users;
      };
    in {
      testComputeHostEnablesCodexRtk = {
        expr = summarize computeFixture.host.config;
        expected = {
          enabled = true;
          systemFile = true;
          agents = true;
          rtkFile = false;
          rtkConfig = true;
          codexPackage = true;
          rtkPackage = true;
          managedHook = false;
          managedConfig = false;
        };
      };

      testHostPriorityDisablesIntegration = {
        expr = summarize (extend [{local.features.codex-rtk.enable = lib.mkForce false;}]);
        expected = {
          enabled = false;
          systemFile = false;
          agents = false;
          rtkFile = false;
          rtkConfig = true;
          managedHook = false;
          managedConfig = false;
          codexPackage = true;
          rtkPackage = true;
        };
      };

      testNoEligibleUserDisablesIntegration = {
        expr = summarize (extend [
          {
            home-manager.users.${user}.local.features = {
              codex.enable = lib.mkForce false;
              rtk.enable = lib.mkForce false;
            };
          }
        ]);
        expected = {
          enabled = true;
          systemFile = false;
          agents = false;
          rtkFile = false;
          rtkConfig = false;
          managedHook = false;
          managedConfig = false;
          codexPackage = false;
          rtkPackage = false;
        };
      };

      testCodexGuardIsIndependentOfRtk = {
        expr = let
          codexOnly = summarize (extend [
            {home-manager.users.${user}.local.features.rtk.enable = lib.mkForce false;}
          ]);
          rtkOnly = summarize (extend [
            {home-manager.users.${user}.local.features.codex.enable = lib.mkForce false;}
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
            systemFile = true;
            agents = false;
            rtkFile = false;
            codexPackage = true;
            rtkPackage = false;
          };
          rtkOnly = {
            enabled = true;
            systemFile = false;
            agents = false;
            rtkFile = false;
            codexPackage = false;
            rtkPackage = true;
          };
          split = {
            enabled = true;
            systemFile = true;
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
          agents = guideTools priorityFixture.home-manager.users.alice.home.file.".local/share/codex/AGENTS.md".text;
          rtkFile = priorityFixture.home-manager.users.alice.home.file ? ".local/share/codex/RTK.md";
        };
        expected = {
          enabled = true;
          systemFile = true;
          agents = ["rtk bypass"];
          rtkFile = false;
        };
      };

      testStandaloneHomeManagerHasNoSystemGrant = {
        expr = {
          codex = standaloneFixture.local.features.codex.enable;
          rtk = standaloneFixture.local.features.rtk.enable;
          agents = standaloneFixture.home.file ? ".codex/AGENTS.md";
          rtkFile = standaloneFixture.home.file ? ".codex/RTK.md";
          rtkConfig = standaloneFixture.xdg.configFile ? "rtk/config.toml";
        };
        expected = {
          codex = true;
          rtk = true;
          agents = false;
          rtkFile = false;
          rtkConfig = true;
        };
      };

      testGuideCapabilities = let
        guide = enabled:
          import ../../agent-policy/_guide.nix ({
              inherit lib;
              cce = false;
              graphify = false;
              headroom = false;
              rtk = false;
            }
            // enabled);
      in {
        expr = {
          none = guide {};
          cce = guideTools (guide {cce = true;});
          graphify = guideTools (guide {graphify = true;});
          both = guideTools (guide {
            cce = true;
            graphify = true;
          });
          headroom = guideTools (guide {headroom = true;});
        };
        expected = {
          none = "";
          cce = ["cce-search"];
          graphify = ["graphify-search"];
          both = ["cce-search" "graphify-search" "diff-blast"];
          headroom = ["headroom_retrieve"];
        };
      };

      testCompetingSystemConfigSurfacesConflict = {
        expr = (builtins.tryEval (builtins.deepSeq conflictFixture.environment.etc."codex/config.toml".source true)).success;
        expected = false;
      };
    };
  };
}

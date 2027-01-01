{
  lib,
  self,
  ...
}: {
  perSystem = {config, ...}: let
    computeFixture = config.hostFixtures.compute;
    frameworkBase = config.frameworkTesting.frameworkBase;
    adapterFixture = config.frameworkTesting.adapterFixture;
  in {
    frameworkSuites.codex-rtk = let
      inherit (computeFixture) user;
      summarize = cfg: let
        home = cfg.local.profiles.${user};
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
      standaloneFixture = adapterFixture.profileWith {
        local.features = {
          codex.enable = true;
          rtk.enable = true;
        };
      };

      providers =
        (frameworkBase.extendModules {
          modules = [
            {
              flake.modules = {
                user = {inherit (self.modules.user) codex rtk headroom codex-headroom agent-harness code-context-engine graphify;};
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
                local.profiles.alice.home.sessionVariables.CODEX_HOME = "/home/alice/.local/share/codex";
                local.users.alice.features = {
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
          cfg.local.profiles;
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
            local.profiles.${user}.local.features = {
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
            {local.profiles.${user}.local.features.rtk.enable = lib.mkForce false;}
          ]);
          rtkOnly = summarize (extend [
            {local.profiles.${user}.local.features.codex.enable = lib.mkForce false;}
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
              features = splitFixture.local.profiles.codexonly.local.features;
            in {
              codex = features.codex.enable;
              rtk = features.rtk.enable;
            };
            rtkonly = let
              features = splitFixture.local.profiles.rtkonly.local.features;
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
          agents = guideTools priorityFixture.local.profiles.alice.home.file.".local/share/codex/AGENTS.md".text;
          rtkFile = priorityFixture.local.profiles.alice.home.file ? ".local/share/codex/RTK.md";
        };
        expected = {
          enabled = true;
          systemFile = true;
          agents = ["rtk bypass"];
          rtkFile = false;
        };
      };

      testCodexPackageOverrideBeatsAdapter = {
        expr = let
          package = probe.pkgs.writeShellScriptBin "codex" "exit 1";
          profile =
            (extend [
              {local.profiles.${user}.local.codex.package = lib.mkForce package;}
            ]).local.profiles.${
              user
            };
        in
          builtins.elem package profile.home.packages;
        expected = true;
      };

      testStandaloneProfileHasNoSystemGrant = {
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
        guide = harness: capabilities: let
          cfg = extend [
            {
              local.profiles.${user}.local = {
                ai.clients.codex.useRtk = false;
                features.code-context-engine.enable = capabilities.cce or false;
                features.graphify.enable = capabilities.graphify or false;
                features.agent-harness.enable = harness;
                features.codex-headroom.enable = lib.mkForce false;
              };
            }
          ];
          home = cfg.local.profiles.${user};
        in {
          tools = guideTools (home.home.file.".codex/AGENTS.md".text or "");
          blast = lib.count (p: lib.getName p == "diff-blast") home.home.packages;
          guard = home.local.ai.tools.harness != null;
        };
      in {
        expr = {
          headroom =
            guideTools
            (extend [
              {local.profiles.${user}.local.ai.clients.codex.useRtk = false;}
            ]).local.profiles.${
              user
            }.home.file.".codex/AGENTS.md".text;
          combinations = map (harness: {
            none = guide harness {};
            cce = guide harness {cce = true;};
            graphify = guide harness {graphify = true;};
            both = guide harness {
              cce = true;
              graphify = true;
            };
          }) [false true];
        };
        expected = {
          headroom = ["headroom_retrieve"];
          combinations = map (guard: {
            none = {
              inherit guard;
              tools = [];
              blast = 0;
            };
            cce = {
              inherit guard;
              tools = ["cce-search"];
              blast = 0;
            };
            graphify = {
              inherit guard;
              tools = ["graphify-search"];
              blast = 0;
            };
            both = {
              inherit guard;
              tools = ["cce-search" "graphify-search" "diff-blast"];
              blast = 1;
            };
          }) [false true];
        };
      };

      testCompetingSystemConfigSurfacesConflict = {
        expr = (builtins.tryEval (builtins.deepSeq conflictFixture.environment.etc."codex/config.toml".source true)).success;
        expected = false;
      };
    };
  };
}

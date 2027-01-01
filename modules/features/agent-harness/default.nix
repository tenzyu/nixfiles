{
  lib,
  self,
  ...
}: let
  pipeline = import ./_pipeline.nix {inherit lib;};
  guideOf = import ./_guide.nix lib;
in {
  flake.modules.user.agent-harness = {
    config,
    pkgs,
    ...
  }: let
    ai = config.local.ai;
    cfg = config.local.agentHarness;
    clientFiles = lib.concatMapAttrs (_: client: (guideOf ai client).files) ai.clients;
  in {
    options.local.agentHarness = {
      package = lib.mkOption {
        type = lib.types.package;
        readOnly = true;
        default = import ./_launcher.nix {
          inherit pkgs;
          inherit (config.home) homeDirectory;
        };
        description = "Shared launcher for PATH and absolute hook commands.";
      };
      modelsText = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Optional declarative ~/.agents/models.toml content.";
      };
    };

    config = lib.mkIf config.local.features.agent-harness.enable {
      local.ai.capabilities.harness = true;
      local.ai.tools.harness = cfg.package;
      home.packages = [cfg.package];
      home.file =
        clientFiles
        // lib.optionalAttrs (cfg.modelsText != null) {
          ".agents/models.toml".text = cfg.modelsText;
        };
    };
  };

  perSystem = {
    config,
    pkgs,
    system,
    ...
  }: let
    frameworkBase = config.frameworkTesting.frameworkBase;
    adapterProbe =
      (frameworkBase.extendModules {
        modules = [
          {
            flake.modules.user = {
              inherit (self.modules.user) agent-harness code-context-engine graphify rtk headroom;
            };
            configurations.nixos.harness-probe.module = {
              system.stateVersion = "26.11";
              local.users.alice.features = {
                agent-harness.enable = true;
                code-context-engine.enable = true;
                graphify.enable = true;
                rtk.enable = true;
                headroom.enable = true;
              };
              local.profiles.alice = {
                # Prove multi-instance Headroom for a second provider family.
                local.headroom.instances.anthropic-alt = {
                  port = 8789;
                  apiFamily = "anthropic";
                  upstreamUrl = "https://api.anthropic.com";
                };
                # Prove adding a new client takes a thin declarative adapter entry.
                local.ai.clients.mock = {
                  enable = true;
                  guidePath = ".mock-agent/AGENTS.md";
                  retrieveHint = "`headroom_retrieve HASH`";
                  extraGuide = "Keep mock output concise.\n";
                };
              };
            };
          }
        ];
      }).config.flake.nixosConfigurations.harness-probe.config;
    probeHome = adapterProbe.local.profiles.alice;
    mockGuide = probeHome.home.file.".mock-agent/AGENTS.md".text or "";
  in {
    frameworkSuites.agent-harness = {
      testThinClientAdapterGeneratesGuideAndCapabilities = {
        expr = {
          caps = probeHome.local.ai.capabilities;
          hasCce = lib.hasInfix "cce-search" mockGuide;
          hasGraphify = lib.hasInfix "graphify-search" mockGuide;
          hasBlast = lib.all (guide:
            lib.all (example: lib.hasInfix example guide) [
              "`diff-blast`"
              "`diff-blast --staged`"
              "`diff-blast BASE..HEAD`"
              "`diff-blast HEAD~1..HEAD`"
            ]) [mockGuide (guideOf probeHome.local.ai probeHome.local.ai.clients.mock).reviewer];
          hasBypass = lib.hasInfix "rtk bypass" mockGuide;
          hasRetrieve = lib.hasInfix "headroom_retrieve HASH" mockGuide;
          hasExtra = lib.hasInfix "Keep mock output concise." mockGuide;
        };
        expected = {
          caps = {
            cce = true;
            graphify = true;
            harness = true;
            headroom = true;
            rtk = true;
          };
          hasCce = true;
          hasGraphify = true;
          hasBlast = true;
          hasBypass = true;
          hasRetrieve = true;
          hasExtra = true;
        };
      };

      testMultiInstanceHeadroomSeparatesUnitsAndApiFamilies = let
        secondService = probeHome.systemd.user.services.headroom-anthropic-alt.Service;
        secondExec = lib.concatStringsSep " " (lib.toList secondService.ExecStart);
        secondProxy = probeHome.local.ai.proxies.anthropic-alt;
      in {
        expr = {
          hasDefault = probeHome.systemd.user.services ? headroom;
          hasSecond = probeHome.systemd.user.services ? headroom-anthropic-alt;
          hasDefaultProxy = probeHome.local.ai.proxies ? default;
          hasSecondProxy = probeHome.local.ai.proxies ? anthropic-alt;
          secondProxyApiFamily = secondProxy.apiFamily;
          secondProxyUrl = secondProxy.url;
          secondProxyUnitName = secondProxy.unitName;
          secondProxyReadyFile = secondProxy.readyFile;
          secondUsesAnthropicFlag = lib.hasInfix "--anthropic-api-url https://api.anthropic.com" secondExec;
          secondUsesOwnPort = lib.hasInfix "--port 8789" secondExec;
          secondUsesOwnRuntimeDir = secondService.RuntimeDirectory == "headroom-anthropic-alt";
        };
        expected = {
          hasDefault = true;
          hasSecond = true;
          hasDefaultProxy = true;
          hasSecondProxy = true;
          secondProxyApiFamily = "anthropic";
          secondProxyUrl = "http://127.0.0.1:8789";
          secondProxyUnitName = "headroom-anthropic-alt";
          secondProxyReadyFile = "headroom-anthropic-alt/ready";
          secondUsesAnthropicFlag = true;
          secondUsesOwnPort = true;
          secondUsesOwnRuntimeDir = true;
        };
      };
    };

    checks = lib.optionalAttrs (system == "x86_64-linux") {
      agent-harness-core = let
        harness = probeHome.local.agentHarness.package;
      in
        pkgs.runCommand "check-agent-harness-core" {
          nativeBuildInputs = [pkgs.nodejs_24];
          inherit harness;
          inherit (probeHome.home) homeDirectory;
          dispatch = pipeline.dispatcher pkgs null harness;
          fixture = import ./_fixture.nix pkgs;
        } ''
          export HOME="$TMPDIR"
          state="$HOME/.local/state/agent-harness"
          test "$(readlink "$harness/share/agent-harness")" = "$homeDirectory/.local/state/agent-harness/selected/share/agent-harness"
          if "$harness/bin/harness" doctor 2>error; then exit 1; fi
          grep -F "harness release init" error
          if echo '{}' | "$dispatch"; then exit 1; fi
          mkdir -p "$state"
          ln -s "$fixture" "$state/selected"
          echo '{"hook_event_name":"PreToolUse","tool_name":"Read"}' | "$dispatch" | grep -F fixture
          ln -s "$fixture" "$state/manager"
          "$harness/bin/harness" release status | grep -F manager
          node --experimental-strip-types ${./_t3}/test.mjs
          touch "$out"
        '';
    };
  };
}

{
  lib,
  self,
  ...
}: let
  guideOf = import ./_agent/_guide.nix lib;
in {
  perSystem = {config, ...}: let
    frameworkBase = config.frameworkTesting.frameworkBase;
    adapterProbe = names: profile:
      (frameworkBase.extendModules {
        modules = [
          {
            flake.modules.user = lib.getAttrs names self.modules.user;
            configurations.nixos.agent-probe.module = {
              system.stateVersion = "26.11";
              local.users.alice.features = lib.genAttrs names (_: {enable = true;});
              local.profiles.alice = profile;
            };
          }
        ];
      }).config.flake.nixosConfigurations.agent-probe.config.local.profiles.alice;
    tools = ["code-context-engine" "graphify" "rtk" "headroom"];
    mock = {config, ...}: let
      ai = config.local.ai;
    in {
      home.file = (guideOf ai ai.clients.mock).files;
      local.headroom.instances.anthropic-alt = {
        port = 8789;
        apiFamily = "anthropic";
        upstreamUrl = "https://api.anthropic.com";
      };
      local.ai.clients.mock = {
        enable = true;
        guidePath = ".mock-agent/AGENTS.md";
        retrieveHint = "`headroom_retrieve HASH`";
        extraGuide = "Keep mock output concise.\n";
      };
    };
    probeHome = adapterProbe tools mock;
    mockGuide = probeHome.home.file.".mock-agent/AGENTS.md".text or "";
  in {
    frameworkSuites.agent-harness = {
      testThinClientAdapterGeneratesGuideAndCapabilities = {
        expr = {
          caps = probeHome.local.ai.capabilities;
          independentGuide = probeHome.local.ai.tools.harness == null;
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
            harness = false;
            headroom = true;
            rtk = true;
          };
          independentGuide = true;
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
  };
}

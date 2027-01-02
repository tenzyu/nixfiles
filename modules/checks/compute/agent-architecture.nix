{self, ...}: {
  perSystem = {
    config,
    lib,
    pkgs,
    system,
    ...
  }: let
    # Omit unselected modules entirely. Disabled peers can still supply options.
    profile = names:
      (config.frameworkTesting.frameworkBase.extendModules {
        modules = [
          {
            flake.modules.user = lib.getAttrs names self.modules.user;
            configurations.nixos.agent-probe.module = {
              system.stateVersion = "26.11";
              local.users.alice.features = lib.genAttrs names (_: {enable = true;});
            };
          }
        ];
      }).config.flake.nixosConfigurations.agent-probe.config.local.profiles.alice;
    standalone = name: profile [name];
    afterHeadroom = home: lib.elem "headroom.service" home.systemd.user.services.t3code-neko7.Unit.After;
    combined = profile [
      "codex"
      "codex-headroom"
      "antigravity"
      "t3code-neko7"
      "headroom"
      "rtk"
      "code-context-engine"
      "graphify"
    ];
  in {
    frameworkSuites.agent-harness = {
      testT3RuntimeFollowsHarnessSelection = let
        inherit (config.hostFixtures.compute) user;
        disabled = self.debug.extendModules {
          modules = [
            {
              configurations.nixos.neko7.module.local.profiles.${user}.local.features.agent-harness.enable = lib.mkForce false;
            }
          ];
        };
        hasLauncher = runtime: lib.any (p: lib.getName p == "agent-harness-launcher") runtime.paths;
      in {
        expr = {
          enabled = hasLauncher config.packages.neko7-t3-runtime;
          disabled = hasLauncher disabled.config.flake.packages.${system}.neko7-t3-runtime;
        };
        expected = {
          enabled = true;
          disabled = false;
        };
      };

      testProvidersWithoutToolsOrHarness = let
        codex = standalone "codex";
        agy = standalone "antigravity";
        t3 = standalone "t3code-neko7";
      in {
        expr = {
          codexInstalled = lib.elem codex.local.codex.package.drvPath (map (p: p.drvPath) codex.home.packages);
          codexGuide = codex.home.file ? ".codex/AGENTS.md";
          agy = lib.hasSuffix ".drv" agy.local.antigravity.package.drvPath;
          ordering = afterHeadroom t3;
        };
        expected = {
          codexInstalled = true;
          codexGuide = false;
          agy = true;
          ordering = false;
        };
      };

      testToolsWithoutClients = let
        graph = (standalone "graphify").local.ai;
      in {
        expr = {
          headroom = (standalone "headroom").systemd.user.services ? headroom;
          rtk = (standalone "rtk").xdg.configFile ? "rtk/config.toml";
          cce = (standalone "code-context-engine").local.ai.capabilities.cce;
          graphify = graph.capabilities.graphify;
          blast = graph.tools.diffBlast != null;
        };
        expected = {
          headroom = true;
          rtk = true;
          cce = true;
          graphify = true;
          blast = false;
        };
      };

      testClientsWithToolsWithoutHarness = let
        ai = combined.local.ai;
        guide = combined.home.file.".codex/AGENTS.md".text;
      in {
        expr = {
          search = lib.all (tool: lib.hasInfix tool guide) ["cce-search" "graphify-search" "diff-blast"];
          codex = ai.clients.codex.proxy.url == ai.proxies.default.url;
          agy = ai.clients.antigravity.proxy.url == ai.proxies.default.url;
          rewrite = ai.clients.antigravity.rtk != null;
          ordering = afterHeadroom combined;
          guard = ai.tools.harness != null;
        };
        expected = {
          search = true;
          codex = true;
          agy = true;
          rewrite = true;
          ordering = true;
          guard = false;
        };
      };
    };

    relayChecks = lib.optionalAttrs (system == "x86_64-linux") {
      agent-harness-upgrade.host = "neko7";
    };
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      agent-harness-upgrade = let
        pipeline = import ../../features/_agent/_pipeline.nix {inherit lib;};
        home = profile ["codex" "agent-harness"];
        updated = pkgs.writeShellScriptBin "harness" ''
          test "$*" = "guard hook --format codex --only guard" || exit 2
          echo '{"hookSpecificOutput":{"permissionDecision":"deny","permissionDecisionReason":"updated"}}'
        '';
      in
        pkgs.runCommand "check-agent-harness-upgrade" {
          dispatch = pipeline.dispatcher pkgs home.local.ai.clients.codex.rtk home.local.ai.tools.harness;
          fixture = import ../../features/agent-harness/_fixture.nix pkgs;
        } ''
          export HOME="$TMPDIR"
          state="$HOME/.local/state/agent-harness"
          mkdir -p "$state"
          event='{"hook_event_name":"PreToolUse","tool_name":"Read"}'
          ln -s "$fixture" "$state/selected"
          "$dispatch" <<< "$event" | grep -F fixture
          ln -sfnT ${updated} "$state/selected"
          "$dispatch" <<< "$event" | grep -F updated
          touch "$out"
        '';
    };
  };
}

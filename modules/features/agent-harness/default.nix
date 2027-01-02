{
  lib,
  self,
  ...
}: {
  flake.modules.user.agent-harness = {
    config,
    pkgs,
    ...
  }: let
    cfg = config.local.agentHarness;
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
      local.ai.tools.harness = cfg.package;
      home.packages = [cfg.package];
      home.file.".agents/models.toml" = lib.mkIf (cfg.modelsText != null) {
        text = cfg.modelsText;
      };
    };
  };

  perSystem = {
    config,
    pkgs,
    system,
    ...
  }: let
    standalone =
      (config.frameworkTesting.frameworkBase.extendModules {
        modules = [
          {
            flake.modules.user.agent-harness = self.modules.user.agent-harness;
            configurations.nixos.harness-probe.module = {
              system.stateVersion = "26.11";
              local.users.alice.features.agent-harness.enable = true;
            };
          }
        ];
      }).config.flake.nixosConfigurations.harness-probe.config.local.profiles.alice;
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      agent-harness-core = let
        harness = standalone.local.ai.tools.harness;
      in
        pkgs.runCommand "check-agent-harness-core" {
          nativeBuildInputs = [pkgs.nodejs_24];
          inherit harness;
          inherit (standalone.home) homeDirectory;
          fixture = import ./_fixture.nix pkgs;
        } ''
          export HOME="$TMPDIR"
          state="$HOME/.local/state/agent-harness"
          test "$(readlink "$harness/share/agent-harness")" = "$homeDirectory/.local/state/agent-harness/selected/share/agent-harness"
          if "$harness/bin/harness" doctor 2>error; then exit 1; fi
          grep -F "harness release init" error
          if echo '{}' | "$harness/bin/harness" guard hook --format codex --only guard; then exit 1; fi
          mkdir -p "$state"
          ln -s "$fixture" "$state/selected"
          echo '{"hook_event_name":"PreToolUse","tool_name":"Read"}' | "$harness/bin/harness" guard hook --format codex --only guard | grep -F fixture
          ln -s "$fixture" "$state/manager"
          "$harness/bin/harness" release status | grep -F manager
          node --experimental-strip-types ${./_t3}/test.mjs
          touch "$out"
        '';
    };
  };
}

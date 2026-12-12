{inputs, self, ...}: let
  model = "gpt-6.3-astra";
  assets = ../../../assets/agent-runtime;
in {
  perSystem = {system, pkgs, lib, config, ...}: let
    agents = inputs.llm-agents.packages.${system};
  in {
    packages = {
      # No proxy, token extraction, or credential migration. Keep native Codex
      # and the existing CODEX_HOME. Explicit per-thread choices may override
      # the default; the workspace's spending policy is the billing boundary.
      agent-codex =
        assert lib.versionAtLeast agents.codex.version "0.177.1";
        pkgs.writeShellScriptBin "codex" ''
        now=$(${pkgs.coreutils}/bin/date -u +%Y%m%d%H%M)
        # End conservatively at 2027-01-01 00:00 JST.
        if [[ "$now" < "202612311500" ]]; then
          tier=fast
          speed=()
        else
          tier=default
          speed=(-c features.fast_mode=false)
        fi
        exec ${agents.codex}/bin/codex \
          -c 'forced_login_method="chatgpt"' \
          -c 'model_provider="openai"' \
          -c 'model="${model}"' \
          -c 'model_reasoning_effort="medium"' \
          -c "service_tier=\"$tier\"" \
          "''${speed[@]}" "$@"
      '';

      codex-quota = pkgs.writeShellScriptBin "codex-quota" ''
        exec ${pkgs.python3}/bin/python3 ${assets}/quota.py \
          ${config.packages.agent-codex}/bin/codex "$@"
      '';
    };

    checks.agent-runtime = pkgs.runCommand "agent-runtime-contract" {
      nativeBuildInputs = [pkgs.python3 config.packages.agent-codex config.packages.codex-quota agents.rtk];
    } ''
      export HOME="$TMPDIR/home"
      export CODEX_HOME="$HOME/.codex"
      mkdir -p "$CODEX_HOME"
      python3 ${assets}/test_runtime.py
      codex --version | grep -F '${agents.codex.version}'
      rtk --version | grep -F '${agents.rtk.version}'
      codex-quota --help >/dev/null
      touch "$out"
    '';
  };

  # Only neko7 currently selects this feature. Managed requirements are
  # root-owned; user configuration, trusted projects and login state remain
  # mutable and are not replaced. Do not grant additional writable roots.
  flake.modules.nixos.codex-sandbox = {config, lib, pkgs, ...}: let
    hook = pkgs.writeShellScript "codex-rtk-guard" ''
      exec ${pkgs.python3}/bin/python3 ${assets}/rtk_guard.py ${pkgs.llm-agents.rtk}/bin/rtk
    '';
  in {
    config = lib.mkIf config.local.features.codex-sandbox.enable {
      environment.systemPackages = [pkgs.bubblewrap];
      environment.etc."codex/requirements.toml".source = (pkgs.formats.toml {}).generate "codex-requirements.toml" {
        allowed_login_methods = ["chatgpt"];
        allowed_model_providers = ["openai"];
        models.new_thread = {
          inherit model;
          model_reasoning_effort = "medium";
        };
        hooks.PreToolUse = [{
          matcher = "^Bash$";
          hooks = [{
            type = "command";
            command = "${hook}";
            timeout = 10;
          }];
        }];
      };
      environment.etc."codex/config.toml".source = (pkgs.formats.toml {}).generate "codex-defaults.toml" {
        model_reasoning_effort = "medium";
        sandbox_mode = "workspace-write";
        approval_policy = "on-request";
        approvals_reviewer = "auto_review";
        features.ultrafast_mode = false;
        # No MCP subprocess or tool-schema overhead in ordinary turns.
        mcp_servers.nixos = {
          command = "${pkgs.unstable.mcp-nixos}/bin/mcp-nixos";
          enabled = false;
          env.MCP_NIXOS_TRANSPORT = "stdio";
        };
      };
    };
  };

  flake.modules.homeManager.codex = {config, lib, pkgs, ...}: {
    config = lib.mkIf config.local.features.codex.enable {
      home.packages =
        if config.local.features.t3code-neko7.enable
        then [
          self.packages.${pkgs.stdenv.hostPlatform.system}.agent-codex
          self.packages.${pkgs.stdenv.hostPlatform.system}.codex-quota
        ]
        else [pkgs.llm-agents.codex];
    };
  };
}

{lib, ...}: let
  inherit (import ../../features/_agent/_pipeline.nix {inherit lib;}) commandPolicy dispatcher;
  codexDispatcher = pkgs: home: dispatcher pkgs home.local.ai.clients.codex.rtk home.local.ai.tools.harness;
in {
  perSystem = {
    config,
    pkgs,
    system,
    ...
  }: let
    computeFixture = config.hostFixtures.compute;
    host = computeFixture.host;
    home = host.config.local.profiles.${computeFixture.user};
    withoutHarness =
      (host.extendModules {
        modules = [{local.profiles.${computeFixture.user}.local.features.agent-harness.enable = lib.mkForce false;}];
      }).config.local.profiles.${
        computeFixture.user
      };
    withoutRewrite =
      (host.extendModules {
        modules = [{local.profiles.${computeFixture.user}.local.ai.clients.codex.useRtk = false;}];
      }).config.local.profiles.${
        computeFixture.user
      };
    codex = import ../../features/codex/_home.nix lib home;
    systemConfig = host.config.environment.etc."codex/config.toml".source;
    requirements = host.config.environment.etc."codex/requirements.toml".source;
    agentsText = home.home.file."${codex.relative}/AGENTS.md".text;
  in {
    deferredChecks = lib.optionalAttrs (system == "x86_64-linux") {
      codex-rtk.runBy = "on-demand";
      codex-rtk.reason = "Codex system hook VM integration";
      codex-rtk.check = import ../../features/codex/integrations/_codex-rtk-vm.nix {
        inherit pkgs systemConfig requirements agentsText;
        reviewer = home.home.file."${codex.relative}/agents/diff-reviewer.toml".source;
        rtkConfig = home.xdg.configFile."rtk/config.toml".source;
        codex = home.local.codex.package;
        rtk = home.local.ai.tools.rtk;
      };
    };
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      codex-rtk-artifacts =
        pkgs.runCommand "check-codex-rtk-artifacts" {
          harnessRelease = import ../../features/agent-harness/_fixture.nix pkgs;
          nativeBuildInputs = [pkgs.python3 pkgs.gitMinimal];
          inherit systemConfig requirements agentsText;
          policy = commandPolicy pkgs;
          pipeline = codexDispatcher pkgs home;
          noRtk = codexDispatcher pkgs withoutRewrite;
          noHarness = codexDispatcher pkgs withoutHarness;
        } ''
          export HOME="$TMPDIR" XDG_CONFIG_HOME="$TMPDIR/config" XDG_DATA_HOME="$TMPDIR/data"
          if echo '{}' | "$pipeline"; then exit 1; fi
          mkdir -p "$HOME/.local/state/agent-harness"
          ln -s "$harnessRelease" "$HOME/.local/state/agent-harness/selected"
          export XDG_CACHE_HOME="$TMPDIR/cache" XDG_STATE_HOME="$TMPDIR/state" XDG_RUNTIME_DIR="$TMPDIR/run"
          mkdir -m 0700 "$XDG_RUNTIME_DIR"
          python3 - <<'PY'
          import json
          import os
          import runpy
          import subprocess
          import tomllib

          with open(os.environ["systemConfig"], "rb") as handle:
              settings = tomllib.load(handle)
          with open(os.environ["requirements"], "rb") as handle:
              requirements = tomllib.load(handle)
          assert settings["service_tier"] == "default"
          assert settings["include_apps_instructions"] is False
          assert settings["features"]["fast_mode"] is False
          for feature in ("apps", "plugins", "remote_plugin", "plugin_sharing"):
              assert settings["features"][feature] is False, feature
              assert requirements["features"][feature] is False, feature
          groups = settings["hooks"]["PreToolUse"]
          assert len(groups) == 1, groups
          group = groups[0]
          assert "matcher" not in group, group
          assert settings["hooks"]["UserPromptSubmit"] == groups
          assert len(group["hooks"]) == 1, group
          handler = group["hooks"][0]
          assert handler["type"] == "command", handler
          command = handler["command"]
          payload = json.dumps({
              "hook_event_name": "PreToolUse", "tool_name": "Bash",
              "tool_input": {"command": "git status"},
          })
          outsider = subprocess.run(
              [command], input=payload, text=True, capture_output=True,
              env=dict(os.environ, USER=${builtins.toJSON computeFixture.user}, LOGNAME=${builtins.toJSON computeFixture.user}),
          )
          assert (outsider.returncode, outsider.stdout) == (0, ""), outsider
          def decision(cmd):
              return subprocess.run([os.environ["policy"]], input=cmd, text=True, capture_output=True, check=True).stdout

          store = "/nix/store/" + "0" * 32
          assignments = f"hm={store}-source; np={store}-nixpkgs; rg foo $hm $np"
          assert "nix flake archive" in decision(assignments)
          assert "nix shell" in decision(f'G="{store}-git"; D={store}-delta; "$G/bin/git" st')
          assert "nix shell" in decision(f'G="{store}-git" D="{store}-delta" "$G/bin/git" st > out')
          assert not decision(f"echo '{assignments}'")
          assert not decision(f"nix derivation show {store}-git.drv {store}-delta.drv")
          assert not decision('G=$(nix build --no-link --print-out-paths .#git); "$G/bin/git" st')
          assert "Select log lines" in decision('cd $P; cat integration.log; ls integration')
          assert "Select log lines" in decision('cat "$d/doctor.log"; tail -9 "$d/parity.log"')
          assert "Select log lines" in decision('just check docs || cat -- "$d/events.jsonl"')
          assert not decision('cat "$d/doctor.log" | tail -12; git status')
          assert not decision('cat build.log > copy')
          assert not decision('(cat build.log) > copy')
          assert not decision('cat build.log$extension')
          assert not decision('printf "%s" "cat output.log"')
          assert not decision('echo "$(cat output.log)" | head -3')
          checks = runpy.run_path("${../../features/_agent/checks.py}")
          checks["check_guide"](os.environ["agentsText"], "headroom_retrieve")
          PY
          python3 ${../../features/codex/integrations/test-dispatch.py} ${../../features/_agent/checks.py}
          touch "$out"
        '';
    };
  };
}

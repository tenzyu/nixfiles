{lib, ...}: let
  eligible = home:
    (home.local.features.codex.enable or false)
    && (home.local.features.rtk.enable or false);

  commandPolicy = pkgs:
    pkgs.writeShellScript "codex-command-policy" ''
      ${lib.getExe pkgs.shfmt} -ln bash --to-json 2>/dev/null | ${lib.getExe pkgs.jq} -r -f ${./command-policy.jq}
    '';

  dispatcher = pkgs: rtk:
    pkgs.writeShellScript "codex-dispatch" ''
      IFS= read -r -d "" payload || :
      cmd=$(${lib.getExe pkgs.jq} -er '
        select(.hook_event_name == "PreToolUse" and .tool_name == "Bash")
        | .tool_input.command | strings
      ' <<< "$payload" 2>/dev/null) || exit 0
      reason=$(${commandPolicy pkgs} <<< "$cmd") || exit 0
      if [[ $reason == bypass ]]; then
        exit 0
      elif [[ -n $reason ]]; then
        ${lib.getExe pkgs.jq} -n --arg reason "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}'
        exit 0
      fi
      result=$(${pkgs.coreutils}/bin/timeout -k 0.1 1 ${pkgs.python3.interpreter} -I ${./nudge.py} <<< "$payload") || exit 0
      if [[ -n $result ]]; then
        [[ $result == pass ]] || printf '%s\n' "$result"
        exit 0
      fi
      ${lib.optionalString (rtk != null) ''exec ${rtk}/bin/rtk hook codex <<< "$payload"''}
      exit 0
    '';

  guardedHook = pkgs: users:
    pkgs.writeShellScript "codex-rtk-hook" ''
      account="$(${pkgs.coreutils}/bin/id -un 2>/dev/null || true)"
      case "$account" in
        ${lib.concatStringsSep "\n" (lib.mapAttrsToList (name: home: let
          rtk =
            if home.local.features.rtk.enable or false
            then pkgs.llm-agents.rtk
            else null;
        in "${lib.escapeShellArg name}) exec ${dispatcher pkgs rtk} ;;")
        users)}
      esac
      exit 0
    '';

  instructions = pkgs: rtkConfig:
    pkgs.runCommand "rtk-codex-instructions" {
      nativeBuildInputs = [pkgs.llm-agents.rtk];
    } ''
      export HOME="$TMPDIR/home"
      export CODEX_HOME="$TMPDIR/codex"
      export XDG_CONFIG_HOME="$TMPDIR/config"
      export XDG_DATA_HOME="$TMPDIR/data"
      export XDG_CACHE_HOME="$TMPDIR/cache"
      export XDG_STATE_HOME="$TMPDIR/state"
      mkdir -p "$HOME" "$CODEX_HOME" "$XDG_CONFIG_HOME/rtk" "$XDG_DATA_HOME" "$XDG_CACHE_HOME" "$XDG_STATE_HOME"
      ln -s ${rtkConfig} "$XDG_CONFIG_HOME/rtk/config.toml"
      unset CI GITHUB_ACTIONS GITLAB_CI JENKINS_URL BUILDKITE RTK_TELEMETRY_DISABLED
      rtk init -g --codex >/dev/null
      test -s "$CODEX_HOME/RTK.md"
      cp "$CODEX_HOME/RTK.md" "$out"
      cat >> "$out" <<'EOF'

      Let the hook filter normal commands. Narrow output at the source. Wrapping a shell in `rtk proxy` bypasses filtering.
      EOF
    '';
in {
  flake.modules.nixos.codex-rtk = {
    config,
    lib,
    pkgs,
    ...
  }: let
    users = lib.filterAttrs (_: home: home.local.features.codex.enable or false) config.home-manager.users;
    settings.hooks.PreToolUse = [
      {
        matcher = "Bash";
        hooks = [
          {
            type = "command";
            command = "${guardedHook pkgs users}";
          }
        ];
      }
    ];
  in {
    config = lib.mkIf (config.local.features.codex-rtk.enable && users != {}) {
      environment.etc."codex/config.toml".source =
        (pkgs.formats.toml {}).generate "codex-system.toml" settings;
    };
  };

  flake.modules.homeManager.codex = {
    config,
    lib,
    osConfig ? null,
    pkgs,
    ...
  }: let
    codex = import ../_home.nix lib config;
    rtkConfig = config.xdg.configFile."rtk/config.toml".source;
    enabled =
      osConfig
      != null
      && (osConfig.local.features.codex-rtk.enable or false)
      && eligible config;
  in {
    config = lib.mkIf enabled {
      home.file."${codex.relative}/AGENTS.md".text = "@${codex.path}/RTK.md\n";
      home.file."${codex.relative}/RTK.md".source = instructions pkgs rtkConfig;
    };
  };

  perSystem = {
    computeFixture,
    pkgs,
    system,
    ...
  }: let
    host = computeFixture.host;
    home = host.config.home-manager.users.${computeFixture.user};
    codex = import ../_home.nix lib home;
    systemConfig = host.config.environment.etc."codex/config.toml".source;
    rtkMd = home.home.file."${codex.relative}/RTK.md".source;
    agentsText = home.home.file."${codex.relative}/AGENTS.md".text;
  in {
    deferredChecks = lib.optionalAttrs (system == "x86_64-linux") {
      codex-rtk.runBy = "on-demand";
      codex-rtk.reason = "Codex system hook VM integration";
      codex-rtk.check = import ./_codex-rtk-vm.nix {
        inherit pkgs systemConfig rtkMd agentsText;
        reviewer = home.home.file."${codex.relative}/agents/diff-reviewer.toml".source;
        rtkConfig = home.xdg.configFile."rtk/config.toml".source;
        codex = home.programs.codex.package;
        rtk = host.pkgs.llm-agents.rtk;
      };
    };
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      codex-rtk-artifacts =
        pkgs.runCommand "check-codex-rtk-artifacts" {
          nativeBuildInputs = [pkgs.python3];
          inherit systemConfig rtkMd agentsText;
          codexHome = codex.path;
          policy = commandPolicy pkgs;
          pipeline = dispatcher pkgs host.pkgs.llm-agents.rtk;
          noRtk = dispatcher pkgs null;
        } ''
          python3 - <<'PY'
          import json
          import os
          import subprocess
          import tomllib

          with open(os.environ["systemConfig"], "rb") as handle:
              settings = tomllib.load(handle)
          groups = settings["hooks"]["PreToolUse"]
          assert len(groups) == 1, groups
          group = groups[0]
          assert group["matcher"] == "Bash", group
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
          assert os.path.getsize(os.environ["rtkMd"]) > 0
          expected = "@" + os.environ["codexHome"] + "/RTK.md"
          assert expected in os.environ["agentsText"].splitlines()
          PY
          export HOME="$TMPDIR" XDG_CACHE_HOME="$TMPDIR/cache"
          python3 ${./test-dispatch.py}
          touch "$out"
        '';
    };
  };
}

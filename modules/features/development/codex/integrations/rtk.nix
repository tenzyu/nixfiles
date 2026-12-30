{lib, ...}: let
  commandPolicy = pkgs:
    pkgs.writeShellScript "codex-command-policy" ''
      policy() {
        ${lib.getExe pkgs.jq} "$@" -f ${./command-policy.jq}
      }
      inspect() {
        local ast script reason
        ast=$(${lib.getExe pkgs.shfmt} -ln bash --to-json 2>/dev/null) || return 0
        if [[ $ast == *nix-eval-jobs* ]]; then
          while IFS= read -r -d "" script; do
            reason=$(inspect nested <<< "$script")
            if [[ -n $reason ]]; then
              printf '%s\n' "$reason"
              return
            fi
          done < <(policy --raw-output0 --arg mode scripts <<< "$ast")
        fi
        policy -r --arg mode "$1" <<< "$ast"
      }
      inspect top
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
    agentsText = home.home.file."${codex.relative}/AGENTS.md".text;
  in {
    deferredChecks = lib.optionalAttrs (system == "x86_64-linux") {
      codex-rtk.runBy = "on-demand";
      codex-rtk.reason = "Codex system hook VM integration";
      codex-rtk.check = import ./_codex-rtk-vm.nix {
        inherit pkgs systemConfig agentsText;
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
          inherit systemConfig agentsText;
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
          guide = os.environ["agentsText"]
          assert len(guide.splitlines()) == 3 and "RTK.md" not in guide, guide
          for tool in ("cce-search", "graphify-search", "diff-blast", "headroom_retrieve", "rtk bypass"):
              assert tool in guide, tool
          PY
          export HOME="$TMPDIR" XDG_CACHE_HOME="$TMPDIR/cache"
          python3 ${./test-dispatch.py}
          touch "$out"
        '';
    };
  };
}

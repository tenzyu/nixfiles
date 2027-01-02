{lib}: let
  hookScripts = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [./nudge.py ./telemetry.py];
  };

  commandPolicy = pkgs:
    pkgs.writeShellScript "agent-command-policy" ''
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

  dispatcher = pkgs: rtk: harness:
    pkgs.writeShellScript "agent-dispatch" ''
      IFS= read -r -d "" payload || :
      ${lib.optionalString (harness != null) ''
        guard_out=$(${harness}/bin/harness guard hook --format codex --only guard <<< "$payload") || exit 2
        if [[ -n $guard_out ]]; then
          printf '%s\n' "$guard_out"
          exit 0
        fi
        play() {
          ${harness}/bin/harness guard hook --format codex --only play <<< "$payload"
        }
      ''}
      if ! cmd=$(${lib.getExe pkgs.jq} -er '
        select(.hook_event_name == "PreToolUse" and .tool_name == "Bash")
        | .tool_input.command | strings
      ' <<< "$payload" 2>/dev/null); then
        ${
        if harness == null
        then "exit 0"
        else "play"
      }
        exit $?
      fi
      emit_telemetry() {
        local decision="$1" detail="$2"
        ${lib.getExe pkgs.jq} -cn --argjson p "$payload" --arg d "$decision" --arg detail "$detail" \
          '$p + {hook:"dispatch",decision:$d,detail:$detail}' \
          | ${pkgs.coreutils}/bin/timeout -k 0.1 1 ${pkgs.python3.interpreter} -I ${hookScripts}/telemetry.py >/dev/null 2>&1 || true
      }
      reason=$(${commandPolicy pkgs} <<< "$cmd") || exit 0
      if [[ $reason == bypass ]]; then
        emit_telemetry "bypass" ""
        exit 0
      elif [[ -n $reason ]]; then
        emit_telemetry "deny" "$reason"
        ${lib.getExe pkgs.jq} -n --arg reason "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}'
        exit 0
      fi
      ${lib.optionalString (harness != null) ''
        deck_out=$(play) || exit 2
        if [[ -n $deck_out ]]; then
          printf '%s\n' "$deck_out"
          exit 0
        fi
      ''}
      result=$(${pkgs.coreutils}/bin/timeout -k 0.1 1 ${pkgs.python3.interpreter} -I ${hookScripts}/nudge.py <<< "$payload") || exit 0
      if [[ -n $result ]]; then
        if [[ $result == pass ]]; then
          emit_telemetry "pass" ""
        else
          emit_telemetry "nudge" ""
          printf '%s\n' "$result"
        fi
        exit 0
      fi
      ${lib.optionalString (rtk != null) ''
        rewritten=$(${rtk}/bin/rtk hook codex <<< "$payload" 2>/dev/null) || rewritten=""
        if [[ -n $rewritten ]]; then
          emit_telemetry "rewrite" "rtk"
          printf '%s\n' "$rewritten"
          exit 0
        fi
      ''}
      emit_telemetry "pass" ""
      exit 0
    '';
in {
  inherit commandPolicy dispatcher;
  codexDispatcher = pkgs: home: let
    ai = home.local.ai;
  in
    dispatcher pkgs ai.clients.codex.rtk ai.tools.harness;
}

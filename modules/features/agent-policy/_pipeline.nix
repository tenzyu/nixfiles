{lib}: let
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

  dispatcher = pkgs: rtk:
    pkgs.writeShellScript "agent-dispatch" ''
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
in {
  inherit commandPolicy dispatcher;
}

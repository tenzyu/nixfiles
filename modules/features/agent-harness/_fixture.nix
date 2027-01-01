# Protocol peer for adapter tests. Real releases run their own checks at init/update.
pkgs:
pkgs.writeShellScriptBin "harness" ''
  set -eu
  case "$*" in
    "release status") echo manager ;;
    "guard hook --format codex --only guard")
      if ${pkgs.jq}/bin/jq -e '.tool_name == "Read"' >/dev/null; then
        echo '{"hookSpecificOutput":{"permissionDecision":"deny","permissionDecisionReason":"fixture"}}'
      fi ;;
    "guard hook --format codex --only play") ;;
    "guard hook --format antigravity --only guard")
      if ${pkgs.jq}/bin/jq -e '.toolCall.name == "write_file"' >/dev/null; then
        echo '{"decision":"deny","reason":"fixture"}'
      fi ;;
    "guard hook --format antigravity --only all")
      payload=$(cat)
      echo "$payload" >> "$HOME/lifecycle.jsonl"
      ${pkgs.jq}/bin/jq 'select(.hookEventName == "Stop") | {decision:"continue", reason:"fixture"}' <<< "$payload" ;;
    "guard hook --format antigravity --only play")
      if ${pkgs.jq}/bin/jq -e '.lastUserInput == "fixture"' >/dev/null; then
        echo '{"injectSteps":[{"systemMessage":{"systemMessage":"fixture"}}]}'
      fi ;;
    *) exit 2 ;;
  esac
''

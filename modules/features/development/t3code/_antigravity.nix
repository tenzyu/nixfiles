{
  pkgs,
  lib,
  agents,
  capabilities,
  headroom,
}: let
  inherit (import ../agent-policy/_pipeline.nix {inherit lib;}) dispatcher commandPolicy;
  adapter = "${pkgs.python3.interpreter} -I ${./antigravity.py} ${toString headroom.port}";
  hook = {
    matcher = "^run_command$";
    hooks = [
      {
        type = "command";
        command = "${adapter} ${dispatcher pkgs agents.rtk} ${commandPolicy pkgs}";
        timeout = 8;
      }
    ];
  };
  hooks = pkgs.writeText "t3-agy-hooks.json" (builtins.toJSON {
    nixfiles = {
      PreToolUse = [(hook // {matcher = "^(run_command|read_file|exit_plan_mode|mcp_t3-code_task_status|mcp_tool)$";})];
      PostToolUse = lib.optional capabilities.headroom hook;
      PreInvocation = hook.hooks;
    };
  });
  guide = pkgs.writeText "t3-agy-AGENTS.md" (
    import ../agent-policy/_guide.nix {
      inherit lib;
      inherit (capabilities) cce graphify rtk headroom;
      retrieve = "`headroom_retrieve HASH`";
    }
    + ''
      Keep `exit_plan_mode` plans concise (file paths, symbols, exact changes, verify command, `Re-plan if`; never paste full reports, diffs or verbatim multi-delegate prompts into `plan`).
      Skip `task_status` when a `Delegated task ... [completed]:` message already includes the result body; while sibling delegates run, end intermediate wakes without tool calls.
    ''
  );
  agy = pkgs.writeShellScriptBin "agy" ''
    set -eu
    if [[ ''${1-} == acp && -n ''${GEMINI_HOME-} ]]; then
      [[ $GEMINI_HOME == /* && ''${2-} == --gemini-dir && ''${3-} == "$GEMINI_HOME" ]] || exit 1
      umask 077
      config="$GEMINI_HOME/config"
      mkdir -p "$config"
      for name in hooks.json AGENTS.md; do
        file="$config/$name"
        if [[ -e $file || -L $file ]]; then
          [[ -L $file && $(readlink "$file") == /nix/store/*-t3-agy-"$name" ]] || {
            echo "Refusing to replace unmanaged $file" >&2
            exit 1
          }
        fi
      done
      install_link() {
        local file="$config/$1" target="$2"
        if [[ -L $file ]]; then
          ln -sfnT "$target" "$file"
        else
          ln -sT "$target" "$file"
        fi
      }
      install_link hooks.json ${hooks}
      install_link AGENTS.md ${guide}
      set -- "$@" --disable-telemetry
    fi
    exec ${lib.getExe agents.antigravity-cli} "$@"
  '';
in
  pkgs.symlinkJoin {
    name = "t3-antigravity";
    paths =
      [agy]
      ++ lib.optional capabilities.headroom
      (pkgs.writeShellScriptBin "headroom_retrieve" ''exec ${adapter} retrieve "$@"'');
  }

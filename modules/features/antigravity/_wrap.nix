{
  pkgs,
  lib,
  agents,
  ai,
}: let
  inherit (import ../agent-harness/_pipeline.nix {inherit lib;}) commandPolicy dispatcher;
  client = ai.clients.antigravity;
  core = import ../agent-harness/_guide.nix lib ai client;
  endpoint = lib.optionalString (client.proxy != null) client.proxy.url;
  guard = lib.optionalString (ai.tools.harness != null) "${ai.tools.harness}/bin/harness";
  hookDir = pkgs.linkFarm "t3-agy-hook" {
    "antigravity.py" = ./antigravity.py;
    "telemetry.py" = ../agent-harness/telemetry.py;
  };
  adapter = "${pkgs.python3.interpreter} -I ${hookDir}/antigravity.py ${lib.escapeShellArg endpoint}";
  handler = {
    type = "command";
    command = "${adapter} ${dispatcher pkgs client.rtk null} ${commandPolicy pkgs} ${lib.escapeShellArg guard}";
    timeout = 8;
  };
  postTools =
    lib.optional (client.proxy != null) "run_command"
    ++ lib.optionals (ai.tools.harness != null) [".*delegate_task" ".*tool_call" "mcp_tool" "call_mcp_tool"];
  toolHook = matcher: {
    inherit matcher;
    hooks = [handler];
  };
  hooks = pkgs.writeText "t3-agy-hooks.json" (builtins.toJSON {
    nixfiles = {
      PreToolUse = [(toolHook ".*")];
      PostToolUse = lib.optional (postTools != []) (toolHook "^(${lib.concatStringsSep "|" postTools})$");
      PreInvocation = [handler];
      Stop = lib.optional (ai.tools.harness != null) handler;
    };
  });
  guide = pkgs.writeText "t3-agy-AGENTS.md" core.guide;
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
      ++ lib.optional (client.proxy != null)
      (pkgs.writeShellScriptBin "headroom_retrieve" ''exec ${adapter} retrieve "$@"'');
  }

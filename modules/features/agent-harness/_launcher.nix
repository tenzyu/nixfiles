{
  pkgs,
  homeDirectory,
}: let
  init = pkgs.writeShellApplication {
    name = "harness-init";
    runtimeInputs = [pkgs.coreutils pkgs.git pkgs.nix pkgs.util-linux];
    runtimeEnv = {
      hostSystem = pkgs.stdenv.hostPlatform.system;
      managerExpr = "${./_manager.nix}";
    };
    text = builtins.readFile ./init.sh;
  };
  entry = pkgs.writeShellScript "harness" ''
    set -eu
    state="$HOME/.local/state/agent-harness"
    if [[ ''${1-} == release && ''${2-} == init ]]; then
      shift 2
      exec ${init}/bin/harness-init "$@"
    fi
    target=selected
    if [[ ''${1-} == release ]]; then target=manager; fi
    executable="$state/$target/bin/harness"
    if [[ ! -x $executable ]]; then
      echo "Harness $target unavailable. Run harness release init CHECKOUT as this user." >&2
      exit 1
    fi
    exec "$executable" "$@"
  '';
in
  pkgs.runCommand "agent-harness-launcher" {} ''
    mkdir -p "$out/bin" "$out/share"
    touch "$out/launcher"
    cp ${entry} "$out/bin/harness"
    # Doctor inspects the launcher's sibling data without running hooks.
    ln -s ${pkgs.lib.escapeShellArg homeDirectory}/.local/state/agent-harness/selected/share/agent-harness "$out/share/agent-harness"
  ''

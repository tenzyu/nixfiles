{
  lib,
  pkgs,
  ai,
  client,
  reviewer,
  guide,
}: let
  inherit (client) proxy;
  inherit (ai) tools;
  codex = pkgs.llm-agents.codex;
  dependencies =
    lib.optional ai.capabilities.cce pkgs.code-context-engine
    ++ lib.optional ai.capabilities.graphify pkgs.graphify
    ++ builtins.filter (p: p != null) [tools.diffBlast tools.harness client.rtk];
  defaults = pkgs.linkFarm "codex-defaults" {
    "AGENTS.md" = pkgs.writeText "AGENTS.md" guide;
    "agents/diff-reviewer.toml" = reviewer;
  };
  settings = pkgs.writeText "codex-launch.json" (builtins.toJSON {
    inherit defaults;
    command = "${codex}/bin/codex";
    disabledCommand = "${pkgs.coreutils}/bin/false";
    path = lib.makeBinPath dependencies;
    headroom =
      if proxy == null
      then null
      else {
        inherit (proxy) url readyFile probe;
        upstream = "${proxy.upstreamUrl}/backend-api/codex";
        command = lib.getExe proxy.package;
      };
  });
  launcher = pkgs.writeShellScript "codex" ''
    exec ${lib.getExe pkgs.python3} -I ${./_launch.py} ${settings} "$@"
  '';
in
  pkgs.symlinkJoin {
    inherit (codex) name;
    meta = codex.meta // {mainProgram = "codex";};
    paths = [codex];
    postBuild = "ln -sfn ${launcher} $out/bin/codex";
  }

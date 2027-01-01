{inputs, ...}: {
  flake.modules.user.antigravity = {
    config,
    lib,
    pkgs,
    ...
  }: let
    ai = config.local.ai;
  in {
    config.local.ai.clients.antigravity = {
      enable = true;
      retrieveHint = lib.mkDefault "`headroom_retrieve HASH`";
      extraGuide = lib.mkDefault ''
        Keep `exit_plan_mode` plans concise (file paths, symbols, exact changes, verify command, `Re-plan if`; never paste full reports, diffs or verbatim multi-delegate prompts into `plan`).
        Skip `task_status` when a `Delegated task ... [completed]:` message already includes the result body; while sibling delegates run, end intermediate wakes without tool calls.
      '';
    };
    options.local.antigravity.package = lib.mkOption {
      type = lib.types.package;
      default = import ./_wrap.nix {
        inherit pkgs lib ai;
        agents = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system};
      };
      description = "Antigravity CLI for T3 distribution, independent of Home enablement.";
    };
  };
}

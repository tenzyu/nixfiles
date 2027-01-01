{lib, ...}: {
  flake.modules.user.codex = {
    config,
    helpers,
    osConfig,
    pkgs,
    ...
  }: let
    features = config.local.features;
    ai = config.local.ai;
    codex = import ../_home.nix lib config;
    headroom = helpers.featureEnabled "codex-headroom" features && (ai.proxies.default.apiFamily or null) == "openai";
    managedRtk = helpers.featureEnabled "codex-rtk" osConfig.local.features;
    context = import ../../agent-harness/_guide.nix lib ai ai.clients.codex;
  in {
    config = lib.mkIf features.codex.enable {
      local.ai.clients.codex = {
        enable = true;
        guidePath = "${codex.relative}/AGENTS.md";
        headroomAvailable = headroom;
        useHeadroom = lib.mkDefault headroom;
        useRtk = lib.mkDefault managedRtk;
      };
      home.file =
        lib.optionalAttrs (ai.tools.harness == null) context.files
        // {
          "${codex.relative}/agents/diff-reviewer.toml".source =
            (pkgs.formats.toml {}).generate "diff-reviewer.toml" {
              name = "diff-reviewer";
              description = "Independent review of a Git change. Start fresh with the base, target and acceptance criteria only.";
              sandbox_mode = "read-only";
              developer_instructions = context.reviewer;
            };
        };
    };
  };
}

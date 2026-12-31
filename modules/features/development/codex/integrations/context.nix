{lib, ...}: {
  flake.modules.homeManager.codex = {
    config,
    helpers,
    osConfig ? null,
    pkgs,
    ...
  }: let
    features = config.local.features;
    codex = import ../_home.nix lib config;
    cce = helpers.featureEnabled "code-context-engine" features;
    graphify = helpers.featureEnabled "graphify" features;
    headroom = helpers.featureEnabled "codex-headroom" features && config.systemd.user.services ? headroom;
    managedRtk =
      osConfig
      != null
      && helpers.featureEnabled "codex-rtk" osConfig.local.features
      && helpers.featureEnabled "rtk" features;
    blast = cce && graphify;
    guide = import ../../agent-policy/_guide.nix {
      inherit lib cce graphify headroom;
      rtk = managedRtk;
    };
  in {
    config = lib.mkIf features.codex.enable {
      home.packages = lib.optional blast pkgs.diff-blast;
      home.file."${codex.relative}/AGENTS.md" = lib.mkIf (guide != "") {
        text = lib.mkAfter guide;
      };
      home.file."${codex.relative}/agents/diff-reviewer.toml".source =
        (pkgs.formats.toml {}).generate "diff-reviewer.toml" {
          name = "diff-reviewer";
          description = "Independent review of a Git change. Start fresh with the base, target and acceptance criteria only.";
          sandbox_mode = "read-only";
          developer_instructions = ''
            Verify the requested Git endpoints. Start with git diff --stat --find-renames, then inspect individual hunks with --no-ext-diff --no-textconv -U3.
            For a working tree include staged, unstaged and untracked changes. For branch reviews use the merge base.
            ${lib.optionalString blast "Use diff-blast for working changes, --staged for the index or BASE..HEAD for commits. Verify current-checkout hints against both endpoints."}
            Trace changed contracts to callers and tests. Search deleted names at the base. Expand only unresolved risks.
            Report actionable findings by severity with path, line, trigger and effect. State uncovered areas even when no defect is found.
          '';
        };
    };
  };
}

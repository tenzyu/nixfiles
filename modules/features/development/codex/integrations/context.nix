{lib, ...}: {
  flake.modules.homeManager.codex = {
    config,
    osConfig ? null,
    pkgs,
    ...
  }: let
    features = config.local.features;
    codex = import ../_home.nix lib config;
    blast = (features.code-context-engine.enable or false) && (features.graphify.enable or false);
    managedRtk = osConfig != null && (osConfig.local.features.codex-rtk.enable or false) && (features.rtk.enable or false);
    recovery =
      lib.optional (features.codex-headroom.enable or false) "`headroom_retrieve` by hash"
      ++ lib.optional managedRtk "`rtk bypass COMMAND`";
    review =
      lib.optional blast "Review changes with `diff-blast`."
      ++ lib.optional (recovery != []) "Recover missing output with ${lib.concatStringsSep " or " recovery}.";
    guide = lib.concatMapStrings (line: line + "\n") (
      lib.optional (features.code-context-engine.enable or false) ''Find code with `cce-search "question"`.''
      ++ lib.optional (features.graphify.enable or false) "Trace dependencies with `graphify-search NAME`."
      ++ lib.optional (review != []) (lib.concatStringsSep " " review)
    );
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

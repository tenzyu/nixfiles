{lib, ...}: {
  flake.modules.homeManager.codex = {
    config,
    pkgs,
    ...
  }: let
    features = config.local.features;
    codex = import ../_home.nix lib config;
    blast = (features.code-context-engine.enable or false) && (features.graphify.enable or false);
    guide =
      lib.optionalString (features.code-context-engine.enable or false) ''
        Start with `rg` for known names and untracked files. Read the matching definitions and callers in small ranges. Reuse unchanged passages.
        If the location is unclear in a trusted Git checkout, try `cce-search "question"` once in English. It indexes tracked sources per checkout. If indexing stalls or misses, continue with direct search.
      ''
      + lib.optionalString (features.graphify.enable or false) ''
        For dependency questions that direct search leaves open, run `graphify update .` on a disposable snapshot of shareable sources. Reuse it until edits. Try `graphify affected FILE::NAME --depth 1` or `graphify query NAME --depth 1 --budget 800`. Verify dynamic dependencies by evaluation or tests.
      ''
      + lib.optionalString (features.codex-headroom.enable or false) ''
        When Headroom omits needed evidence, use `headroom_retrieve` with the supplied hash and inspect the relevant original passages.
      '';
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

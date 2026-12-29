{lib, ...}: {
  flake.modules.homeManager.codex = {
    config,
    pkgs,
    ...
  }: let
    features = config.local.features;
    codex = import ../_home.nix lib config;
    guide =
      lib.optionalString (features.code-context-engine.enable or false) ''
        For unfamiliar behavior in trusted checkouts, run `cce-search "question"` once and read the relevant definitions and callers. Use `rg` for identifiers and untracked files.
      ''
      + lib.optionalString (features.graphify.enable or false) ''
        Run `graphify update .` on a disposable snapshot of shareable sources. Reuse it until edits. Start with `graphify affected FILE::NAME --depth 1` or `graphify query NAME --depth 1 --budget 800`. Check missing edges with `rg` and verify dynamic dependencies by evaluation or tests.
      ''
      + lib.optionalString (features.codex-headroom.enable or false) ''
        When Headroom omits needed evidence, use `headroom_retrieve` with the supplied hash and inspect the relevant original passages.
      '';
  in {
    config = lib.mkIf features.codex.enable {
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
            Trace changed contracts to callers and tests. Search deleted names at the base. Expand only unresolved risks.
            Report actionable findings by severity with path, line, trigger and effect. State uncovered areas even when no defect is found.
          '';
        };
    };
  };
}

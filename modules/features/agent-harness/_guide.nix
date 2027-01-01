lib: ai: client: let
  caps = ai.capabilities;
  blast = caps.cce && caps.graphify;
  headroom =
    caps.headroom
    && (client.headroomAvailable or true)
    && (client.useHeadroom or null) != false;
  rtk =
    if caps.rtk && (client.useRtk or null) != false
    then ai.tools.rtk
    else null;
  recovery =
    lib.optional headroom (client.retrieveHint or "`headroom_retrieve` by hash")
    ++ lib.optional (rtk != null) "`rtk bypass COMMAND`";
  blastGuide = "Use `diff-blast` for unstaged tracked edits, `diff-blast --staged` for the index, or `diff-blast BASE..HEAD` for commits. Replace only BASE (e.g. `diff-blast HEAD~1..HEAD`). Keep HEAD literal and verify it matches the review target.";
  review =
    lib.optional blast blastGuide
    ++ lib.optional (recovery != []) "Recover missing output with ${lib.concatStringsSep " or " recovery}.";
  tools =
    lib.optional caps.cce ''Find code with `cce-search "question"`.''
    ++ lib.optional caps.graphify "Trace dependencies with `graphify-search NAME`."
    ++ lib.optional (review != []) (lib.concatStringsSep " " review);
  extra = client.extraGuide or "";
  guide =
    lib.concatMapStrings (line: line + "\n") (
      tools
      ++ lib.optional (tools != [] || extra != "") "After successful verification, automatically commit only your own task changes locally using Conventional Commits. Review the diff first and preserve unrelated staged and unstaged edits. Skip read-only tasks, failed verification, empty changes and explicit no-commit requests. Report commit hashes and remaining work. Push only on explicit request."
    )
    + extra;
in {
  inherit blast guide headroom rtk;
  files = lib.optionalAttrs (client.enable && client.guidePath != null && guide != "") {
    ${client.guidePath}.text = lib.mkAfter guide;
  };
  reviewer = ''
    Verify the requested Git endpoints. Start with git diff --stat --find-renames, then inspect individual hunks with --no-ext-diff --no-textconv -U3.
    For a working tree include staged, unstaged and untracked changes. For branch reviews use the merge base.
    ${lib.optionalString blast "${blastGuide} Verify current-checkout hints against both endpoints."}
    Trace changed contracts to callers and tests. Search deleted names at the base. Expand only unresolved risks.
    Report actionable findings by severity with path, line, trigger and effect. State uncovered areas even when no defect is found.
  '';
}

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
  review =
    lib.optional blast "Review changes with `diff-blast`."
    ++ lib.optional (recovery != []) "Recover missing output with ${lib.concatStringsSep " or " recovery}.";
  guide =
    lib.concatMapStrings (line: line + "\n") (
      lib.optional caps.cce ''Find code with `cce-search "question"`.''
      ++ lib.optional caps.graphify "Trace dependencies with `graphify-search NAME`."
      ++ lib.optional (review != []) (lib.concatStringsSep " " review)
    )
    + (client.extraGuide or "");
in {
  inherit blast guide headroom rtk;
  files = lib.optionalAttrs (client.enable && client.guidePath != null && guide != "") {
    ${client.guidePath}.text = lib.mkAfter guide;
  };
  reviewer = ''
    Verify the requested Git endpoints. Start with git diff --stat --find-renames, then inspect individual hunks with --no-ext-diff --no-textconv -U3.
    For a working tree include staged, unstaged and untracked changes. For branch reviews use the merge base.
    ${lib.optionalString blast "Use diff-blast for working changes, --staged for the index or BASE..HEAD for commits. Verify current-checkout hints against both endpoints."}
    Trace changed contracts to callers and tests. Search deleted names at the base. Expand only unresolved risks.
    Report actionable findings by severity with path, line, trigger and effect. State uncovered areas even when no defect is found.
  '';
}

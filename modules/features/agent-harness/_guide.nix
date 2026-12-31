{
  lib,
  cce,
  graphify,
  headroom,
  rtk,
  retrieve ? "`headroom_retrieve` by hash",
}: let
  recovery =
    lib.optional headroom retrieve
    ++ lib.optional rtk "`rtk bypass COMMAND`";
  review =
    lib.optional (cce && graphify) "Review changes with `diff-blast`."
    ++ lib.optional (recovery != []) "Recover missing output with ${lib.concatStringsSep " or " recovery}.";
in
  lib.concatMapStrings (line: line + "\n") (
    lib.optional cce ''Find code with `cce-search "question"`.''
    ++ lib.optional graphify "Trace dependencies with `graphify-search NAME`."
    ++ lib.optional (review != []) (lib.concatStringsSep " " review)
  )

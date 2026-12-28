{lib, ...}: {
  flake.modules.homeManager.codex = {config, ...}: let
    features = config.local.features;
    codex = import ../_home.nix lib config;
    guide =
      lib.optionalString (features.code-context-engine.enable or false) ''
        For unfamiliar behavior in a trusted Git checkout, run `cce-search "question"` once, then read the matching lines. It indexes tracked working files locally. Use exact search for identifiers, untracked files or incomplete results. Check deleted names against the base revision.
      ''
      + lib.optionalString (features.graphify.enable or false) ''
        For static structure, including Nix bindings and imports, run `graphify update` on a disposable source snapshot and query its graph. Use project evaluation for effective options and dynamic dependencies. Keep private media and secrets out of extraction.
      '';
  in {
    config = lib.mkIf (features.codex.enable && guide != "") {
      home.file."${codex.relative}/AGENTS.md".text = lib.mkAfter guide;
    };
  };
}

{lib, ...}: {
  flake.modules.homeManager.codex = {config, ...}: let
    features = config.local.features;
    dir = config.home.homeDirectory;
    codex = config.home.sessionVariables.CODEX_HOME or "${dir}/.codex";
    guide =
      lib.optionalString (features.code-context-engine.enable or false) ''
        For unfamiliar behavior in a trusted Git checkout, run `cce-search "question"` once, then read the matching lines. It indexes tracked working files locally. Use exact search for identifiers, untracked files or incomplete results. Check deleted names against the base revision.
      ''
      + lib.optionalString (features.graphify.enable or false) ''
        For architecture, prefer the project's evaluated graph. For supported code use `graphify update` on a disposable source snapshot and query its graph. Keep private media and secrets out of extraction.
      '';
  in {
    config = lib.mkIf (features.codex.enable && guide != "") {
      assertions = [
        {
          assertion = lib.hasPrefix "${dir}/" codex;
          message = "Codex instructions require CODEX_HOME under the user's home.";
        }
      ];
      home.file."${lib.removePrefix "${dir}/" codex}/AGENTS.md".text = lib.mkAfter guide;
    };
  };
}

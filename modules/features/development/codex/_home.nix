lib: config: let
  home = config.home.homeDirectory;
  path = config.home.sessionVariables.CODEX_HOME or "${home}/.codex";
  relative = lib.removePrefix "${home}/" path;
in
  assert lib.assertMsg (lib.hasPrefix "${home}/" path && !(lib.elem ".." (lib.splitString "/" relative)))
  "CODEX_HOME must be under ${home}"; {inherit path relative;}

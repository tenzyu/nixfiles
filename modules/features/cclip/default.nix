{
  flake.modules.user.cclip = {
    config,
    lib,
    pkgs,
    ...
  }: let
    backend = pkgs.cclip.overrideAttrs (old: {
      patches = (old.patches or []) ++ [./_cclip/private-db.patch];
    });
    launcher = program:
      pkgs.writeShellScriptBin program ''
        exec ${pkgs.python3}/bin/python3 -I ${./_cclip/launch.py} ${backend}/bin/${program} "$@"
      '';
    client = pkgs.symlinkJoin {
      name = "cclip";
      paths = map launcher ["cclip" "cclipd"];
      passthru = {
        unwrapped = pkgs.cclip;
        inherit backend;
      };
      meta.mainProgram = "cclip";
    };
    start = pkgs.writeShellApplication {
      name = "cclip-start";
      runtimeInputs = [client];
      text = builtins.readFile ./_cclip/cclip-start.sh;
    };
  in {
    options.local.cclip = {
      package = lib.mkOption {
        type = lib.types.package;
        readOnly = true;
        description = "Clipboard client and daemon sharing private history.";
      };
      start = lib.mkOption {
        type = lib.types.package;
        readOnly = true;
        description = "Singleton clipboard capture with the configured MIME filters.";
      };
    };
    config = lib.mkIf config.local.features.cclip.enable {
      local.cclip = {
        package = client;
        inherit start;
      };
      home.packages = [client start];
    };
  };
}

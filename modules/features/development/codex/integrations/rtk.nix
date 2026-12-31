{lib, ...}: let
  inherit (import ../../agent-policy/_pipeline.nix {inherit lib;}) dispatcher;

  guardedHook = helpers: pkgs: users:
    pkgs.writeShellScript "codex-rtk-hook" ''
      account="$(${pkgs.coreutils}/bin/id -un 2>/dev/null || true)"
      case "$account" in
        ${lib.concatStringsSep "\n" (lib.mapAttrsToList (name: home: let
          rtk =
            if helpers.featureEnabled "rtk" home.local.features
            then pkgs.llm-agents.rtk
            else null;
        in "${lib.escapeShellArg name}) exec ${dispatcher pkgs rtk} ;;")
        users)}
      esac
      exit 0
    '';
in {
  flake.modules.nixos.codex-rtk = {
    config,
    helpers,
    lib,
    pkgs,
    ...
  }: let
    users = lib.filterAttrs (_: home: helpers.featureEnabled "codex" home.local.features) config.local.profiles;
    # Proxy inference does not need the separate ChatGPT Apps OAuth session.
    settings.features.apps = false;
    settings.hooks.PreToolUse = [
      {
        matcher = "Bash";
        hooks = [
          {
            type = "command";
            command = "${guardedHook helpers pkgs users}";
          }
        ];
      }
    ];
  in {
    config = lib.mkIf (config.local.features.codex-rtk.enable && users != {}) {
      environment.etc."codex/config.toml".source =
        (pkgs.formats.toml {}).generate "codex-system.toml" settings;
    };
  };
}

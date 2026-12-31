{lib, ...}: let
  inherit (import ../../agent-harness/_pipeline.nix {inherit lib;}) dispatcher;

  guardedHook = pkgs: users:
    pkgs.writeShellScript "codex-rtk-hook" ''
      account="$(${pkgs.coreutils}/bin/id -un 2>/dev/null || true)"
      case "$account" in
        ${lib.concatStringsSep "\n" (lib.mapAttrsToList (name: home: let
          rtk = home.local.ai.tools.rtk;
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
    settings.service_tier = "default";
    settings.features.fast_mode = false;
    # Proxy inference does not need the separate ChatGPT Apps OAuth session.
    settings.features.apps = false;
    hook = {
      hooks = [
        {
          type = "command";
          command = "${guardedHook pkgs users}";
        }
      ];
    };
    settings.hooks = {
      UserPromptSubmit = [hook];
      PreToolUse = [hook];
    };
  in {
    config = lib.mkIf (config.local.features.codex-rtk.enable && users != {}) {
      environment.etc."codex/config.toml".source =
        (pkgs.formats.toml {}).generate "codex-system.toml" settings;
    };
  };
}

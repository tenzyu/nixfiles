{lib, ...}: let
  inherit (import ../../_agent/_pipeline.nix {inherit lib;}) dispatcher;

  codexDispatcher = pkgs: home: let
    ai = home.local.ai;
  in
    dispatcher pkgs ai.clients.codex.rtk ai.tools.harness;

  guardedHook = pkgs: users:
    pkgs.writeShellScript "codex-rtk-hook" ''
      account="$(${pkgs.coreutils}/bin/id -un 2>/dev/null || true)"
      case "$account" in
        ${lib.concatStringsSep "\n" (lib.mapAttrsToList (name: home: "${lib.escapeShellArg name}) exec ${codexDispatcher pkgs home} ;;")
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
    disabledFeatures = {
      apps = false;
      plugins = false;
      remote_plugin = false;
      plugin_sharing = false;
    };
    settings.service_tier = "default";
    settings.include_apps_instructions = false;
    settings.features = disabledFeatures // {fast_mode = false;};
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
      environment.etc."codex/requirements.toml".source =
        (pkgs.formats.toml {}).generate "codex-requirements.toml" {
          features = disabledFeatures;
        };
    };
  };
}

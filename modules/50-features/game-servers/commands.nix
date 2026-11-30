{config, ...}: let
  links = config.networking.hosts.neko7.links;
in {
  flake.modules.nixos.game-server-tools = {
    config,
    lib,
    pkgs,
    ...
  }: let
    layout = import ../../../lib/service-layout.nix {inherit lib;};
    specs = import ./_internal/specs.nix links;
    steamGames = removeAttrs specs ["minecraft"];
    shellMap = name: values: ''
      declare -A ${name}=(
      ${lib.concatStringsSep "\n" (lib.mapAttrsToList (key: value:
        "  [${lib.escapeShellArg key}]=${lib.escapeShellArg value}"
      ) values)}
      )
    '';
    ark = layout.mkGameOperation specs.ark;
    rust = layout.mkGameOperation specs.rust;
    minecraft = config.local.gameOperations.minecraft or null;
    minecraftOperator = pkgs.callPackage ./_internal/minecraft-backup {policy = minecraft;};
  in {
    config = lib.mkIf config.local.features.game-server-tools.enable {
      environment.shellAliases.g = "game";
      environment.systemPackages = [
        (pkgs.writeShellApplication {
          name = "game";
          runtimeInputs = with pkgs; [bash coreutils gnugrep gnutar gzip sudo systemd];
          text = ''
            export GAME_ARK_DATA=${lib.escapeShellArg ark.sourceDir}
            export GAME_RUST_DATA=${lib.escapeShellArg rust.sourceDir}
            export GAME_ARK_BACKUPS=${lib.escapeShellArg ark.backupsDir}
            export GAME_RUST_BACKUPS=${lib.escapeShellArg rust.backupsDir}
            readonly minecraft_operator=${lib.escapeShellArg (if minecraft == null then "" else "${minecraftOperator}/bin/minecraft-operator")}
            readonly operator_sudo=${lib.escapeShellArg "${config.security.wrapperDir}/sudo"}
          ''
          + shellMap "service" (lib.mapAttrs (_: spec: spec.guestService) specs)
          + shellMap "update_service" (lib.mapAttrs (_: spec: "${spec.guestService}-update") steamGames)
          + shellMap "nodes" (lib.mapAttrs (_: spec: spec.containerName) specs)
          + shellMap "archive_users" (lib.mapAttrs (_: spec: spec.user) steamGames)
          + builtins.readFile ./_internal/game.sh;
        })
      ];
    };
  };
}

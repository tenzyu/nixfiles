{config, ...}: let
  computeIdentity = config.local.compute.identity;
  computeNetwork = config.local.compute.network;
  inherit (computeNetwork) links;
in {
  flake.local.featurePolicies.game-ark.unfree = import ./_steam-unfree.nix;
  flake.modules.nixos.game-ark = {
    config,
    helpers,
    lib,
    pkgs,
    ...
  }: let
    layout = import ../../../public/lib/service-layout.nix {inherit lib;};
    spec = (import ./_specs.nix computeIdentity.deploymentPrefix links).ark;
    inherit (import ./_container.nix {inherit config helpers lib pkgs;}) mkGame;
    mkArkModule = spec: {pkgs, ...}: let
      dirs = layout.mkGameDirectories spec;
      installDir = dirs.serverDir;
      backupDir = dirs.backupsDir;
      envFile = "${dirs.secretsDir}/ark.env";
      serverBinary = "${installDir}/ShooterGame/Binaries/Linux/ShooterGameServer";
      steam = import ./_steam-services.nix {
        inherit pkgs spec dirs envFile serverBinary;
        description = "ARK: Survival Evolved Dedicated Server";
      };
    in {
      environment.systemPackages = with pkgs; [
        python3
        steamcmd
        steam-run
      ];

      systemd.services.${spec.guestService} =
        steam.server
        // {
          preStart = steam.prepare;
          script = ''
            set -euo pipefail

            : "''${ARK_MAP:=TheIsland}"
            : "''${ARK_SESSION_NAME:=${spec.containerName}}"
            : "''${ARK_SERVER_PASSWORD:=}"
            : "''${ARK_ADMIN_PASSWORD:?Set ARK_ADMIN_PASSWORD in ${envFile}}"
            : "''${ARK_GAME_PORT:=7777}"
            : "''${ARK_QUERY_PORT:=27015}"
            : "''${ARK_MAX_PLAYERS:=10}"
            : "''${ARK_EXTRA_URL_OPTIONS:=}"
            : "''${ARK_EXTRA_ARGS:=}"

            cd ${installDir}/ShooterGame/Binaries/Linux

            url="''${ARK_MAP}?listen?SessionName=''${ARK_SESSION_NAME}?ServerPassword=''${ARK_SERVER_PASSWORD}?ServerAdminPassword=''${ARK_ADMIN_PASSWORD}?Port=''${ARK_GAME_PORT}?QueryPort=''${ARK_QUERY_PORT}?MaxPlayers=''${ARK_MAX_PLAYERS}''${ARK_EXTRA_URL_OPTIONS}"

            exec steam-run ./ShooterGameServer "$url" -server -log ''${ARK_EXTRA_ARGS}
          '';
        };

      systemd.services."${spec.guestService}-update" =
        steam.update
        // {
          script =
            steam.prepare
            + ''

              if [ -d ${installDir}/ShooterGame/Saved ]; then
                backup="${backupDir}/saved-$(date +%Y%m%d-%H%M%S).tar.gz"
                tar -C ${installDir}/ShooterGame -czf "$backup" Saved
                find ${backupDir} -type f -name 'saved-*.tar.gz' -mtime +14 -delete
              fi

              steamcmd \
                +force_install_dir ${installDir} \
                +login anonymous \
                +app_update 376030 validate \
                +quit
            '';
        };
    };
  in
    mkGame spec mkArkModule;
}

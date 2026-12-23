{lib, ...}: {
  flake.modules.nixos.gaming-core = {
    config,
    helpers,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.gaming-core.enable {
      programs.gamemode = {
        enable = true;
        enableRenice = true;
        settings = {
          general = {
            inhibit_screensaver = 0;
            renice = 10;
          };
        };
      };

      programs.gamescope = lib.mkIf config.programs.gamescope.enable {
        capSysNice = true;
        args = ["--rt"];
      };

      environment.systemPackages = with pkgs;
        [
          gamemode
          intel-gpu-tools
          libva-utils
          powertop
          vulkan-tools
        ]
        ++ lib.optional config.programs.gamescope.enable config.programs.gamescope.package;

      users.users =
        helpers.mapUsersWithFeature "gaming-core" config
        (name: _user: {
          extraGroups = lib.mkAfter [
            "gamemode"
            "video"
            "input"
          ];
        });
    };
  };

  flake.modules.homeManager.gaming-core = {
    config,
    osConfig ? null,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf (config.local.features.gaming-core.enable && (osConfig == null || osConfig.programs.gamescope.enable)) {
      home.packages = [
        (pkgs.writeShellApplication {
          name = "game-scope";
          runtimeInputs = [pkgs.gamemode] ++ lib.optional (osConfig == null) pkgs.gamescope;
          text = ''
            set -euo pipefail

            if [ "$#" -eq 0 ]; then
              cat >&2 <<'USAGE'
            usage: game-scope <command> [args...]

            Steam launch option:
              game-scope %command%

            Optional environment variables:
              GAMESCOPE_OUTPUT_WIDTH=1366
              GAMESCOPE_OUTPUT_HEIGHT=768
              GAMESCOPE_GAME_WIDTH=1024
              GAMESCOPE_GAME_HEIGHT=576
              GAMESCOPE_SCALER=fsr
              GAMESCOPE_REFRESH=60
            USAGE
              exit 64
            fi

            exec gamemoderun gamescope \
              --backend "''${GAMESCOPE_BACKEND:-sdl}" \
              -f \
              -W "''${GAMESCOPE_OUTPUT_WIDTH:-1366}" \
              -H "''${GAMESCOPE_OUTPUT_HEIGHT:-768}" \
              -w "''${GAMESCOPE_GAME_WIDTH:-1024}" \
              -h "''${GAMESCOPE_GAME_HEIGHT:-576}" \
              -F "''${GAMESCOPE_SCALER:-fsr}" \
              -r "''${GAMESCOPE_REFRESH:-60}" \
              -- "$@"
          '';
        })
      ];
    };
  };
}

{
  inputs,
  self,
  ...
}: let
  steamPackage = pkgs:
    pkgs.unstable.steam.override {
      extraEnv = {
        SDL_VIDEO_DRIVER = "wayland,x11";
        SDL_VIDEODRIVER = "wayland,x11";
      };

      extraPreBwrapCmds = ''
        steam_pid_file="$HOME/.steam/steam.pid"
        if [ -r "$steam_pid_file" ]; then
          steam_pid="$(cat "$steam_pid_file" 2>/dev/null || true)"
          if [[ "$steam_pid" =~ ^[0-9]+$ ]]; then
            steam_proc="/proc/$steam_pid"
            if [ -e "$steam_proc" ] && [ ! -r "$steam_proc/fd" ]; then
              rm -f "$steam_pid_file"
            fi
          fi
        fi
      '';
    };

  featurePolicies = {
    unfree = [
      "steam"
      "steam-original"
      "steam-unwrapped"
      "steam-run"
    ];
  };
in {
  flake.local.featurePolicies.steam = featurePolicies;

  flake.modules.nixos.steam = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.steam.enable {
      local.features.gaming-core.enable = lib.mkDefault true;

      programs.steam = {
        enable = true;
        package = steamPackage pkgs;
        protontricks = {
          enable = true;
          package = pkgs.protontricks.override {steam = pkgs.unstable.steam;};
        };

        extraCompatPackages = with pkgs; [
          proton-ge-bin
          inputs.proton-rtsp-wayland-ge.packages.${pkgs.system}.default
        ];

        gamescopeSession = {
          enable = config.local.features.gamescope.enable;
          args = [
            "-W"
            "1366"
            "-H"
            "768"
            "-r"
            "60"
          ];
          steamArgs = ["-gamepadui"];
        };
      };
    };
  };

  flake.modules.homeManager.steam = {
    config,
    osConfig ? null,
    lib,
    pkgs,
    ...
  }: let
    gamescopeSession = osConfig == null || osConfig.programs.steam.gamescopeSession.enable;
  in {
    config = lib.mkIf config.local.features.steam.enable {
      local.features.gaming-core.enable = lib.mkDefault true;

      home.packages =
        lib.optionals gamescopeSession [
          (pkgs.writeShellApplication {
            name = "steam-gaming";
            runtimeInputs = [pkgs.gamemode] ++ lib.optional (osConfig == null) pkgs.gamescope;
            text = builtins.readFile ../../../assets/steam-gaming/launch.sh;
          })
        ]
        ++ lib.optionals (osConfig == null) [(steamPackage pkgs)];

      xdg.desktopEntries.steam-gaming = lib.mkIf gamescopeSession {
        name = "Steam Gaming";
        genericName = "Steam in GameMode + Gamescope";
        exec = "steam-gaming";
        terminal = false;
        categories = ["Game"];
      };
    };
  };
  perSystem = {
    pkgs,
    lib,
    ...
  }: let
    host =
      (self.nixosConfigurations.neko5.extendModules {
        modules = [
          {
            local.features.gamescope.enable = lib.mkForce true;
            local.features.jay.enable = lib.mkForce false;
            local.users.tenzyu.features.jay.enable = lib.mkForce false;
          }
        ];
      }).config;
    launcher = name: let
      app = lib.findFirst (p: lib.getName p == name) (throw "Missing ${name}") host.home-manager.users.tenzyu.home.packages;
    in
      pkgs.writeText name app.text;
  in {
    checks.steam-gaming =
      pkgs.runCommand "steam-gaming-launch-tests" {
        nativeBuildInputs = [pkgs.bash pkgs.coreutils pkgs.diffutils];
      } ''
        ${pkgs.bash}/bin/bash ${../../../assets/steam-gaming/test-launch.sh} ${launcher "steam-gaming"} ${launcher "game-scope"}
        touch "$out"
      '';
  };
}

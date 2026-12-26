{
  lib,
  self,
  ...
}: {
  flake.modules.nixos.gamescope = {
    config,
    lib,
    pkgs,
    ...
  }: let
    game = pkgs.writeShellScript "gamescope-osu" ''
      unset DISPLAY
      export SDL_VIDEODRIVER=wayland
      : "''${WAYLAND_DISPLAY:?Gamescope did not expose a native Wayland display}"
      exec osu-lazer
    '';
    startGamescope = pkgs.writeShellScriptBin "start-gamescope" ((import ../../../lib/local-vt-guard.nix) "Gamescope"
      + ''
        export XDG_CURRENT_DESKTOP=gamescope
        export XDG_SESSION_DESKTOP=gamescope
        export XDG_SESSION_TYPE=wayland
        exec gamescope --backend drm --expose-wayland --immediate-flips --prefer-output eDP-1 -W 1366 -H 768 -w 1366 -h 768 -r 60 --framerate-limit 0 -- ${game}
      '');
  in {
    config = lib.mkIf config.local.features.gamescope.enable {
      programs.gamescope.enable = true;
      environment.systemPackages = [startGamescope pkgs.xwayland pkgs.wayland-utils];
      xdg.portal = {
        enable = true;
        extraPortals = [pkgs.xdg-desktop-portal-gtk];
        config.gamescope.default = ["gtk"];
      };
    };
  };

  perSystem.frameworkSuites.native-policy = let
    neko5 = self.nixosConfigurations.neko5;
  in {
    testGamescopeNativeRealtimePolicy = {
      expr = let
        host =
          (neko5.extendModules {
            modules = [self.lib.neko5GamescopeModule];
          }).config;
      in {
        nativeCapability = host.security.wrappers.gamescope.capabilities;
        nativeRt = lib.elem "--rt" host.programs.gamescope.args;
        duplicateRt = lib.elem "--rt" host.programs.steam.gamescopeSession.args;
      };
      expected = {
        nativeCapability = "cap_sys_nice+pie";
        nativeRt = true;
        duplicateRt = false;
      };
    };
  };
}

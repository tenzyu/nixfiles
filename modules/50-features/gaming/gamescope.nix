{
  flake.modules.nixos.gamescope-specialisation = {config, lib, ...}: let
    users = lib.filterAttrs (_: user: user.enable && user.features.jay.enable) config.local.users;
  in {
    config = lib.mkIf config.local.features.gamescope-specialisation.enable {
      specialisation."${config.local.context.nixosConfigurationName}-gamescope".configuration = {lib, ...}: {
        local.features.jay.enable = lib.mkForce false;
        local.users = lib.mapAttrs (_: _: {features.jay.enable = lib.mkForce false;}) users;
        local.features.gamescope.enable = true;
        home-manager.users = lib.mapAttrs (_: _: {local.osuLazer.disableIntelCcs = lib.mkForce false;}) users;
      };
    };
  };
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
    startGamescope = pkgs.writeShellScriptBin "start-gamescope" ((import ../desktop/session/local-vt-guard.lib.nix) "Gamescope" + ''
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
}

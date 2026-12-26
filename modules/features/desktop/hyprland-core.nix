{
  flake.modules.nixos.hyprland-core = {
    config,
    lib,
    ...
  }: {
    config = lib.mkIf config.local.features.hyprland-core.enable {
      programs.hyprland = {
        enable = true;
        withUWSM = true;
      };
    };
  };

  flake.modules.homeManager.hyprland-core = {
    config,
    lib,
    ...
  }: {
    config = lib.mkIf config.local.features.hyprland-core.enable {
      wayland.windowManager.hyprland = {
        enable = true;
        xwayland.enable = true;
      };
    };
  };
}

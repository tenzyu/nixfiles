{
  # neko5 has a hot-pluggable Logitech HID battery in addition to BAT1.
  # Keep the upstream Waybar hotplug fix scoped to that hardware + feature.
  flake.modules.homeManager.waybar = {
    config,
    lib,
    pkgs,
    osConfig ? null,
    ...
  }: {
    config =
      lib.mkIf (
        config.local.features.waybar.enable
        && osConfig != null
        && (osConfig.local.features.neko5-hardware.enable or false)
      ) {
        programs.waybar.package = pkgs.unstable.waybar;
      };
  };
}

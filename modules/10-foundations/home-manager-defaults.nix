{
  # WHY: These are repository defaults, not requirements of seed projection.
  # Keep them in the native module graph so both Home Manager modes agree.
  flake.modules.homeManager._home-manager-defaults = {lib, ...}: {
    programs.home-manager.enable = lib.mkDefault true;
    xdg.enable = lib.mkDefault true;
    home.preferXdgDirectories = lib.mkDefault true;
  };
  flake.modules.nixos._home-manager-defaults = {
    home-manager.backupFileExtension = "hm-backup";
  };
}

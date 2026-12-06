{
  flake.modules.nixos.gnome-keyring = {
    config,
    lib,
    ...
  }: {
    config = lib.mkIf config.local.features.gnome-keyring.enable {
      services.gnome.gnome-keyring.enable = true;
    };
  };
}

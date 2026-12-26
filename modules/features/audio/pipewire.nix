{lib, ...}: {
  flake.modules.nixos.pipewire = {
    config,
    lib,
    ...
  }: {
    config = lib.mkIf config.local.features.pipewire.enable {
      security.rtkit.enable = lib.mkDefault true;

      services.pipewire = {
        enable = lib.mkDefault true;
        alsa = {
          enable = lib.mkDefault true;
          support32Bit = lib.mkDefault true;
        };
        pulse.enable = lib.mkDefault true;
        wireplumber.enable = lib.mkDefault true;
      };
    };
  };

  flake.modules.nixos._home-state = {
    config,
    lib,
    ...
  }: {
    preservation.preserveAt.pipewire = lib.mkIf (config.services.pipewire.enable && config.services.pipewire.wireplumber.enable) {
      persistentStoragePath = "/persist";
      users =
        lib.mapAttrs (_: _: {
          directories = [".local/state/wireplumber"];
        })
        config.home-manager.users;
    };
  };
}

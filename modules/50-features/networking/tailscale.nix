{config, ...}: {
  flake.modules.nixos.tailscale = {
    config,
    lib,
    ...
  }: {
    config = lib.mkIf config.local.features.tailscale.enable {
      preservation.preserveAt.tailscale = lib.mkIf config.preservation.enable {
        persistentStoragePath = "/persist";
        directories = [
          {
            directory = "/var/lib/tailscale";
            mode = "0700";
          }
        ];
      };

      services.tailscale.enable = true;
    };
  };
}

{...}: {
  flake.modules.nixos.tailscale = {
    config,
    lib,
    ...
  }: {
    boot.initrd.systemd.services = lib.mkIf (config.preservation.enable && config.services.tailscale.enable) {
      check-state.script = lib.mkAfter ''
        require_file /var/lib/tailscale/tailscaled.state
      '';
    };
    services.tailscale.enable = lib.mkIf config.local.features.tailscale.enable true;
    preservation.preserveAt.tailscale = lib.mkIf (config.local.features.tailscale.enable && config.preservation.enable) {
      persistentStoragePath = "/persist";
      directories = [
        {
          directory = "/var/lib/tailscale";
          mode = "0700";
        }
      ];
    };
  };
}

{lib, ...}: {
  flake.modules.nixos.ssh = {
    config,
    lib,
    ...
  }: {
    config = lib.mkIf config.local.features.ssh.enable {
      services.openssh = {
        enable = lib.mkDefault true;
        openFirewall = false;
        settings = {
          PasswordAuthentication = lib.mkDefault false;
          KbdInteractiveAuthentication = lib.mkDefault false;
        };
      };
      networking.firewall.interfaces.${config.services.tailscale.interfaceName}.allowedTCPPorts = config.services.openssh.ports;
    };
  };
}

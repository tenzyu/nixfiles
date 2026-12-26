{lib, ...}: {
  flake.modules.nixos.ssh = {
    config,
    lib,
    ...
  }: {
    imports = [./_internal/ssh-state.nix];
    config = lib.mkIf config.local.features.ssh.enable {
      services.openssh = {
        enable = lib.mkDefault true;
        openFirewall = false;
        settings = {
          PasswordAuthentication = lib.mkDefault false;
          KbdInteractiveAuthentication = lib.mkDefault false;
        };
      };
      networking.firewall.interfaces =
        lib.mkIf
        (config.services.openssh.enable && config.services.tailscale.enable)
        {${config.services.tailscale.interfaceName}.allowedTCPPorts = config.services.openssh.ports;};
    };
  };
}

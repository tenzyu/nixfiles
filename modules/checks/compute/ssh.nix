{lib, ...}: {
  perSystem = {config, ...}: let
    computeFixture = config.hostFixtures.compute;
  in {
    frameworkSuites.native-policy = let
      enabled = computeFixture.host.config;
    in {
      testSshFirewallFollowsNativeOptions = {
        expr = let
          changed =
            (computeFixture.host.extendModules {
              modules = [
                {
                  services.openssh.ports = lib.mkForce [2222 2223];
                  services.tailscale.interfaceName = lib.mkForce "tailnet-fixture";
                }
              ];
            }).config;
          ports = host: iface: lib.attrByPath ["networking" "firewall" "interfaces" iface "allowedTCPPorts"] [] host;
        in {
          default = lib.elem 22 (ports enabled "tailscale0");
          overridden = lib.intersectLists changed.services.openssh.ports (ports changed "tailnet-fixture");
          unrelatedPreserved =
            lib.subtractLists enabled.services.openssh.ports (ports enabled "tailscale0")
            == lib.subtractLists changed.services.openssh.ports (ports changed "tailnet-fixture");
          stalePort = lib.elem 22 (ports changed "tailscale0");
          globalOpen = changed.services.openssh.openFirewall;
          globalPorts = lib.any (port: lib.elem port changed.networking.firewall.allowedTCPPorts) changed.services.openssh.ports;
        };
        expected = {
          default = true;
          overridden = [2222 2223];
          unrelatedPreserved = true;
          stalePort = false;
          globalOpen = false;
          globalPorts = false;
        };
      };
    };
  };
}

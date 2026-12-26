{
  lib,
  self,
  ...
}: {
  perSystem.frameworkSuites.native-policy = let
    neko7 = self.nixosConfigurations.neko7;
    enabled = neko7.config;
  in {
    testSshFirewallFollowsNativeOptions = {
      expr = let
        changed =
          (neko7.extendModules {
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
  perSystem.frameworkSuites.configurations = {
    testSshAccessKeysAreScopedToTheirTargetHost = {
      expr =
        lib.mapAttrs (
          _: host:
            builtins.any (key: lib.hasSuffix "neko7-to-neko5" key)
            host.config.users.users.tenzyu.openssh.authorizedKeys.keys
        )
        self.nixosConfigurations;
      expected = {
        neko5 = true;
        neko6 = false;
        neko7 = false;
      };
    };
  };
}

{
  config,
  inputs,
  self,
  lib,
  ...
}: let
  computeNetwork = config.local.compute.network;
  computeProducer = config.local.compute.host;
  inherit (computeNetwork) endpoints;
  inherit (import ./_networking/fixture.nix {inherit inputs lib computeProducer;}) assertContracts mcpChanged;
  producer = self.nixosConfigurations.${computeProducer};
  baseline = producer.config;
  sshPorts = host:
    host.networking.firewall.interfaces.${host.services.tailscale.interfaceName}.allowedTCPPorts or [];
  noSsh =
    (producer.extendModules {
      modules = [{services.openssh.enable = lib.mkForce false;}];
    }).config;
  noTailnet =
    (producer.extendModules {
      modules = [{services.tailscale.enable = lib.mkForce false;}];
    }).config;
  mcpService = host: host.systemd.services.neko7-mcp.serviceConfig;
  mcpFirewall = host: host.networking.nftables.tables.neko7_mcp.content;
  mcpMatches = host: port: let
    number = toString port;
    firewall = mcpFirewall host;
    service = mcpService host;
  in
    service.SocketBindAllow
    == ["ipv4:tcp:${number}"]
    && service.SocketBindDeny == ["ipv4:tcp" "ipv6:tcp"]
    && lib.hasInfix ''iifname != "lo" ip daddr 10.254.0.1 drop'' firewall
    && lib.hasInfix ''iifname != "lo" tcp dport ${number} drop'' firewall
    && lib.hasInfix "ip daddr 10.254.0.1 tcp dport ${number} meta skuid != { 0, 29872 } drop" firewall
    && lib.hasInfix "meta skuid 29872 ip daddr 10.254.0.1 tcp dport ${number} accept" firewall;
in {
  perSystem = {
    pkgs,
    system,
    ...
  }: {
    hostContractsByHost = lib.genAttrs ["neko5" "neko7"] (name: let
      host = self.nixosConfigurations.${name}.config;
    in {
      ssh-tailnet-native-ports = lib.all (port: lib.elem port (sshPorts host)) host.services.openssh.ports;
    });
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      network-authority = let
        contracts = {
          ssh-disabled-no-admission = lib.all (port: !(lib.elem port (sshPorts noSsh))) baseline.services.openssh.ports;
          tailnet-disabled-no-admission = lib.all (port: !(lib.elem port (sshPorts noTailnet))) baseline.services.openssh.ports;
          incus-loopback = endpoints.incus-api.bind == "loopback" && baseline.virtualisation.incus.preseed.config."core.https_address" == endpoints.incus-api.authority;
          mcp-baseline-policy = mcpMatches baseline endpoints.mcp.port;
          mcp-changed-policy = mcpMatches mcpChanged 18789;
          mcp-old-port-removed = !(lib.hasInfix "tcp dport ${toString endpoints.mcp.port} " (mcpFirewall mcpChanged));
          mcp-launcher-changed = (mcpService baseline).ExecStart != (mcpService mcpChanged).ExecStart;
          mcp-incus-unchanged = baseline.virtualisation.incus.preseed == mcpChanged.virtualisation.incus.preseed;
          mcp-preview-unchanged = baseline.systemd.services.preview-gateway.serviceConfig.ExecStart == mcpChanged.systemd.services.preview-gateway.serviceConfig.ExecStart;
        };
      in
        assertContracts "Network authority" contracts (pkgs.runCommand "network-authority" {} "touch $out");
    };
  };
}

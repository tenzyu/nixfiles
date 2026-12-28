{
  computeNetwork,
  inputs,
  self,
  lib,
  ...
}: let
  inherit (computeNetwork) endpoints;
  candidate = inputs.flake-parts.lib.evalFlakeModule {inherit inputs;} {
    imports = [../.];
    networking.hosts.neko7.endpoints.t3code.port = lib.mkForce 4373;
  };
  mcpCandidate = inputs.flake-parts.lib.evalFlakeModule {inherit inputs;} {
    imports = [../.];
    networking.hosts.neko7.endpoints.mcp.port = lib.mkForce 18789;
  };
  baseline = self.nixosConfigurations.neko7.config;
  sshPorts = host:
    host.networking.firewall.interfaces.${host.services.tailscale.interfaceName}.allowedTCPPorts or [];
  withoutT3 =
    (self.nixosConfigurations.neko7.extendModules {
      modules = [{home-manager.users.tenzyu.local.features.t3code-neko7.enable = lib.mkForce false;}];
    }).config;
  noSsh =
    (self.nixosConfigurations.neko7.extendModules {
      modules = [{services.openssh.enable = lib.mkForce false;}];
    }).config;
  noTailnet =
    (self.nixosConfigurations.neko7.extendModules {
      modules = [{services.tailscale.enable = lib.mkForce false;}];
    }).config;
  mcpChanged = mcpCandidate.config.flake.nixosConfigurations.neko7.config;
  changed = candidate.config.flake.nixosConfigurations.neko7.config;
  t3Env = host: host.home-manager.users.tenzyu.systemd.user.services.t3code-neko7.Service.Environment;
  route = host: host.systemd.services.t3code-tailnet.script;
  probe = host: (lib.findFirst (p: p.job_name == "t3-control-plane") (throw "Missing T3 probe") host.services.prometheus.scrapeConfigs).static_configs;
  matches = host: port: let
    number = toString port;
    url = "http://127.0.0.1:${number}";
  in
    lib.elem "T3CODE_HOST=127.0.0.1" (t3Env host)
    && lib.elem "T3CODE_PORT=${number}" (t3Env host)
    && map (group: group.targets) (probe host) == [["${url}/"]];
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
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      t3-serve =
        pkgs.runCommand "t3-serve-contract" {
          nativeBuildInputs = [pkgs.bash pkgs.coreutils pkgs.jq];
        } ''
          cp ${../features/networking/_t3code-tailnet/test-restore.sh} test.sh
          chmod u+w test.sh
          substituteInPlace test.sh --replace-fail /usr/bin/env ${pkgs.coreutils}/bin/env
          bash test.sh ${pkgs.writeText "t3-serve-restore" (route baseline)} ${endpoints.t3code.url}
          bash test.sh ${pkgs.writeText "t3-serve-changed" (route changed)} http://127.0.0.1:4373
          touch "$out"
        '';

      network-authority = let
        contracts = {
          ssh-tailnet-native-ports = lib.all (name: let
            host = self.nixosConfigurations.${name}.config;
          in
            lib.all (port: lib.elem port (sshPorts host)) host.services.openssh.ports) ["neko5" "neko7"];
          ssh-disabled-no-admission = lib.all (port: !(lib.elem port (sshPorts noSsh))) baseline.services.openssh.ports;
          tailnet-disabled-no-admission = lib.all (port: !(lib.elem port (sshPorts noTailnet))) baseline.services.openssh.ports;
          disabled-listener-no-probe =
            !(withoutT3.home-manager.users.tenzyu.systemd.user.services ? t3code-neko7)
            && withoutT3.services.prometheus.enable
            && !(lib.any (job: job.job_name == "t3-control-plane") withoutT3.services.prometheus.scrapeConfigs);
          baseline-listener-route-probe = matches baseline endpoints.t3code.port;
          changed-listener-route-probe = matches changed 4373;
          old-listener-removed = !(lib.elem "T3CODE_PORT=${toString endpoints.t3code.port}" (t3Env changed));
          incus-loopback = endpoints.incus-api.bind == "loopback" && baseline.virtualisation.incus.preseed.config."core.https_address" == endpoints.incus-api.authority;
          incus-unchanged = baseline.virtualisation.incus.preseed == changed.virtualisation.incus.preseed;
          preview-unchanged = baseline.systemd.services.preview-gateway.serviceConfig.ExecStart == changed.systemd.services.preview-gateway.serviceConfig.ExecStart;
          mcp-bind-unchanged = baseline.systemd.services.neko7-mcp.serviceConfig.SocketBindAllow == changed.systemd.services.neko7-mcp.serviceConfig.SocketBindAllow;
          mcp-firewall-unchanged = baseline.networking.nftables.tables.neko7_mcp.content == changed.networking.nftables.tables.neko7_mcp.content;
          mcp-baseline-policy = mcpMatches baseline endpoints.mcp.port;
          mcp-changed-policy = mcpMatches mcpChanged 18789;
          mcp-old-port-removed = !(lib.hasInfix "tcp dport ${toString endpoints.mcp.port} " (mcpFirewall mcpChanged));
          mcp-launcher-changed = (mcpService baseline).ExecStart != (mcpService mcpChanged).ExecStart;
          mcp-t3-unchanged =
            t3Env baseline
            == t3Env mcpChanged
            && route baseline == route mcpChanged
            && probe baseline == probe mcpChanged;
          mcp-incus-unchanged = baseline.virtualisation.incus.preseed == mcpChanged.virtualisation.incus.preseed;
          mcp-preview-unchanged = baseline.systemd.services.preview-gateway.serviceConfig.ExecStart == mcpChanged.systemd.services.preview-gateway.serviceConfig.ExecStart;
        };
        failures = lib.attrNames (lib.filterAttrs (_: passed: !passed) contracts);
      in
        assert lib.assertMsg (failures == []) ("Network authority violations: " + builtins.toJSON failures);
          pkgs.runCommand "network-authority" {nativeBuildInputs = [pkgs.jq];} ''
            jq -e '.links | any(.url == "http://localhost:4373/")' ${(builtins.head changed.services.grafana.provision.dashboards.settings.providers).options.path}/platform.json
            jq -e '.links | all(.title | startswith("T3 Code") | not)' ${(builtins.head withoutT3.services.grafana.provision.dashboards.settings.providers).options.path}/platform.json
            touch "$out"
          '';
    };
  };
}

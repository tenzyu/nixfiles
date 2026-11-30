{inputs, self, lib, ...}: let
  candidate = inputs.flake-parts.lib.evalFlakeModule {inherit inputs;} {
    imports = [
      ../_internal/configurations/default.nix
      (inputs.import-tree ../../modules)
    ];
    networking.hosts.neko7.endpoints.t3code.port = lib.mkForce 4373;
  };
  baseline = self.nixosConfigurations.neko7.config;
  changed = candidate.config.flake.nixosConfigurations.neko7.config;
  t3Env = host: host.home-manager.users.tenzyu.systemd.user.services.t3code-neko7.Service.Environment;
  route = host: host.systemd.services.t3code-tailnet.script;
  probe = host: (lib.findFirst (p: p.job_name == "t3-control-plane") (throw "Missing T3 probe") host.services.prometheus.scrapeConfigs).static_configs;
  matches = host: port: let
    number = toString port;
    url = "http://127.0.0.1:${number}";
  in lib.elem "T3CODE_HOST=127.0.0.1" (t3Env host)
    && lib.elem "T3CODE_PORT=${number}" (t3Env host)
    && lib.hasInfix url (route host)
    && lib.hasInfix "--https=8445" (route host)
    && map (group: group.targets) (probe host) == [["${url}/"]];
in {
  perSystem = {pkgs, system, ...}: {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      network-authority =
        let
          contracts = {
            baseline-listener-route-probe = matches baseline 3773;
            changed-listener-route-probe = matches changed 4373;
            old-route-removed = !(lib.hasInfix "http://127.0.0.1:3773" (route changed));
            old-listener-removed = !(lib.elem "T3CODE_PORT=3773" (t3Env changed));
            incus-unchanged = baseline.virtualisation.incus.preseed == changed.virtualisation.incus.preseed;
            preview-unchanged = baseline.systemd.services.preview-gateway.serviceConfig.ExecStart == changed.systemd.services.preview-gateway.serviceConfig.ExecStart;
            mcp-bind-unchanged = baseline.systemd.services.neko7-mcp.serviceConfig.SocketBindAllow == changed.systemd.services.neko7-mcp.serviceConfig.SocketBindAllow;
            mcp-firewall-unchanged = baseline.networking.nftables.tables.neko7_mcp.content == changed.networking.nftables.tables.neko7_mcp.content;
          };
          failures = lib.attrNames (lib.filterAttrs (_: passed: !passed) contracts);
        in
        assert lib.assertMsg (failures == []) ("Network authority violations: " + builtins.toJSON failures);
        pkgs.runCommand "network-authority" {} "touch $out";
    };
  };
}

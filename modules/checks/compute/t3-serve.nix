{
  config,
  inputs,
  lib,
  ...
}: let
  inherit (config.local.compute) host network;
  inherit (import ../_networking/fixture.nix {
    inherit inputs lib;
    computeProducer = host;
  }) withPort mcpChanged assertContracts;
in {
  perSystem = {
    config,
    pkgs,
    system,
    lib,
    ...
  }: let
    computeFixture = config.hostFixtures.compute;
    inherit (network) endpoints;
    inherit (computeFixture) host user;
    baseline = host.config;
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      t3-serve = let
        alternatePort = 4373;
        withoutT3 =
          (host.extendModules {
            modules = [{local.profiles.${user}.local.features.t3code-neko7.enable = lib.mkForce false;}];
          }).config;
        withoutRoute =
          (host.extendModules {
            modules = [{local.features.t3code-tailnet.enable = lib.mkForce false;}];
          }).config;
        dashboard = host: (builtins.head host.services.grafana.provision.dashboards.settings.providers).options.path;
        changed = withPort "t3code" alternatePort;
        t3Env = host: host.local.profiles.${user}.systemd.user.services.t3code-neko7.Service.Environment;
        route = host: host.systemd.services.t3code-tailnet.script;
        probe = host: (lib.findFirst (p: p.job_name == "t3-control-plane") (throw "Missing T3 probe") host.services.prometheus.scrapeConfigs).static_configs;
        matches = host: port: let
          number = toString port;
          url = "http://127.0.0.1:${number}";
        in
          lib.elem "T3CODE_HOST=127.0.0.1" (t3Env host)
          && lib.elem "T3CODE_PORT=${number}" (t3Env host)
          && map (group: group.targets) (probe host) == [["${url}/"]];
        contracts = {
          disabled-listener-no-probe =
            !(withoutT3.local.profiles.${user}.systemd.user.services ? t3code-neko7)
            && withoutT3.services.prometheus.enable
            && !(lib.any (job: job.job_name == "t3-control-plane") withoutT3.services.prometheus.scrapeConfigs);
          disabled-route-keeps-local-probe =
            !(withoutRoute.systemd.services ? t3code-tailnet)
            && matches withoutRoute endpoints.t3code.port;
          baseline-listener-route-probe = matches baseline endpoints.t3code.port;
          changed-listener-route-probe = matches changed alternatePort;
          old-listener-removed = !(lib.elem "T3CODE_PORT=${toString endpoints.t3code.port}" (t3Env changed));
          incus-unchanged = baseline.virtualisation.incus.preseed == changed.virtualisation.incus.preseed;
          preview-unchanged = baseline.systemd.services.preview-gateway.serviceConfig.ExecStart == changed.systemd.services.preview-gateway.serviceConfig.ExecStart;
          mcp-bind-unchanged = baseline.systemd.services.neko7-mcp.serviceConfig.SocketBindAllow == changed.systemd.services.neko7-mcp.serviceConfig.SocketBindAllow;
          mcp-firewall-unchanged = baseline.networking.nftables.tables.neko7_mcp.content == changed.networking.nftables.tables.neko7_mcp.content;
          mcp-t3-unchanged =
            t3Env baseline
            == t3Env mcpChanged
            && route baseline == route mcpChanged
            && probe baseline == probe mcpChanged;
          headroom-order = let
            services = baseline.local.profiles.${user}.systemd.user.services;
          in
            lib.elem "headroom.service" services.t3code-neko7.Unit.After == (services ? headroom);
        };
      in
        assertContracts "T3 networking" contracts (pkgs.runCommand "t3-serve-contract" {
            nativeBuildInputs = [pkgs.bash pkgs.coreutils pkgs.jq];
          } ''
            cp ${../../features/t3code/test-restore.sh} test.sh
            chmod u+w test.sh
            substituteInPlace test.sh --replace-fail /usr/bin/env ${pkgs.coreutils}/bin/env
            bash test.sh ${pkgs.writeText "t3-serve-restore" (route baseline)} ${endpoints.t3code.url}
            bash test.sh ${pkgs.writeText "t3-serve-changed" (route changed)} http://127.0.0.1:${toString alternatePort}
            jq -e '.links | any(.url == "http://localhost:${toString alternatePort}/")' ${dashboard changed}/platform.json
            jq -e '.links | any(.url == "http://localhost:${toString endpoints.t3code.port}/")' ${dashboard withoutRoute}/platform.json
            jq -e '.links | all(.title | startswith("T3 Code") | not)' ${dashboard withoutT3}/platform.json
            touch "$out"
          '');
    };
  };
}

{
  config,
  inputs,
  ...
}: let
  computeIdentity = config.local.compute.identity;
  inherit (inputs) nixpkgs;
  readiness = "${computeIdentity.deploymentPrefix}/readiness";
  module = {
    config,
    pkgs,
    ...
  }: {
    environment.etc.${readiness}.source = pkgs.writeShellScript "immich-ready" ''
      set -euo pipefail
      # Incus VM agent exec is not a login shell: do not depend on PATH.
      ${pkgs.systemd}/bin/systemctl is-active --quiet immich-server.service
      ${pkgs.curl}/bin/curl -fsS --max-time 5 http://${config.services.immich.host}:${toString config.services.immich.port}/api/server/ping | ${pkgs.jq}/bin/jq -e '.res == "pong"' >/dev/null
    '';
    services.postgresql.package = pkgs.postgresql_17;
    services.immich = {
      enable = true;
      host = "127.0.0.1";
      port = 2283;
      openFirewall = false;
      mediaLocation = "/var/lib/immich";
      machine-learning.enable = false;
      accelerationDevices = [];
      database.enable = true;
      redis.enable = true;
    };
  };
in {
  perSystem = {
    system,
    lib,
    ...
  }:
    lib.mkIf (system == "x86_64-linux") {
      workloads.immich = {
        inherit nixpkgs module;
        test = {pkgs, ...}: {
          nodes = {
            workload = {
              imports = [module];
              system.stateVersion = "26.11";
              virtualisation.memorySize = 4096;
              virtualisation.cores = 2;
              environment.systemPackages = [pkgs.curl pkgs.jq];
            };
            peer.environment.systemPackages = [pkgs.curl pkgs.netcat-openbsd];
          };
          testScript = {nodes, ...}: let
            service = nodes.workload.services.immich;
            port = toString service.port;
          in
            assert lib.assertMsg
            (lib.versions.major nodes.workload.services.postgresql.package.version == "17")
            "Immich uses PostgreSQL 17; run an explicit major-version migration with backup and restore evidence before upgrading."; ''
              start_all()
              workload.wait_for_unit("immich-server.service")
              workload.wait_until_succeeds("curl -fsS --max-time 5 http://127.0.0.1:${port}/api/server/ping >/tmp/response", timeout=180)
              peer.fail("curl -fsS --connect-timeout 2 --max-time 4 http://workload:${port}/api/server/ping")
              workload.wait_for_unit("postgresql.service")
              workload.succeed("test -f /var/lib/postgresql/17/PG_VERSION && grep -Fx 17 /var/lib/postgresql/17/PG_VERSION")
              workload.wait_for_unit("redis-immich.service")
              workload.succeed("jq -e '.res == \"pong\"' /tmp/response")
              workload.succeed("test -d /var/lib/immich")
              workload.succeed("env -i PATH=/nonexistent /etc/${readiness}")
              peer.fail("nc -z -w 2 workload 5432")
              peer.fail("nc -z -w 2 workload 6379")
            '';
        };
      };
    };
}

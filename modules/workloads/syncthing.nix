{
  inputs,
  computeIdentity,
  ...
}: let
  nixpkgs = inputs.nixpkgs;
  syncPort = 22000;
  module = {
    config,
    pkgs,
    ...
  }: {
    services.syncthing = {
      enable = true;
      dataDir = "/var/lib/syncthing";
      guiAddress = "127.0.0.1:8384";
      openDefaultPorts = false;
      overrideDevices = false;
      overrideFolders = false;
      settings.options = {
        globalAnnounceEnabled = false;
        localAnnounceEnabled = false;
        relaysEnabled = false;
        natEnabled = false;
        listenAddresses = ["tcp://0.0.0.0:${toString syncPort}" "quic://0.0.0.0:${toString syncPort}"];
      };
    };
    environment.etc."${computeIdentity.host}/readiness".source = pkgs.writeShellScript "syncthing-ready" ''
      set -euo pipefail
      # Incus VM agent exec is not a login shell: do not depend on PATH.
      ${pkgs.systemd}/bin/systemctl is-active --quiet syncthing.service
      ${pkgs.curl}/bin/curl -fsS --max-time 5 http://${config.services.syncthing.guiAddress}/ >/dev/null
    '';
    # The peer device IDs, folder membership, GUI password and Tailnet
    # enrollment are operator-owned runtime data, not image inputs.
    networking.firewall.interfaces.tailscale0 = {
      allowedTCPPorts = [syncPort];
      allowedUDPPorts = [syncPort];
    };
  };
in {
  perSystem = {
    system,
    lib,
    ...
  }:
    lib.mkIf (system == "x86_64-linux") {
      workloads.syncthing = {
        inherit nixpkgs module;
        test = {pkgs, ...}: {
          nodes = {
            workload = {
              imports = [module];
              documentation.enable = false;
              virtualisation.memorySize = 1024;
              virtualisation.cores = 2;
              environment.systemPackages = [pkgs.curl pkgs.jq pkgs.python3];
            };
            peer.environment.systemPackages = [pkgs.curl pkgs.netcat-openbsd];
          };
          testScript = {nodes, ...}: let
            service = nodes.workload.services.syncthing;
            port = lib.last (lib.splitString ":" service.guiAddress);
          in ''
            start_all()
            workload.wait_for_unit("syncthing.service")
            workload.wait_until_succeeds("curl -fsS --max-time 5 http://127.0.0.1:${port}/ >/tmp/response", timeout=180)
            peer.fail("curl -fsS --connect-timeout 2 --max-time 4 http://workload:${port}/")
            workload.wait_for_unit("syncthing-init.service")
            workload.succeed("ss -ltn | grep -F '127.0.0.1:${port}'")
            workload.succeed("test -d /var/lib/syncthing && test -s /var/lib/syncthing/.config/syncthing/config.xml")
            # Defaults templates are not actual replication folders.
            workload.succeed("python3 -c 'import xml.etree.ElementTree as E; r=E.parse(\"/var/lib/syncthing/.config/syncthing/config.xml\").getroot(); print(\"folders\", [f.attrib for f in r.findall(\"./folder\")]); print(\"defaults\", len(r.findall(\"./defaults/folder\"))); assert not r.findall(\"./folder\"); assert len(r.findall(\"./device\")) <= 1; o=r.find(\"options\"); assert all(o.findtext(k)==\"false\" for k in [\"globalAnnounceEnabled\",\"localAnnounceEnabled\",\"relaysEnabled\",\"natEnabled\"])'")
            workload.succeed("env -i PATH=/nonexistent /etc/${computeIdentity.host}/readiness")
            peer.fail("nc -z -w 2 workload ${toString syncPort}")
          '';
        };
      };
    };
}

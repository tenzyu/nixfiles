{config, ...}: let
  computeNetwork = config.local.compute.network;
  endpoint = computeNetwork.endpoints.preview-gateway;
in {
  flake.modules.nixos.preview-gateway = {
    config,
    lib,
    pkgs,
    ...
  }: let
    lab = computeNetwork.bridges.incus-lab;
    inherit (config.local.previewGateway) stateName;
    cfg = pkgs.writeText "preview-gateway.json" (builtins.toJSON {
      admin = {
        listen = "unix//run/${stateName}/admin.sock|0600";
        config.persist = false;
      };
      apps.http.servers.preview = {
        listen = [endpoint.authority];
        automatic_https.disable = true;
        routes = [
          {
            "@id" = "preview-default";
            handle = [
              {
                handler = "static_response";
                status_code = 404;
                body = "No approved preview at this path";
              }
            ];
          }
        ];
      };
    });
  in {
    options.local.previewGateway.stateName = lib.mkOption {
      type = lib.types.strMatching "[A-Za-z0-9][A-Za-z0-9_.-]*";
      default = "preview-gateway";
      description = "Name of the runtime and state directories used by Caddy.";
    };

    config = lib.mkIf config.local.features.preview-gateway.enable {
      # Native Caddy API owns ephemeral routes. No application registry,
      # no wildcard listener, no delegated daemon admin or public tunnel.
      systemd.services.preview-gateway = {
        description = "Private ephemeral HTTP preview gateway";
        wantedBy = ["multi-user.target"];
        after = ["network.target"];
        serviceConfig = {
          ExecStart = "${lib.getExe pkgs.caddy} run --config ${cfg}";
          DynamicUser = true;
          RuntimeDirectory = stateName;
          RuntimeDirectoryMode = "0700";
          StateDirectory = stateName;
          Environment = ["XDG_DATA_HOME=/var/lib/${stateName}" "XDG_CONFIG_HOME=/var/lib/${stateName}"];
          NoNewPrivileges = true;
          ProtectSystem = "strict";
          ProtectHome = true;
          PrivateTmp = true;
          PrivateDevices = true;
          RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6"];
          CapabilityBoundingSet = "";
          # Bound the proxy's IP reach to the local listener and Incus
          # private bridges. This is not an agent-facing admin API.
          IPAddressDeny = "any";
          IPAddressAllow = ["localhost" lab.cidr];
          SocketBindDeny = "any";
          SocketBindAllow = ["ipv4:tcp:${toString endpoint.port}"];
          Restart = "on-failure";
        };
      };
    };
  };
}

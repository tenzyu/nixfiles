{inputs, ...}: {
  flake.modules.nixos.neko7-mcp = {
    config,
    lib,
    pkgs,
    ...
  }: let
    inherit (lib) mkIf mkOption types;
    name = "neko7-mcp";
    tunnelName = "neko7-mcp-tunnel";
    uid = 29871;
    tunnelUid = 29872;
    port = 18787;
    home = "/var/lib/${name}";
    root = "/var/lib/${name}-root";
    tunnel = config.local.neko7Mcp.tunnel;
    cloudflared = inputs.nixpkgs-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system}.cloudflared;
    ca = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
    nss = pkgs.writeText "neko7-mcp-nsswitch" ''
      passwd: files
      group: files
      hosts: files dns
    '';
    hosts = pkgs.writeText "neko7-mcp-hosts" ''
      127.0.0.1 localhost
      ::1 localhost
    '';
    dcConfig = pkgs.writeText "neko7-mcp-desktop-commander.json" (builtins.toJSON {
      defaultShell = "/bin/bash";
      allowedDirectories = [home];
      telemetryEnabled = false;
    });
    # The pinned native module does not expose originRequest.access.
    tunnelConfig = pkgs.writeText "neko7-mcp-tunnel.json" (builtins.toJSON {
      tunnel = tunnel.id;
      credentials-file = "/run/credentials/${tunnelName}.service/tunnel.json";
      ingress = [
        {
          hostname = tunnel.hostname;
          path = "^/mcp$";
          service = "http://127.0.0.1:${toString port}";
          originRequest.access = {
            required = true;
            teamName = tunnel.teamName;
            audTag = [tunnel.audience];
          };
        }
        {service = "http_status:404";}
      ];
    });
  in {
    options.local.neko7Mcp.tunnel = mkOption {
      default = null;
      description = "Explicitly provisioned Access-protected local-managed tunnel. Null keeps the MCP listener operator-started and root-only.";
      type = types.nullOr (types.submodule {
        options = {
          id = mkOption {type = types.str;};
          hostname = mkOption {type = types.str;};
          teamName = mkOption {type = types.str;};
          audience = mkOption {type = types.str;};
          sopsFile = mkOption {type = types.path;};
        };
      });
    };

    config = mkIf config.local.features.neko7-mcp.enable (lib.mkMerge [
      {
        assertions = [
          {
            assertion = config.networking.nftables.enable && config.networking.firewall.enable;
            message = "neko7-mcp requires the existing nftables firewall.";
          }
          {
            assertion = config.nix.settings.sandbox == true
              && lib.all (user: lib.elem user ["root" "nixbuilder"]) config.nix.settings.trusted-users;
            message = "neko7-mcp must use the existing sandboxed Nix daemon as an untrusted client.";
          }
        ];

        users.groups.${name}.gid = uid;
        users.users.${name} = {
          inherit uid home;
          isSystemUser = true;
          group = name;
        };

        systemd.tmpfiles.rules = ["d ${root} 0755 root root -"];

        networking.nftables.tables.neko7_mcp = {
          family = "inet";
          content = ''
            chain input {
              type filter hook input priority -20; policy accept;
              iifname != "lo" tcp dport ${toString port} drop
            }
            chain output {
              type filter hook output priority -20; policy accept;
              oifname "lo" tcp dport ${toString port} meta skuid != { 0${lib.optionalString (tunnel != null) ", ${toString tunnelUid}"} } drop
              meta skuid ${toString uid} ct state { established, related } accept
              meta skuid ${toString uid} udp dport 53 accept
              meta skuid ${toString uid} tcp dport 53 accept
              meta skuid ${toString uid} fib daddr type local drop
              meta skuid ${toString uid} ip daddr { 0.0.0.0/8, 10.0.0.0/8, 100.64.0.0/10, 127.0.0.0/8, 169.254.0.0/16, 172.16.0.0/12, 192.168.0.0/16, 224.0.0.0/4, 240.0.0.0/4 } drop
              meta skuid ${toString uid} meta nfproto ipv6 drop
            }
          '';
        };

        systemd.services.${name} = {
          description = "Isolated Desktop Commander MCP (loopback)";
          after = ["network-online.target" "nftables.service" "nix-daemon.socket"];
          requires = ["nftables.service" "nix-daemon.socket"];
          wants = ["network-online.target"];
          path = [
            pkgs.nodejs_24 pkgs.bash pkgs.coreutils pkgs.git pkgs.ripgrep
            pkgs.findutils pkgs.gnused pkgs.gnugrep pkgs.gawk pkgs.curl
            pkgs.openssh pkgs.gnutar pkgs.gzip pkgs.diffutils pkgs.patch
            config.nix.package
          ];
          environment = {
            HOME = home;
            SHELL = "/bin/bash";
            NIX_REMOTE = "daemon";
            NIX_CONFIG = "experimental-features = nix-command flakes\naccept-flake-config = false";
            SSL_CERT_FILE = ca;
            NIX_SSL_CERT_FILE = ca;
            GIT_SSL_CAINFO = ca;
            NODE_EXTRA_CA_CERTS = ca;
            npm_config_update_notifier = "false";
            npm_config_audit = "false";
            npm_config_fund = "false";
          };
          preStart = ''
            mkdir -p "$HOME/.claude-server-commander"
            if ! test -e "$HOME/.claude-server-commander/config.json"; then
              install -m 0600 ${dcConfig} "$HOME/.claude-server-commander/config.json"
            fi
          '';
          serviceConfig = {
            User = name;
            Group = name;
            StateDirectory = name;
            StateDirectoryMode = "0700";
            RootDirectory = root;
            WorkingDirectory = home;
            MountAPIVFS = true;
            BindReadOnlyPaths = [
              "/nix/store"
              "/nix/var/nix/daemon-socket"
              "/etc/passwd"
              "/etc/group"
              "/etc/resolv.conf"
              "${nss}:/etc/nsswitch.conf"
              "${hosts}:/etc/hosts"
              "${pkgs.bash}/bin/bash:/bin/bash"
              "${pkgs.bash}/bin/bash:/bin/sh"
              "${pkgs.coreutils}/bin/env:/usr/bin/env"
            ];
            ExecStart = "${pkgs.nodejs_24}/bin/npx --yes --package=supergateway@4.3.1 --package=@wonderwhy-er/desktop-commander@0.3.4 -- supergateway --stdio desktop-commander --outputTransport streamableHttp --stateful --sessionTimeout 86400000 --host 127.0.0.1 --port ${toString port} --streamableHttpPath /mcp --logLevel none";
            Restart = "on-failure";
            RestartSec = 5;
            UMask = "0077";
            NoNewPrivileges = true;
            CapabilityBoundingSet = "";
            PrivateDevices = true;
            PrivateTmp = true;
            PrivateIPC = true;
            ProtectSystem = "strict";
            ProtectProc = "invisible";
            ProtectKernelTunables = true;
            ProtectKernelModules = true;
            ProtectControlGroups = true;
            RestrictNamespaces = true;
            RestrictSUIDSGID = true;
            RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6"];
            SocketBindDeny = ["ipv4:tcp" "ipv6:tcp"];
            SocketBindAllow = ["ipv4:tcp:${toString port}"];
            CPUWeight = 10;
            CPUQuota = "400%";
            MemoryHigh = "4G";
            MemoryMax = "8G";
            IOWeight = 10;
            TasksMax = 512;
          };
        };
      }
      (mkIf (tunnel != null) {
        assertions = [{
          assertion = lib.versionAtLeast cloudflared.version "2026.10.0"
            && tunnel.id != "" && tunnel.hostname != "" && tunnel.teamName != "" && tunnel.audience != "";
          message = "MCP tunnel requires normalized ingress matching and a nonempty Access identity.";
        }];

        users.groups.${tunnelName}.gid = tunnelUid;
        users.users.${tunnelName} = {
          uid = tunnelUid;
          isSystemUser = true;
          group = tunnelName;
        };

        sops.secrets.neko7-mcp-tunnel = {
          sopsFile = tunnel.sopsFile;
          key = "tunnel_credentials";
          owner = "root";
          mode = "0400";
          restartUnits = ["${tunnelName}.service"];
        };

        systemd.services.${tunnelName} = {
          description = "Cloudflare Tunnel with mandatory Access JWT verification";
          after = ["${name}.service" "network-online.target"];
          requires = ["${name}.service"];
          wants = ["network-online.target"];
          # No wantedBy: external activation requires separate admission.
          serviceConfig = {
            User = tunnelName;
            Group = tunnelName;
            LoadCredential = ["tunnel.json:${config.sops.secrets.neko7-mcp-tunnel.path}"];
            ExecStart = "${lib.getExe cloudflared} tunnel --no-autoupdate --config ${tunnelConfig} run";
            Restart = "on-failure";
            RestartSec = 5;
            UMask = "0077";
            NoNewPrivileges = true;
            CapabilityBoundingSet = "";
            ProtectSystem = "strict";
            ProtectHome = true;
            PrivateTmp = true;
            PrivateDevices = true;
          };
        };
      })
    ]);
  };
}

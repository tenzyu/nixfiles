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
    seedName = "neko7-mcp-seed";
    uid = 29871;
    tunnelUid = 29872;
    proxyName = "neko7-mcp-proxy";
    proxyUid = 29873;
    endpointName = "neko7-mcp-private-interface";
    privateHost = "mcp.neko7.internal";
    privateAddress = "10.254.0.1";
    privatePort = 18788;
    port = 18787;
    home = "/var/lib/${name}";
    root = "/var/lib/${name}-root";
    volume = "/var/lib/${name}-volume";
    image = "/var/lib/${name}-storage.img";
    volumeUnit = "var-lib-neko7\\x2dmcp\\x2dvolume.mount";
    rootUnit = "var-lib-neko7\\x2dmcp\\x2droot.mount";
    homeUnit = "var-lib-neko7\\x2dmcp.mount";
    storageUnits = [rootUnit homeUnit];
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
    npmLock = builtins.fromJSON (builtins.readFile ./_internal/neko7-mcp-package-lock.json);
    lockedModules = pkgs.importNpmLock.buildNodeModules {
      nodejs = pkgs.nodejs_24;
      package = npmLock.packages."" // {
        name = "neko7-mcp-runtime";
        version = "1.0.0";
        private = true;
      };
      packageLock = npmLock;
      # No telemetry installers or unpinned browser downloads.
      derivationArgs.npmRebuildFlags = ["--ignore-scripts"];
    };
    runtime = pkgs.writeShellScript "neko7-mcp-start" ''
      export PATH="${lib.makeBinPath [
        pkgs.nodejs_24 pkgs.bash pkgs.coreutils pkgs.git pkgs.ripgrep
        pkgs.findutils pkgs.gnused pkgs.gnugrep pkgs.gawk pkgs.curl
        pkgs.openssh pkgs.gnutar pkgs.gzip pkgs.diffutils pkgs.patch
        pkgs.inetutils config.nix.package
      ]}"
      export SSL_CERT_FILE="${ca}" NIX_SSL_CERT_FILE="${ca}"
      export GIT_SSL_CAINFO="${ca}" NODE_EXTRA_CA_CERTS="${ca}"
      mkdir -p "$HOME/.claude-server-commander"
      if ! test -e "$HOME/.claude-server-commander/config.json"; then
        install -m 0600 ${dcConfig} "$HOME/.claude-server-commander/config.json"
      fi
      export PATH="${lockedModules}/node_modules/.bin:$PATH"
      exec ${lockedModules}/node_modules/.bin/supergateway \
        --stdio desktop-commander --outputTransport streamableHttp \
        --stateful --sessionTimeout 86400000 --host 127.0.0.1 \
        --port ${toString port} --streamableHttpPath /mcp --logLevel none
    '';
    # Private hostname routing is controlled by Cloudflare Gateway, not ingress.
    tunnelConfig = pkgs.writeText "neko7-mcp-tunnel.json" (builtins.toJSON {
      tunnel = tunnel.id;
      credentials-file = "/run/credentials/${tunnelName}.service/tunnel.json";
      ingress = [{service = "http_status:404";}];
    });
    proxyConfig = pkgs.writeText "neko7-mcp.Caddyfile" ''
      {
        admin off
        auto_https off
        persist_config off
      }
      http://${privateHost}:${toString privatePort} {
        bind ${privateAddress}
        @authorized {
          path /mcp
          header Authorization "Bearer {$MCP_TOKEN}"
        }
        handle @authorized {
          reverse_proxy 127.0.0.1:${toString port} {
            header_up -Authorization
            header_up Host 127.0.0.1:${toString port}
            flush_interval -1
          }
        }
        handle {
          header WWW-Authenticate "Bearer"
          respond 401
        }
      }
    '';
    proxyStart = pkgs.writeShellScript "neko7-mcp-proxy-start" ''
      set -eu
      MCP_TOKEN="$(cat "$CREDENTIALS_DIRECTORY/bearer")"
      if ! [[ "$MCP_TOKEN" =~ ^[0-9a-f]{64}$ ]]; then
        echo "Invalid MCP upstream credential format" >&2
        exit 1
      fi
      export MCP_TOKEN
      exec ${lib.getExe pkgs.caddy} run --config ${proxyConfig} --adapter caddyfile
    '';
  in {
    options.local.neko7Mcp.tunnel = mkOption {
      default = null;
      description = "Explicitly provisioned private-only Cloudflare tunnel. Null keeps the MCP listener operator-started and root-only.";
      type = types.nullOr (types.submodule {
        options = {
          id = mkOption {type = types.str;};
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
        ];

        users.groups.${name}.gid = uid;
        users.users.${name} = {
          inherit uid home;
          isSystemUser = true;
          group = name;
        };

        # The private store is writable only by this execution identity.
        # Its parent directories remain root-owned.
        systemd.tmpfiles.rules = [
          "d ${root} 0755 root root -"
          "d ${root}/nix 0755 root root -"
          "d ${root}/nix/store 0755 ${name} ${name} -"
          "d ${root}/nix/var 0755 root root -"
          "d ${root}/nix/var/nix 0700 ${name} ${name} -"
          "d ${home} 0700 ${name} ${name} -"
        ];

        networking.nftables.tables.neko7_mcp = {
          family = "inet";
          content = ''
            chain input {
              type filter hook input priority -20; policy accept;
              iifname != "lo" tcp dport ${toString port} drop
              ${lib.optionalString (tunnel != null) ''
                iifname != "lo" ip daddr ${privateAddress} drop
              ''}
            }
            chain output {
              type filter hook output priority -20; policy accept;
              oifname "lo" tcp dport ${toString port} meta skuid != { 0${lib.optionalString (tunnel != null) ", ${toString proxyUid}"} } drop
              ${lib.optionalString (tunnel != null) ''
                # Only the connector (and root for acceptance) can reach the
                # private listener. The connector cannot bypass the proxy.
                ip daddr ${privateAddress} tcp dport ${toString privatePort} meta skuid != { 0, ${toString tunnelUid} } drop
                meta skuid ${toString proxyUid} ct state { established, related } accept
                meta skuid ${toString proxyUid} ip daddr 127.0.0.1 tcp dport ${toString port} accept
                meta skuid ${toString proxyUid} drop
                meta skuid ${toString tunnelUid} ct state { established, related } accept
                meta skuid ${toString tunnelUid} ip daddr ${privateAddress} tcp dport ${toString privatePort} accept
                meta skuid ${toString tunnelUid} udp dport 53 accept
                meta skuid ${toString tunnelUid} tcp dport 53 accept
                meta skuid ${toString tunnelUid} fib daddr type local drop
                meta skuid ${toString tunnelUid} ip daddr { 0.0.0.0/8, 10.0.0.0/8, 100.64.0.0/10, 127.0.0.0/8, 169.254.0.0/16, 172.16.0.0/12, 192.168.0.0/16, 224.0.0.0/4, 240.0.0.0/4 } drop
                meta skuid ${toString tunnelUid} meta nfproto ipv6 drop
              ''}
              meta skuid ${toString uid} ct state { established, related } accept
              meta skuid ${toString uid} udp dport 53 accept
              meta skuid ${toString uid} tcp dport 53 accept
              meta skuid ${toString uid} fib daddr type local drop
              meta skuid ${toString uid} ip daddr { 0.0.0.0/8, 10.0.0.0/8, 100.64.0.0/10, 127.0.0.0/8, 169.254.0.0/16, 172.16.0.0/12, 192.168.0.0/16, 224.0.0.0/4, 240.0.0.0/4 } drop
              meta skuid ${toString uid} meta nfproto ipv6 drop
            }
          '';
        };

        # A shared capacity limit for all persistent MCP data, on demand.
        systemd.mounts = [
          {
            what = image;
            where = volume;
            type = "ext4";
            options = "loop,nosuid,nodev";
          }
          {
            what = "${volume}/root";
            where = root;
            type = "none";
            options = "bind";
            bindsTo = [volumeUnit];
            after = [volumeUnit];
          }
          {
            what = "${volume}/home";
            where = home;
            type = "none";
            options = "bind";
            bindsTo = [volumeUnit];
            after = [volumeUnit];
          }
        ];
        systemd.services.${seedName} = {
          description = "Seed the isolated MCP Nix runtime";
          before = ["${name}.service"];
          after = ["nix-daemon.socket" "systemd-tmpfiles-setup.service"] ++ storageUnits;
          requires = ["nix-daemon.socket"] ++ storageUnits;
          path = [config.nix.package pkgs.coreutils];
          environment = {
            HOME = "/var/empty";
            XDG_CONFIG_HOME = "/var/empty";
            XDG_CACHE_HOME = "${root}/nix/var/nix";
            NIX_CONFIG = "experimental-features = nix-command flakes\naccept-flake-config = false\nbuild-users-group =";
          };
          script = ''
            # Never silently seed the unmounted, previous storage directories.
            ${pkgs.util-linux}/bin/mountpoint -q ${root}
            ${pkgs.util-linux}/bin/mountpoint -q ${home}
            nix copy --from daemon --to 'local?root=${root}' --no-check-sigs ${runtime}
            mkdir -p ${root}/nix/var/nix/gcroots
            ln -sfn ${runtime} ${root}/nix/var/nix/gcroots/neko7-mcp-runtime
          '';
          serviceConfig = {
            Type = "oneshot";
            User = name;
            Group = name;
            UMask = "0077";
            NoNewPrivileges = true;
            CapabilityBoundingSet = "";
            ProtectSystem = "strict";
            ProtectHome = true;
            PrivateTmp = true;
            PrivateDevices = true;
            PrivateNetwork = true;
            ProtectProc = "invisible";
            ReadWritePaths = ["${root}/nix/store" "${root}/nix/var/nix"];
            TimeoutStartSec = "15min";
          };
        };

        systemd.services.${name} = {
          description = "Isolated Desktop Commander MCP (loopback)";
          restartIfChanged = false;
          after = ["network-online.target" "nftables.service" "${seedName}.service"] ++ storageUnits;
          requires = ["nftables.service" "${seedName}.service"] ++ storageUnits;
          bindsTo = storageUnits;
          wants = ["network-online.target"];
          environment = {
            HOME = home;
            SHELL = "/bin/bash";
            NIX_REMOTE = "local";
            # Single-user store inside the OS sandbox; no host daemon socket.
            NIX_CONFIG = "experimental-features = nix-command flakes\naccept-flake-config = false\nsandbox = false\nbuild-users-group =\nmax-jobs = 2\ncores = 4";
            npm_config_update_notifier = "false";
            npm_config_audit = "false";
            npm_config_fund = "false";
          };
          serviceConfig = {
            User = name;
            Group = name;
            StateDirectory = name;
            StateDirectoryMode = "0700";
            RootDirectory = root;
            WorkingDirectory = home;
            MountAPIVFS = true;
            ReadWritePaths = ["+/nix/store" "+/nix/var/nix"];
            BindReadOnlyPaths = [
              "/etc/passwd"
              "/etc/group"
              "/etc/resolv.conf"
              "${nss}:/etc/nsswitch.conf"
              "${hosts}:/etc/hosts"
              "${pkgs.bash}/bin/bash:/bin/bash"
              "${pkgs.bash}/bin/bash:/bin/sh"
              "${pkgs.coreutils}/bin/env:/usr/bin/env"
            ];
            ExecStart = "${runtime}";
            Restart = "on-failure";
            RestartSec = 5;
            UMask = "0077";
            NoNewPrivileges = true;
            CapabilityBoundingSet = "";
            PrivateDevices = true;
            PrivateTmp = "disconnected";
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
          assertion = builtins.match "[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}" tunnel.id != null;
          message = "MCP private tunnel requires a valid tunnel UUID.";
        }];

        users.groups.${tunnelName}.gid = tunnelUid;
        users.users.${tunnelName} = {
          uid = tunnelUid;
          isSystemUser = true;
          group = tunnelName;
        };

        networking.hosts.${privateAddress} = [privateHost];
        networking.networkmanager.unmanaged = ["interface-name:mcp0"];

        users.groups.${proxyName}.gid = proxyUid;
        users.users.${proxyName} = {
          uid = proxyUid;
          isSystemUser = true;
          group = proxyName;
        };

        # On-demand ownership of a dedicated dummy link. Never adopt or
        # delete a pre-existing interface.
        systemd.services.${endpointName} = {
          description = "MCP private endpoint address";
          path = [pkgs.iproute2];
          before = ["${proxyName}.service"];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            CapabilityBoundingSet = "CAP_NET_ADMIN";
            NoNewPrivileges = true;
          };
          script = ''
            if ip link show dev mcp0 >/dev/null 2>&1; then
              echo "Refusing to adopt existing mcp0" >&2
              exit 1
            fi
            ip link add mcp0 type dummy
            trap 'ip link del mcp0' EXIT
            ip addr add ${privateAddress}/32 dev mcp0
            ip link set mcp0 up
            trap - EXIT
          '';
          preStop = "ip link del mcp0";
        };

        sops.secrets.neko7-mcp-bearer = {
          sopsFile = tunnel.sopsFile;
          key = "upstream_bearer";
          format = "json";
          owner = "root";
          mode = "0400";
        };

        systemd.services.${proxyName} = {
          description = "Private MCP HTTP authentication proxy";
          restartIfChanged = false;
          after = ["${name}.service" "${endpointName}.service" "nftables.service"];
          requires = ["${name}.service" "${endpointName}.service" "nftables.service"];
          bindsTo = ["${name}.service" "${endpointName}.service" "nftables.service"];
          path = [pkgs.coreutils];
          environment = {
            XDG_CONFIG_HOME = "/run/${proxyName}";
            XDG_DATA_HOME = "/run/${proxyName}";
          };
          serviceConfig = {
            User = proxyName;
            Group = proxyName;
            RuntimeDirectory = proxyName;
            RuntimeDirectoryMode = "0700";
            LoadCredential = ["bearer:${config.sops.secrets.neko7-mcp-bearer.path}"];
            ExecStart = proxyStart;
            Restart = "on-failure";
            RestartSec = 5;
            UMask = "0077";
            NoNewPrivileges = true;
            CapabilityBoundingSet = "";
            ProtectSystem = "strict";
            ProtectHome = true;
            PrivateTmp = "disconnected";
            PrivateDevices = true;
            ProtectProc = "invisible";
            RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6"];
            SocketBindDeny = ["ipv4:tcp" "ipv6:tcp"];
            SocketBindAllow = ["ipv4:tcp:${toString privatePort}"];
            MemoryMax = "512M";
            TasksMax = 64;
          };
        };

        sops.secrets.neko7-mcp-tunnel = {
          sopsFile = tunnel.sopsFile;
          key = "tunnel_credentials";
          format = "json";
          owner = "root";
          mode = "0400";
        };

        systemd.services.${tunnelName} = {
          description = "Cloudflare private-only MCP Tunnel";
          restartIfChanged = false;
          after = ["${proxyName}.service" "network-online.target" "nftables.service"];
          requires = ["${proxyName}.service" "nftables.service"];
          bindsTo = ["${proxyName}.service" "nftables.service"];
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

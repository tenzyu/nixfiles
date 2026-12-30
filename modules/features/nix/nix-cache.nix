{
  inputs,
  computeNetwork,
  computeIdentity,
  ...
}: let
  endpoint = computeNetwork.endpoints.nix-cache;
  serverUrl = "${endpoint.url}/";
  serverPriority = 90;
  inherit (computeIdentity) keyName;
  signingUnit = "nix-cache-signing";
  keyDir = "/var/lib/${signingUnit}";
  enrollment = "/var/lib/nix-cache-client/nix.conf";
  cacheConfigRelative = "nix/nixfiles-cache.conf";
  cacheConfig = "/etc/${cacheConfigRelative}";
in {
  flake.modules.nixos.nix-cache-server = {
    config,
    lib,
    pkgs,
    ...
  }: let
    tailnet = config.services.tailscale.interfaceName;
    port = endpoint.port;
  in {
    config = lib.mkIf config.local.features.nix-cache-server.enable {
      environment.systemPackages = [
        (pkgs.writeShellApplication {
          name = "nixfiles-cache-key";
          runtimeInputs = [pkgs.systemd pkgs.coreutils];
          text = ''
            sudo systemctl start ${signingUnit}.service
            sudo cat ${keyDir}/public
          '';
        })
      ];
      assertions = [
        {
          assertion = config.services.tailscale.enable && config.networking.firewall.enable && config.networking.nftables.enable;
          message = "The private Nix cache requires Tailscale and the native nftables firewall.";
        }
        {
          assertion = endpoint.bind == "tailnet" && config.systemd.sockets.harmonia.socketConfig.ListenStream == "0.0.0.0:${toString port}";
          message = "The cache listener must match the declared endpoint and ingress policy.";
        }
      ];
      services.harmonia.cache = {
        enable = true;
        signKeyPaths = ["${keyDir}/secret"];
        settings = {
          bind = "0.0.0.0:${toString port}";
          workers = 4;
          priority = serverPriority;
          enable_compression = true;
        };
      };
      # Keep key material outside the store. Do not rotate an existing key.
      systemd.services.${signingUnit} = {
        description = "Provision the private Nix cache signing identity";
        wantedBy = ["multi-user.target"];
        before = ["harmonia.service"];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          StateDirectory = signingUnit;
          StateDirectoryMode = "0700";
          UMask = "0077";
          ProtectSystem = "strict";
          ProtectHome = true;
          PrivateTmp = true;
          NoNewPrivileges = true;
        };
        path = [config.nix.package pkgs.coreutils pkgs.diffutils];
        script = ''
          set -eu
          cd "${keyDir}"
          if [ ! -s secret ]; then
            if [ -e secret ] || [ -e public ]; then
              echo "Incomplete cache identity; restore the original secret." >&2
              exit 1
            fi
            tmp=$(mktemp .secret.XXXXXX)
            trap 'rm -f "$tmp"' EXIT
            nix --extra-experimental-features nix-command key generate-secret --key-name ${keyName} > "$tmp"
            mv -T "$tmp" secret
          fi
          chmod 0600 secret
          tmp=$(mktemp .public.XXXXXX)
          trap 'rm -f "$tmp"' EXIT
          nix --extra-experimental-features nix-command key convert-secret-to-public < secret > "$tmp"
          if [ -e public ] && ! cmp -s "$tmp" public; then
            echo "Cache identity changed; explicit key rotation required." >&2
            exit 1
          fi
          mv -T "$tmp" public
        '';
      };
      systemd.services.harmonia = {
        requires = ["${signingUnit}.service"];
        after = ["${signingUnit}.service"];
      };
      # No uplink exposure, even if another firewall table accepts traffic.
      # A separate input chain also protects against trusted bridge interfaces.
      networking.firewall.interfaces.${tailnet}.allowedTCPPorts = [port];
      networking.nftables.tables.nix_cache_ingress = {
        family = "inet";
        content = ''
          chain input {
            type filter hook input priority -11; policy accept;
            iifname "lo" return
            iifname ${builtins.toJSON tailnet} return
            tcp dport ${toString port} drop
          }
        '';
      };
    };
  };

  flake.modules.nixos.nix-cache-client = {
    config,
    lib,
    pkgs,
    ...
  }: let
    selector = config.services.selector4nix.settings;
    proxyUrl = "http://${selector.server.ip}:${toString selector.server.port}/";
    publicCaches = lib.unique (config.nix.settings.substituters ++ (config.nix.settings.extra-substituters or []));
  in {
    imports = [
      (import "${inputs.selector4nix}/nix/modules/nixos.nix" {
        withSystem = throw "Use the pinned static selector4nix release package";
      })
    ];
    config = lib.mkIf config.local.features.nix-cache-client.enable {
      boot.initrd.systemd.services = lib.mkIf config.preservation.enable {
        check-state.script = lib.mkAfter ''
          require_file ${lib.escapeShellArg enrollment}
        '';
      };
      preservation.preserveAt.nix-cache-client = lib.mkIf config.preservation.enable {
        persistentStoragePath = "/persist";
        directories = [
          {
            directory = builtins.dirOf enrollment;
            inInitrd = true;
          }
        ];
      };

      assertions = [
        {
          assertion = selector.server.ip == "127.0.0.1";
          message = "The cache resolver must listen only on IPv4 loopback.";
        }
      ];
      # Enrollment is explicit, so initial deployment has no new cache
      # dependency and no unauthenticated key discovery over HTTP.
      nix.extraOptions = ''
        !include ${enrollment}
      '';
      # Static topology follows the active generation. Only a root-owned,
      # authenticated enrollment enables this include.
      environment.etc.${cacheConfigRelative}.text = ''
        extra-substituters = ${proxyUrl}?priority=${toString selector.cache_info.priority} ${serverUrl}?priority=${toString serverPriority}
      '';
      # Native nix-daemon watches nix.conf itself. Include the additional
      # generated configuration in the same generation restart contract.
      systemd.services.nix-daemon.restartTriggers = [
        config.environment.etc.${cacheConfigRelative}.source
      ];
      environment.systemPackages = [
        (pkgs.writeShellApplication {
          name = "nixfiles-cache-trust";
          runtimeInputs = [pkgs.curl pkgs.coreutils pkgs.gnugrep pkgs.systemd];
          text =
            ''
              enrollment=${lib.escapeShellArg enrollment}
              cache_config=${lib.escapeShellArg cacheConfig}
              key_name=${lib.escapeShellArg keyName}
              server_url=${lib.escapeShellArg serverUrl}
              proxy_url=${lib.escapeShellArg proxyUrl}
              root_bash=${pkgs.bash}/bin/bash
              lock_command=${pkgs.util-linux}/bin/flock
            ''
            + builtins.readFile ./_nix-cache/cache-trust.sh;
        })
      ];
      services.selector4nix = {
        enable = true;
        package = pkgs.selector4nix;
        configureSubstituter = "keep";
        enablePersistentCaching = false;
        logLevel = "warn";
        settings = {
          server = {
            ip = "127.0.0.1";
            port = 5496;
          };
          network = {
            nar_info_timeout_secs = 8;
            tolerance_msecs = 10;
            # Harmonia Range is uncompressed; prefer full zstd streams.
            chunked_streaming = false;
          };
          proxy = {
            rewrite_to_target = "upstream";
            resolution_policy = "preference";
          };
          cache_info.priority = 10;
          cache = {
            nar_info_ttl_secs = 30;
            nar_file_ttl_secs = 30;
          };
          substituters =
            (map (url: {
                inherit url;
                priority = 40;
              })
              publicCaches)
            ++ [
              {
                url = serverUrl;
                priority = 50;
              }
            ];
        };
      };
      systemd.services.selector4nix.unitConfig.ConditionPathExists = enrollment;
    };
  };
}

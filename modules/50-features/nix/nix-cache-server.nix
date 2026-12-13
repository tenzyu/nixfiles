{...}: {
  flake.modules.nixos.nix-cache-server = {
    config,
    lib,
    pkgs,
    ...
  }: let
    keyDir = "/var/lib/nix-cache-signing";
    tailnet = config.services.tailscale.interfaceName;
    port = 5000;
  in {
    config = lib.mkIf config.local.features.nix-cache-server.enable {
      assertions = [{
        assertion = config.services.tailscale.enable && config.networking.firewall.enable && config.networking.nftables.enable;
        message = "The private Nix cache requires Tailscale and the native nftables firewall.";
      }];
      services.harmonia.cache = {
        enable = true;
        signKeyPaths = ["${keyDir}/secret"];
        settings = {
          bind = "0.0.0.0:${toString port}";
          workers = 4;
          priority = 90;
          enable_compression = true;
        };
      };
      # Keep key material outside the store. Do not rotate an existing key.
      systemd.services.nix-cache-signing = {
        description = "Provision the private Nix cache signing identity";
        wantedBy = ["multi-user.target"];
        before = ["harmonia.service"];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          StateDirectory = "nix-cache-signing";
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
            nix --extra-experimental-features nix-command key generate-secret --key-name neko7-cache-1 > "$tmp"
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
        requires = ["nix-cache-signing.service"];
        after = ["nix-cache-signing.service"];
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
}

{config, ...}: let
  port = config.networking.hosts.neko7.endpoints.kernel-notify.port;
in {
  configurations.nixos.neko7.module = {
    config,
    pkgs,
    ...
  }: let
    mounts = import ../../../scripts/kernel/cache.nix;
    public = (builtins.fromJSON (builtins.readFile ../../50-features/nix/_internal/shared-caches.json)).tenzyu;
    tailnet = config.services.tailscale.interfaceName;
    queue = "/run/neko5-kernel-queue";
    trigger = {
      DynamicUser = true;
      SupplementaryGroups = ["neko5-kernel-queue"];
      ReadWritePaths = [queue];
      NoNewPrivileges = true;
      ProtectHome = true;
      CapabilityBoundingSet = "";
    };
    state = "/var/lib/neko5-kernel";
  in {
    # The name and marker select readers only. Even a forged request gets
    # public objects with no write permission for the build user.
    nix.settings.pre-build-hook = toString (pkgs.writeShellScript "neko5-seed" ''
      [[ $1 == /nix/store/*-linux-zen-*.drv && -n ''${2:-} ]] || exit 0
      ${pkgs.gnugrep}/bin/grep -Fq ${mounts.wire} "$1" || exit 0
      [[ -r ${state}/shared/index ]] || exit 0
      printf 'extra-sandbox-paths\n${mounts.shared}=%s\n\n' "${state}/shared"
      previous=$(${pkgs.coreutils}/bin/readlink -e ${state}/public-kcache) || exit 0
      [[ $previous =~ ^/nix/store/[a-z0-9]{32}-linux-zen-[0-9.]+-kcache$ ]] || exit 0
      printf 'extra-sandbox-paths\n${mounts.wire}=%s\n\n' "$previous"
    '');

    users.groups.neko5-kernel-queue = {};
    systemd.tmpfiles.rules = ["d ${queue} 0770 root neko5-kernel-queue -"];

    # Consume before resolving main. PathExists rechecks on exit so a push
    # during a build schedules one more reconciliation.
    systemd.paths.neko5-kernel = {
      wantedBy = ["multi-user.target"];
      pathConfig.PathExists = "${queue}/pending";
    };

    systemd.services.neko5-kernel-notify = {
      wantedBy = ["multi-user.target"];
      serviceConfig =
        trigger
        // {
          Type = "oneshot";
          ExecStart = "${pkgs.coreutils}/bin/mkdir -p ${queue}/pending";
        };
    };

    networking.firewall.interfaces.${tailnet}.allowedTCPPorts = [port];
    networking.nftables.tables.kernel_notify = {
      family = "inet";
      content = ''
        chain input {
          type filter hook input priority -11; policy accept;
          iifname != ${builtins.toJSON tailnet} tcp dport ${toString port} drop
        }
      '';
    };

    systemd.sockets.neko5-kernel-hook = {
      wantedBy = ["sockets.target"];
      socketConfig = {
        ListenStream = "0.0.0.0:${toString port}";
        Accept = true;
        MaxConnections = 8;
      };
    };
    systemd.services."neko5-kernel-hook@" = {
      path = [config.services.tailscale.package];
      serviceConfig =
        trigger
        // {
          StandardInput = "socket";
          StandardOutput = "journal";
          RuntimeMaxSec = "15s";
          ExecStart = "${pkgs.python3}/bin/python3 ${../../../scripts/ci/kernel_hook.py} ${queue}/pending";
        };
    };

    systemd.services.neko5-kernel = {
      description = "Realise the neko5 kernel from tenzyu/nixfiles main";
      after = ["network-online.target" "nix-daemon.socket"];
      wants = ["network-online.target"];
      path = [config.nix.package pkgs.gitMinimal pkgs.coreutils pkgs.bash pkgs.python3];
      environment = {
        NIX_REMOTE = "daemon";
        GIT_TERMINAL_PROMPT = "0";
        HOME = state;
        KERNEL_CORES = toString mounts.cores;
        SEED_URL = public.url;
        SEED_KEY = public.key;
        SEED_CODEC = "${../../../scripts/kernel/seed.py}";
      };
      preStart = "if [[ -d ${queue}/pending ]]; then rmdir ${queue}/pending; fi";
      script = builtins.readFile ../../../scripts/ci/produce-kernel.sh;
      serviceConfig =
        trigger
        // {
          Type = "oneshot";
          UMask = "0022";
          StateDirectory = "neko5-kernel";
          WorkingDirectory = state;
          TimeoutStartSec = "4h";
          PrivateTmp = true;
          ProtectSystem = "strict";
        };
    };
  };
}

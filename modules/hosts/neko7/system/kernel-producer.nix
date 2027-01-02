{
  config,
  flakeConfig,
  self,
  pkgs,
  ...
}: let
  inherit (self.lib) cacheProducer;
  mounts = self.lib.kernelCacheMounts;
  port = flakeConfig.networking.hosts.neko7.endpoints.kernel-notify.port;
  tailnet = config.services.tailscale.interfaceName;
  queue = "/run/neko5-kernel-queue";
  hook = builtins.path {
    path = cacheProducer.hook;
    name = "kernel_hook.py";
  };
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
  nix.settings.pre-build-hook = toString (pkgs.writeShellScript "neko5-seed" ''
    [[ $1 == /nix/store/*-linux-zen-*.drv && -n ''${2:-} ]] || exit 0
    ${pkgs.gnugrep}/bin/grep -Fq ${mounts.wire} "$1" || exit 0
    [[ -r ${state}/shared/index ]] || exit 0
    printf 'extra-sandbox-paths\n${mounts.shared}=%s\n\n' "${state}/shared"
    previous=$(${pkgs.coreutils}/bin/readlink -e ${state}/current-kcache) || exit 0
    [[ $previous =~ ${mounts.kcachePattern} ]] || exit 0
    printf 'extra-sandbox-paths\n${mounts.wire}=%s\n\n' "$previous"
  '');

  users.groups.neko5-kernel-queue = {};
  systemd.tmpfiles.rules = ["d ${queue} 0770 root neko5-kernel-queue -"];

  # One marker per revision. systemd rechecks the glob after every build.
  systemd.paths.neko5-kernel = {
    wantedBy = ["multi-user.target"];
    pathConfig.PathExistsGlob = "${queue}/pending*";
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
        ExecStart = "${pkgs.python3}/bin/python3 ${hook} ${queue}";
      };
  };

  systemd.services.neko5-kernel = {
    description = "Realise patched packages for neko5 from tenzyu/nixfiles main";
    # A switch must not interrupt a build after it consumes its queue marker.
    restartIfChanged = false;
    after = ["network-online.target" "nix-daemon.socket"];
    wants = ["network-online.target"];
    path = [config.nix.package pkgs.gitMinimal pkgs.jq pkgs.coreutils pkgs.bash pkgs.python3];
    environment = {
      KERNEL_QUEUE = queue;
      NIX_REMOTE = "daemon";
      GIT_TERMINAL_PROMPT = "0";
      HOME = state;
      KERNEL_CORES = toString mounts.cores;
      SEED_CODEC = "${self.lib.kernelSeed}";
    };
    inherit (cacheProducer) script;
    serviceConfig =
      trigger
      // {
        # Complete the start job at exec. The path unit rechecks on process exit.
        Type = "exec";
        UMask = "0022";
        StateDirectory = "neko5-kernel";
        WorkingDirectory = state;
        RuntimeMaxSec = "4h";
        PrivateTmp = true;
        ProtectSystem = "strict";
      };
  };
}

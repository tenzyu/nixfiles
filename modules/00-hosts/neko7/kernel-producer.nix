{...}: {
  configurations.nixos.neko7.module = {config, pkgs, ...}: let
    mounts = import ../../../scripts/kernel/cache.nix;
    public = (builtins.fromJSON (builtins.readFile ../../50-features/nix/_internal/shared-caches.json)).tenzyu;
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

    systemd.timers.neko5-kernel = {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnBootSec = "2min";
        OnUnitInactiveSec = "3min";
      };
    };

    systemd.services.neko5-kernel = {
      description = "Realise the neko5 kernel from tenzyu/nixfiles main";
      after = ["network-online.target" "nix-daemon.socket"];
      wants = ["network-online.target"];
      path = [config.nix.package pkgs.gitMinimal pkgs.curl pkgs.coreutils pkgs.bash pkgs.python3];
      environment = {
        NIX_REMOTE = "daemon";
        GIT_TERMINAL_PROMPT = "0";
        HOME = state;
        KERNEL_CORES = toString mounts.cores;
        SEED_URL = public.url;
        SEED_KEY = public.key;
        SEED_CODEC = "${../../../scripts/kernel/seed.py}";
      };
      script = builtins.readFile ../../../scripts/ci/produce-kernel.sh;
      serviceConfig = {
        Type = "oneshot";
        DynamicUser = true;
        UMask = "0022";
        StateDirectory = "neko5-kernel";
        WorkingDirectory = state;
        TimeoutStartSec = "4h";
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectHome = true;
        ProtectSystem = "strict";
        CapabilityBoundingSet = "";
      };
    };
  };
}

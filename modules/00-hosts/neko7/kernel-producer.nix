{...}: {
  configurations.nixos.neko7.module = {config, pkgs, ...}: let
    state = "/var/lib/neko5-kernel";
  in {
    # Expose only the previous successful main output. Never mount the
    # producer's writable state or follow a link outside the store.
    nix.settings.pre-build-hook = toString (pkgs.writeShellScript "neko5-seed" ''
      [[ $1 == /nix/store/*-linux-zen-*.drv && -n ''${2:-} ]] || exit 0
      ${pkgs.gnugrep}/bin/grep -Fq /neko5-seed "$1" || exit 0
      previous=$(${pkgs.coreutils}/bin/readlink -e ${state}/result-kcache) || exit 0
      [[ $previous =~ ^/nix/store/[a-z0-9]{32}-linux-zen-[0-9.]+-kcache$ ]] || exit 0
      printf 'extra-sandbox-paths\n/neko5-seed=%s\n\n' "$previous"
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
      path = [config.nix.package pkgs.gitMinimal pkgs.coreutils pkgs.bash];
      environment = {
        NIX_REMOTE = "daemon";
        GIT_TERMINAL_PROMPT = "0";
        HOME = state;
      };
      script = builtins.readFile ../../../scripts/ci/produce-kernel.sh;
      serviceConfig = {
        Type = "oneshot";
        DynamicUser = true;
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

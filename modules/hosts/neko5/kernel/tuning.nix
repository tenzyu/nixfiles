{self, ...}: {
  flake.modules.nixos.neko5-hardware = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.neko5-hardware.enable {
      # Comet Lake VDEnc needs HuC for VBR. Leave GuC submission disabled.
      boot.kernelParams = lib.mkAfter [
        "preempt=full"
        "intel_pstate=disable"
        "i915.enable_guc=2"
        "rcu_nocbs=all"
        "rcutree.enable_rcu_lazy=0"
      ];

      services.udev.extraRules = ''
        ACTION=="add|change", SUBSYSTEM=="block", ENV{DEVTYPE}=="disk", KERNEL=="nvme[0-9]*n[0-9]*", ATTR{queue/scheduler}=="*kyber*", ATTR{queue/scheduler}="kyber"
      '';

      powerManagement.cpuFreqGovernor = "performance";

      # The kernel removes the signed 32-bit latency request on last close.
      systemd.services.neko5-cpu-latency = {
        description = "Hold CPU DMA latency at 5 microseconds";
        wantedBy = ["multi-user.target"];
        serviceConfig = {
          Restart = "on-failure";
          NoNewPrivileges = true;
        };
        script = ''
          exec 3<>/dev/cpu_dma_latency
          printf '\005\000\000\000' >&3
          exec ${pkgs.coreutils}/bin/sleep infinity
        '';
      };

      boot.kernel.sysctl = {
        "vm.swappiness" = 60;
        "vm.vfs_cache_pressure" = 100;
      };

      nix = {
        settings = {
          auto-optimise-store = lib.mkForce false;
          max-jobs = 0;
        };
        gc.persistent = false;
        optimise = {
          automatic = true;
          persistent = false;
        };
      };
    };
  };

  perSystem = {
    lib,
    system,
    ...
  }: let
    hosts = self.nixosConfigurations;
    primary = hosts.neko5.config;
  in {
    hostContracts = lib.optionalAttrs (system == "x86_64-linux") {
      neko5-huc =
        primary.hardware.enableRedistributableFirmware
        && lib.all (host: let
          guc = builtins.filter (lib.hasPrefix "i915.enable_guc=") hosts.${host}.config.boot.kernelParams;
        in
          guc
          == (
            if host == "neko5"
            then ["i915.enable_guc=2"]
            else []
          ))
        (lib.attrNames hosts);
    };
  };
}

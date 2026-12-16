{
  # Physical host policy. The official osu! package is never patched.
  flake.modules.nixos.neko5-hardware = {config, lib, pkgs, ...}: {
    config = lib.mkIf config.local.features.neko5-hardware.enable {
      boot.kernelPackages = pkgs.linuxPackages_zen;
      boot.kernelPatches = [{
        name = "neko5-pds";
        patch = null;
        structuredExtraConfig = with lib.kernel; {
          # Match Liquorix 7.3.8: alt_core.c selects 2 << 20 ns with Zen tuning.
          ZEN_INTERACTIVE = yes;
          SCHED_ALT = yes;
          # Hidden by SCHED_ALT. Drop only the incompatible nixpkgs defaults.
          SCHED_AUTOGROUP = lib.mkForce unset;
          SCHED_CLASS_EXT = lib.mkForce unset;
          SCHED_CORE = lib.mkForce unset;
          SCHED_PDS = yes;
          SCHED_PDS_SLEEP_CREDIT = yes;
          PREEMPT_DYNAMIC = yes;
          X86_ACPI_CPUFREQ = lib.mkForce yes;
          CPU_FREQ_GOV_PERFORMANCE = yes;
        };
      }];

      # HuC authentication enables VDEnc rate control (CBR/VBR) on Comet
      # Lake. Phoenix requests H.264 EncSliceLP + VBR; without HuC, iHD
      # exposes only CQP for that entrypoint. Do not enable GuC submission
      # or force Low Power in applications; preserve the existing render path.
      boot.kernelParams = lib.mkAfter [
        "preempt=full"
        "intel_pstate=disable"
        "i915.enable_guc=2"
      ];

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

      # Keep compressed swap, but do not bias reclaim toward file pages or
      # directory/inode retention without workload-specific evidence.
      boot.kernel.sysctl = {
        "vm.swappiness" = 60;
        "vm.vfs_cache_pressure" = 100;
      };

      # Keep native store maintenance off the interactive import path. The
      # upstream optimiser runs at idle CPU/I/O priority; missed calendar
      # runs must not be replayed when this laptop next starts.
      nix = {
        settings = {
          auto-optimise-store = lib.mkForce false;
          # Offload ordinary builds; Nix still honors preferLocalBuild.
          max-jobs = 0;
        };
        gc.persistent = false;
        optimise = {
          automatic = true;
          persistent = false;
        };
      };

      # Keep thermald and Intel microcode for platform correctness/thermal
      # safety; LZ4 zram is not a draw-path latency optimizer.
      # No manual RT promotion, IRQ pinning, i915 forced max freq or thermal
      # protections off. Audio RT admission remains under existing RTKit policy.
    };
  };
}

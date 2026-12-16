{
  flake.modules.nixos.neko5-hardware = {config, lib, pkgs, extendModules, ...}: let
    basePatches = [{
        name = "neko5-pds";
        patch = null;
        structuredExtraConfig = with lib.kernel; {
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
      } {
        name = "neko5-reduced-drivers";
        patch = null;
        structuredExtraConfig = lib.genAttrs [
          "DRM_AMDGPU" "DRM_RADEON" "DRM_NOUVEAU" "INFINIBAND"
        ] (_: lib.mkForce lib.kernel.no) // lib.genAttrs [
          "DRM_AMDGPU_CIK" "DRM_AMDGPU_SI" "DRM_AMDGPU_USERPTR"
          "DRM_AMD_ACP" "DRM_AMD_DC_FP" "DRM_AMD_DC_SI" "DRM_AMD_ISP"
          "DRM_AMD_SECURE_DISPLAY" "DRM_NOUVEAU_SVM" "HSA_AMD" "HSA_AMD_P2P"
          "INFINIBAND_IPOIB" "INFINIBAND_IPOIB_CM"
        ] (_: lib.mkForce lib.kernel.unset);
      }];
    # Additional tuning patches can consume the signed baseline without
    # making its object cache a dependency of the booted system.
    tuned = builtins.length config.boot.kernelPatches > builtins.length basePatches;
    baseline = (extendModules {
      modules = [{boot.kernelPatches = lib.mkForce basePatches;}];
    }).config.boot.kernelPackages.kernel;
  in {
    config = lib.mkIf config.local.features.neko5-hardware.enable {
      boot.kernelPackages = pkgs.linuxPackages_zen.extend (_: prev: {
        kernel = prev.kernel.overrideAttrs (old: {
          outputs = old.outputs ++ ["kcache"];
          makeFlags = map (flag:
            if lib.hasPrefix "CC=" flag
            then "CC=${lib.getExe pkgs.ccache} ${lib.removePrefix "CC=" flag}"
            else flag
          ) old.makeFlags;
          preUnpack = ''
            # SSH-NG ignores client SetOptions. Limit only this Kbuild on
            # large builders. Keep the smaller CI allocation intact.
            if (( NIX_BUILD_CORES != 2 && $(nproc) >= 14 )); then
              export NIX_BUILD_CORES=14
            fi
            export CCACHE_DIR="$TMPDIR/ccache" CCACHE_MAXSIZE=2G
            mkdir -p "$kcache"
            export CCACHE_REMOTE_STORAGE="${lib.optionalString tuned "file://${baseline.kcache}|read-only "}file://$kcache"
            echo "Kernel build: NIX_BUILD_CORES=$NIX_BUILD_CORES CCACHE_DIR=$CCACHE_DIR"
          '' + old.preUnpack;
          postBuild = (old.postBuild or "") + ''
            ${lib.getExe pkgs.ccache} --show-stats
            ${lib.getExe pkgs.ccache} --trim-dir "$kcache" --trim-max-size 1GiB --trim-method mtime
          '';
        });
      });
      boot.kernelPatches = basePatches;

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
    };
  };
}

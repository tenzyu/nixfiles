{
  flake.modules.nixos.neko5-hardware = {
    config,
    lib,
    pkgs,
    extendModules,
    ...
  }: let
    basePatches = [
      {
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
      }
      {
        name = "neko5-reduced-drivers";
        patch = null;
        structuredExtraConfig =
          lib.genAttrs [
            "DRM_AMDGPU"
            "DRM_RADEON"
            "DRM_NOUVEAU"
            "INFINIBAND"
          ] (_: lib.mkForce lib.kernel.no)
          // lib.genAttrs [
            "DRM_AMDGPU_CIK"
            "DRM_AMDGPU_SI"
            "DRM_AMDGPU_USERPTR"
            "DRM_AMD_ACP"
            "DRM_AMD_DC_FP"
            "DRM_AMD_DC_SI"
            "DRM_AMD_ISP"
            "DRM_AMD_SECURE_DISPLAY"
            "DRM_NOUVEAU_SVM"
            "HSA_AMD"
            "HSA_AMD_P2P"
            "INFINIBAND_IPOIB"
            "INFINIBAND_IPOIB_CM"
          ] (_: lib.mkForce lib.kernel.unset);
      }
    ];
    compact = {
      name = "neko5-inventory";
      patch = null;
      structuredExtraConfig = with lib.kernel;
        lib.genAttrs [
          "DRM_XE"
          "ATM"
          "CAN"
          "FIREWIRE"
          "MEDIA_DIGITAL_TV_SUPPORT"
          "KVM_AMD"
          "SND_SOC_SOF_AMD_TOPLEVEL"
          "SOUNDWIRE_AMD"
          "MEDIA_RADIO_SUPPORT"
          "MEDIA_SDR_SUPPORT"
          "MEDIA_ANALOG_TV_SUPPORT"
          "DEBUG_INFO_BTF_MODULES"
          "MODULE_COMPRESS_XZ"
        ] (_: lib.mkForce no)
        // {
          MEDIA_ATTACH = lib.mkForce unset;
          KVM_AMD_SEV = lib.mkForce unset;
          MEDIA_SUPPORT_FILTER = lib.mkForce yes;
          MEDIA_CAMERA_SUPPORT = lib.mkForce yes;
          DEBUG_INFO_BTF = lib.mkForce yes;
          MODULE_COMPRESS_ZSTD = lib.mkForce yes;
        };
    };
    patches = basePatches ++ [compact];
    # Additional tuning patches can consume the signed baseline without
    # making its object cache a dependency of the booted system.
    recovery = !builtins.any (p: (p.name or "") == compact.name) config.boot.kernelPatches;
    tuned = !recovery && builtins.length config.boot.kernelPatches > builtins.length patches;
    mounts = import ../../../scripts/kernel/cache.nix;
    codec = "${pkgs.python3}/bin/python3 ${../../../scripts/kernel/seed.py}";
    baseline =
      (extendModules {
        modules = [{boot.kernelPatches = lib.mkForce patches;}];
      }).config.boot.kernelPackages.kernel;
  in {
    config = lib.mkIf config.local.features.neko5-hardware.enable {
      boot.kernelPackages = pkgs.linuxPackages_zen.extend (_: prev: {
        kernel = prev.kernel.overrideAttrs (old: let
          restoreSource = ''
            # Return the patched sources before nixpkgs cleans and exports the SDK.
            test "$PWD" = "$NIX_BUILD_TOP/source"
            mv -T "$PWD" "$kernelDevDir/source"
            cd "$kernelDevDir/source"
            make "''${makeFlags[@]}" outputmakefile
          '';
          original = old.passthru.configfile;
          profile = import ./_internal/kernel-profile.nix;
          policy = import ../../../scripts/kernel/profile.nix {
            inherit lib profile;
            inherit (config) boot;
            observed = lib.splitString "\n" (lib.removeSuffix "\n" (builtins.readFile ./neko5.modules));
          };
          required = pkgs.writeText "neko5.modules" (lib.concatLines policy.modules);
          # Filter nixpkgs' validated config in the same patched Kbuild tree.
          filtered = original.overrideAttrs (_: {
            LSMOD = required;
            LMC_KEEP = policy.keepWithout [];
            buildPhase = ''
              export buildRoot=build
              install -Dm600 ${original} "$buildRoot/.config"
              export LSMOD LMC_KEEP
              # localmodconfig uses interactive oldconfig. Feed the same
              # streamline pass to olddefconfig for unattended builds.
              export ARCH="$kernelArch" SRCARCH=x86
              # streamline_config walks Perl hashes when choosing reverse
              # dependencies. Vary only LMC_KEEP between cost measurements.
              (cd "$buildRoot" && PERL_HASH_SEED=0 PERL_PERTURB_KEYS=0 \
                perl ../scripts/kconfig/streamline_config.pl --localmodconfig .. Kconfig > .config.next)
              mv "$buildRoot/.config.next" "$buildRoot/.config"
              scripts/config --file "$buildRoot/.config" ${lib.concatMapStringsSep " " (sym: "-m ${sym}") policy.selectors}
              make "''${makeFlags[@]}" O="$buildRoot" ARCH="$kernelArch" olddefconfig
              grep -qx CONFIG_HZ=1000 "$buildRoot/.config" || exit 1
              failed=0
              for symbol in ${lib.escapeShellArgs policy.symbols}; do
                grep -Eq "^CONFIG_$symbol=[ym]$" "$buildRoot/.config" || {
                  echo "Missing neko5 kernel capability: $symbol" >&2
                  failed=1
                }
              done
              test "$failed" = 0
            '';
          });
        in
          {
            outputs = old.outputs ++ ["kcache"];
            makeFlags =
              map (
                flag:
                  if lib.hasPrefix "CC=" flag
                  then "CC=${lib.getExe pkgs.ccache} ${lib.removePrefix "CC=" flag}"
                  else flag
              )
              old.makeFlags;
            preUnpack =
              ''
                # SSH-NG ignores client SetOptions. Limit only this Kbuild on
                # large builders. Keep the smaller CI allocation intact.
                if (( NIX_BUILD_CORES != 2 && $(nproc) >= ${toString mounts.cores} )); then
                  export NIX_BUILD_CORES=${toString mounts.cores}
                fi
                export CCACHE_DIR="$TMPDIR/ccache" CCACHE_MAXSIZE=2G
              ''
              + (
                if recovery
                then ''
                  mkdir -p "$kcache"
                  export CCACHE_REMOTE_STORAGE="file://$kcache"
                ''
                else ''
                  kernelShared=${
                    if tuned
                    then "''"
                    else mounts.shared
                  }
                  kernelManual=${
                    if tuned
                    then "''"
                    else mounts.manual
                  }
                  source ${../../../scripts/kernel/generation.sh} "$TMPDIR/objects" \
                    ${
                    if tuned
                    then baseline.kcache
                    else mounts.wire
                  } ${codec}
                ''
              )
              + ''
                echo "Kernel build: NIX_BUILD_CORES=$NIX_BUILD_CORES CCACHE_DIR=$CCACHE_DIR"
              ''
              + old.preUnpack
              + lib.optionalString (!recovery) ''
                # Keep the changing dev output hash out of Kbuild's absolute include paths.
                kernelDevDir=$PWD
                cd "$NIX_BUILD_TOP"
              '';
            postBuild =
              (old.postBuild or "")
              + ''
                ${lib.getExe pkgs.ccache} --show-stats
              ''
              + (
                if recovery
                then ''
                  ${lib.getExe pkgs.ccache} --trim-dir "$kcache" --trim-max-size 1GiB --trim-method mtime
                ''
                else ''
                  if [[ -n $kernelShared ]]; then
                    ${codec} export "$CCACHE_DIR" "$kcache" "$kernelShared" "$kernelSeed"
                  else
                    ${codec} pack "$TMPDIR/objects" "$kcache"
                  fi
                ''
              );
          }
          // lib.optionalAttrs (!recovery) {
            passthru =
              old.passthru
              // {
                configfile = filtered;
                unfiltered = original;
                requirements = required;
                inherit restoreSource profile;
                inherit (policy) probes keepWithout;
              };
            configurePhase = let
              phase = builtins.replaceStrings [(toString original)] [(toString filtered)] old.configurePhase;
            in
              assert lib.assertMsg (phase != old.configurePhase) "Kernel builder no longer links the selected config"; phase;
            postInstall =
              restoreSource
              + old.postInstall
              + ''
                ${pkgs.python3}/bin/python3 ${../../../scripts/kernel/inventory.py} \
                  --compare "$modules/lib/modules/${old.passthru.modDirVersion}" ${required}
              '';
            outputChecks.kcache.allowedReferences = [];
          });
      });
      boot.kernelPatches = patches;
      # Intel 8086:02ed uses xhci_pci. The compact kernel omits AMD Promontory 21.
      boot.initrd.availableKernelModules.xhci_pci_prom21 = lib.mkIf (!recovery) (lib.mkForce false);
      specialisation.neko5-recovery.configuration = {
        boot.kernelPatches = lib.mkForce basePatches;
      };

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

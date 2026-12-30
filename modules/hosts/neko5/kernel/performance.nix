{self, ...}: let
  manifest = ./neko5.modules;
in {
  _module.args.kernelTarget = {
    host = "neko5";
    manifest = self.inputs.nixpkgs.lib.path.removePrefix ../../../../. manifest;
  };
  flake.modules.nixos.neko5-hardware = {
    config,
    lib,
    pkgs,
    extendModules,
    ...
  }: let
    kernelPkgs = pkgs.stable;
    profile = import ./profile.nix;
    policy = import ../../../../operations/kernel/profile.nix {
      inherit lib profile;
      inherit (config) boot;
      observed = lib.splitString "\n" (lib.removeSuffix "\n" (builtins.readFile manifest));
    };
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
    hasInventory = builtins.any (p: (p.name or "") == compact.name) config.boot.kernelPatches;
    tuned = builtins.any (p: !builtins.elem (p.name or "") (map (patch: patch.name) patches)) config.boot.kernelPatches;
    mounts = import ../../../../operations/kernel/cache.nix;
    codec = "${kernelPkgs.python3}/bin/python3 ${self.lib.kernelSeed}";
    baseline =
      (extendModules {
        modules = [{boot.kernelPatches = lib.mkForce patches;}];
      }).config.boot.kernelPackages.kernel;
  in {
    config = lib.mkIf config.local.features.neko5-hardware.enable {
      boot.kernelPackages = kernelPkgs.linuxPackages_zen.extend (_: prev: {
        kernel = prev.kernel.overrideAttrs (old: let
          restoreSource = ''
            # Return the patched sources before nixpkgs cleans and exports the SDK.
            test "$PWD" = "$NIX_BUILD_TOP/source"
            mv -T "$PWD" "$kernelDevDir/source"
            cd "$kernelDevDir/source"
            make "''${makeFlags[@]}" outputmakefile
          '';
          original = old.passthru.configfile;
          required = kernelPkgs.writeText "neko5.modules" (lib.concatLines policy.modules);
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
        in {
          outputs = old.outputs ++ ["kcache"];
          makeFlags =
            map (
              flag:
                if lib.hasPrefix "CC=" flag
                then "CC=${lib.getExe kernelPkgs.ccache} ${lib.removePrefix "CC=" flag}"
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
              source ${../../../../operations/kernel/generation.sh} "$TMPDIR/objects" \
                ${
                if tuned
                then baseline.kcache
                else mounts.wire
              } ${codec}
              echo "Kernel build: NIX_BUILD_CORES=$NIX_BUILD_CORES CCACHE_DIR=$CCACHE_DIR"
            ''
            + old.preUnpack
            + ''
              # Keep the changing dev output hash out of Kbuild's absolute include paths.
              kernelDevDir=$PWD
              cd "$NIX_BUILD_TOP"
            '';
          postBuild =
            (old.postBuild or "")
            + ''
              ${lib.getExe kernelPkgs.ccache} --show-stats
              if [[ -n $kernelShared ]]; then
                ${codec} export "$CCACHE_DIR" "$kcache" "$kernelShared" "$kernelSeed"
              else
                ${codec} pack "$TMPDIR/objects" "$kcache"
              fi
            '';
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
              ${kernelPkgs.python3}/bin/python3 ${../../../../operations/kernel/inventory.py} \
                --compare "$modules/lib/modules/${old.passthru.modDirVersion}" ${required}
            '';
          outputChecks.kcache.allowedReferences = [];
        });
      });
      # Service module requests validate the built kernel without changing Kconfig.
      system.checks = lib.optionals hasInventory (let
        kernel = config.boot.kernelPackages.kernel;
        requested = pkgs.writeText "runtime.modules" (lib.concatLines policy.runtimeModules);
      in [
        (pkgs.runCommand "neko5-runtime-modules" {} ''
          ${pkgs.python3}/bin/python3 ${../../../../operations/kernel/inventory.py} \
            --compare "${kernel.modules}/lib/modules/${kernel.modDirVersion}" ${requested}
          touch "$out"
        '')
      ]);
      boot.kernelPatches = patches;
      # Intel 8086:02ed uses xhci_pci. The compact kernel omits AMD Promontory 21.
      boot.initrd.availableKernelModules.xhci_pci_prom21 = lib.mkIf hasInventory (lib.mkForce false);
      specialisation.neko5-recovery.configuration = {
        boot.kernelPackages = lib.mkForce kernelPkgs.linuxPackages_zen;
        boot.kernelPatches = lib.mkForce [];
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

  perSystem = {
    lib,
    system,
    ...
  }: let
    hosts = self.nixosConfigurations;
    primary = hosts.neko5.config;
    kernelPkgs = hosts.neko5.pkgs.stable;
  in {
    hostContracts = lib.optionalAttrs (system == "x86_64-linux") {
      neko5-recovery-kernel = let
        recovery = primary.specialisation.neko5-recovery.configuration.boot;
        stock = kernelPkgs.linuxPackages_zen.kernel;
      in
        recovery.kernelPackages.kernel.drvPath
        == stock.drvPath
        && recovery.kernelPatches == []
        && primary.boot.kernelPackages.kernel ? kcache
        && primary.boot.kernelPackages.kernel.drvPath != stock.drvPath;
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

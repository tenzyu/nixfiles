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
    compact = {
      name = "neko5-inventory";
      patch = null;
      structuredExtraConfig = with lib.kernel; lib.genAttrs [
        "DRM_XE" "ATM" "CAN" "FIREWIRE" "MEDIA_DIGITAL_TV_SUPPORT"
        "MEDIA_RADIO_SUPPORT" "MEDIA_SDR_SUPPORT" "MEDIA_ANALOG_TV_SUPPORT"
        "DEBUG_INFO_BTF_MODULES" "MODULE_COMPRESS_XZ"
      ] (_: lib.mkForce no) // {
        MEDIA_ATTACH = lib.mkForce unset;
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
    codec = "${pkgs.python3}/bin/python3 ${../../../scripts/kernel/seed.py}";
    baseline = (extendModules {
      modules = [{boot.kernelPatches = lib.mkForce patches;}];
    }).config.boot.kernelPackages.kernel;
  in {
    config = lib.mkIf config.local.features.neko5-hardware.enable {
      boot.kernelPackages = pkgs.linuxPackages_zen.extend (_: prev: {
        kernel = prev.kernel.overrideAttrs (old: let
          original = old.passthru.configfile;
          # Filter nixpkgs' validated config in the same patched Kbuild tree.
          filtered = original.overrideAttrs (_: {
            LSMOD = ./neko5.modules;
            LMC_KEEP = lib.concatStringsSep ":" [
              "arch" "block" "crypto" "fs" "kernel" "lib" "mm" "net" "security" "sound" "virt"
              "drivers/(acpi|ata|block|bluetooth|cdrom|char|cpufreq|cpuidle|dma|firmware|hid|hwtracing)"
              "drivers/(i2c|input|iommu|md|mmc|nvme|pci|platform/x86|power/supply|rtc|scsi|thermal|thunderbolt)"
              "drivers/(virtio|virt|vhost|video/backlight|watchdog|gpu/drm/(i915|display)|media/usb/uvc|pinctrl/intel)"
              "drivers/usb/(core|common|host|storage|typec|serial|class|misc)"
              "drivers/net/(Kconfig|usb|virtio|tun|wireguard|ethernet/intel|wireless/intel)"
            ];
            buildPhase = ''
              export buildRoot=build
              install -Dm600 ${original} "$buildRoot/.config"
              export LSMOD LMC_KEEP
              # localmodconfig uses interactive oldconfig. Feed the same
              # streamline pass to olddefconfig for unattended builds.
              export ARCH="$kernelArch" SRCARCH=x86
              (cd "$buildRoot" && perl ../scripts/kconfig/streamline_config.pl --localmodconfig .. Kconfig > .config.next)
              mv "$buildRoot/.config.next" "$buildRoot/.config"
              # intel_vsec is not resolved by streamline_config.pl on 7.3.
              scripts/config --file "$buildRoot/.config" -m INTEL_VSEC
              make "''${makeFlags[@]}" O="$buildRoot" ARCH="$kernelArch" olddefconfig
              for symbol in \
                INTEL_VSEC AC97_BUS SND_DMAENGINE_PCM EFI_STUB BLK_DEV_NVME EXT4_FS VFAT_FS ZRAM SATA_AHCI BLK_DEV_SR MMC_REALTEK_PCI \
                USB_XHCI_PCI USB_STORAGE USB_UAS EXFAT_FS NTFS3_FS USB_HID HIDRAW UHID INPUT_UINPUT \
                HID_WACOM HID_LOGITECH_HIDPP USB_VIDEO_CLASS SND_USB_AUDIO SND_HDA_INTEL SND_SOC_SOF_COMETLAKE \
                DRM_I915 UCSI_ACPI E1000E USB_NET_AX88179_178A IWLWIFI IWLMVM BT_HCIBTUSB \
                TUN NET_NS WIREGUARD NF_TABLES KVM_INTEL VIRTIO_PCI OVERLAY_FS FUSE_FS \
                BPF_SYSCALL DEBUG_INFO_BTF FTRACE PERF_EVENTS MQ_IOSCHED_KYBER RCU_NOCB_CPU RCU_LAZY \
                SCHED_PDS SCHED_PDS_SLEEP_CREDIT PREEMPT_DYNAMIC X86_ACPI_CPUFREQ CPU_FREQ_GOV_PERFORMANCE MODULE_COMPRESS_ZSTD
              do
                grep -Eq "^CONFIG_$symbol=[ym]$" "$buildRoot/.config" || {
                  echo "Missing neko5 kernel capability: $symbol" >&2
                  exit 1
                }
              done
            '';
          });
        in {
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
          '' + (if recovery then ''
            mkdir -p "$kcache"
            export CCACHE_REMOTE_STORAGE="file://$kcache"
          '' else ''
            source ${../../../scripts/kernel/generation.sh} "$TMPDIR/objects" \
              ${if tuned then baseline.kcache else "/neko5-seed"} ${codec}
          '') + ''
            echo "Kernel build: NIX_BUILD_CORES=$NIX_BUILD_CORES CCACHE_DIR=$CCACHE_DIR"
          '' + old.preUnpack;
          postBuild = (old.postBuild or "") + ''
            ${lib.getExe pkgs.ccache} --show-stats
          '' + (if recovery then ''
            ${lib.getExe pkgs.ccache} --trim-dir "$kcache" --trim-max-size 1GiB --trim-method mtime
          '' else ''
            ${codec} pack "$TMPDIR/objects" "$kcache"
          '');
        } // lib.optionalAttrs (!recovery) {
          passthru = old.passthru // {configfile = filtered;};
          configurePhase = let
            phase = builtins.replaceStrings [(toString original)] [(toString filtered)] old.configurePhase;
          in assert lib.assertMsg (phase != old.configurePhase) "Kernel builder no longer links the selected config"; phase;
          postInstall = old.postInstall + ''
            ${pkgs.python3}/bin/python3 ${../../../scripts/kernel/inventory.py} \
              --compare "$modules/lib/modules/${old.passthru.modDirVersion}" ${./neko5.modules}
          '';
          outputChecks.kcache.allowedReferences = [];
        });
      });
      boot.kernelPatches = patches;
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

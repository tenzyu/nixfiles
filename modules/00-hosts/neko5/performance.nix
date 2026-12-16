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
    mounts = import ../../../scripts/kernel/cache.nix;
    codec = "${pkgs.python3}/bin/python3 ${../../../scripts/kernel/seed.py}";
    baseline = (extendModules {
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
          boot = config.boot;
          required = pkgs.writeText "neko5.modules" (lib.concatLines (lib.unique (map (m:
            if m == "autofs" then "autofs4" else lib.replaceStrings ["-"] ["_"] m
          ) (
            lib.splitString "\n" (lib.removeSuffix "\n" (builtins.readFile ./neko5.modules))
            ++ boot.initrd.availableKernelModules ++ boot.initrd.kernelModules ++ boot.kernelModules
            ++ [
              # iwd probes AF_ALG at startup. CMAC may unload before a scan.
              "cmac" "algif_hash" "algif_skcipher" "algif_aead"
              # USB input, cameras, audio, recovery media and tethering.
              "wacom" "usbkbd" "usbmouse" "pcspkr" "snd_pcsp" "hid_logitech_dj"
              "hid_logitech_hidpp" "hid_multitouch" "hid_sony" "hid_playstation" "xpad"
              "usbhid" "uhid" "uinput" "uvcvideo" "snd_usb_audio" "usb_storage" "uas"
              "cdc_ether" "cdc_ncm" "rndis_host" "r8152" "ax88179_178a" "cdc_acm"
              "exfat" "ntfs3" "isofs" "udf" "btrfs" "vfat" "nls_utf8" "nls_cp437"
              # Virtual machines, containers, VPN and network namespaces.
              "virtio_pci" "virtio_blk" "virtio_net" "virtio_scsi" "vhost_net"
              "overlay" "fuse" "tun" "veth" "bridge" "br_netfilter" "wireguard"
              "loop" "dm_crypt" "dm_snapshot" "zram" "thunderbolt" "btusb" "iwlmvm"
              "sch_fq" "sch_fq_codel" "sch_cake" "ifb" "sch_htb" "cls_bpf" "act_mirred"
            ]
          ))));
          # Filter nixpkgs' validated config in the same patched Kbuild tree.
          filtered = original.overrideAttrs (_: {
            LSMOD = required;
            LMC_KEEP = "crypto:net/netfilter:net/ipv4/netfilter:net/ipv6/netfilter:drivers/gpu/drm/i915:drivers/media/usb/uvc:sound/soc/sof:sound/soc/intel";
            buildPhase = ''
              export buildRoot=build
              install -Dm600 ${original} "$buildRoot/.config"
              export LSMOD LMC_KEEP
              # localmodconfig uses interactive oldconfig. Feed the same
              # streamline pass to olddefconfig for unattended builds.
              export ARCH="$kernelArch" SRCARCH=x86
              (cd "$buildRoot" && perl ../scripts/kconfig/streamline_config.pl --localmodconfig .. Kconfig > .config.next)
              mv "$buildRoot/.config.next" "$buildRoot/.config"
              # 7.3 misses intel_vsec and the selectors of AC97_BUS and SND_DMAENGINE_PCM.
              scripts/config --file "$buildRoot/.config" -m INTEL_VSEC -m SND_DESIGNWARE_I2S -m SND_SOC_AC97_CODEC -m SND_PCSP
              make "''${makeFlags[@]}" O="$buildRoot" ARCH="$kernelArch" olddefconfig
              grep -qx CONFIG_HZ=1000 "$buildRoot/.config" || exit 1
              failed=0
              for symbol in \
                CRYPTO_CMAC CRYPTO_AES CRYPTO_HMAC CRYPTO_SHA1 CRYPTO_SHA256 CRYPTO_SHA512 CRYPTO_MD5 \
                CRYPTO_USER_API_HASH CRYPTO_USER_API_SKCIPHER CRYPTO_USER_API_AEAD CRYPTO_ECB CRYPTO_CBC \
                CRYPTO_DES CRYPTO_CCM CRYPTO_GCM KEYS KEY_DH_OPERATIONS CFG80211 MAC80211 RFKILL \
                AUTOFS_FS EXT2_FS VIRTIO_BLK BLK_DEV_SD USB4 INTEL_VSEC AC97_BUS SND_DMAENGINE_PCM EFI_STUB BLK_DEV_NVME EXT4_FS VFAT_FS ZRAM SATA_AHCI BLK_DEV_SR MMC_REALTEK_PCI \
                USB_XHCI_PCI USB_STORAGE USB_UAS EXFAT_FS NTFS3_FS USB_HID HIDRAW UHID INPUT_UINPUT \
                HID_WACOM HID_LOGITECH_HIDPP USB_VIDEO_CLASS SND_USB_AUDIO SND_HDA_INTEL SND_SOC_SOF_COMETLAKE \
                DRM_I915 UCSI_ACPI E1000E USB_NET_AX88179_178A IWLWIFI IWLMVM BT_HCIBTUSB \
                TUN NET_NS WIREGUARD NF_TABLES KVM_INTEL VIRTIO_PCI OVERLAY_FS FUSE_FS \
                BPF_SYSCALL DEBUG_INFO_BTF FTRACE PERF_EVENTS MQ_IOSCHED_KYBER RCU_NOCB_CPU RCU_LAZY \
                SCHED_PDS SCHED_PDS_SLEEP_CREDIT PREEMPT_DYNAMIC X86_ACPI_CPUFREQ CPU_FREQ_GOV_PERFORMANCE MODULE_COMPRESS_ZSTD
              do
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
            kernelShared=${if tuned then "''" else mounts.shared}
            kernelManual=${if tuned then "''" else mounts.manual}
            source ${../../../scripts/kernel/generation.sh} "$TMPDIR/objects" \
              ${if tuned then baseline.kcache else mounts.wire} ${codec}
          '') + ''
            echo "Kernel build: NIX_BUILD_CORES=$NIX_BUILD_CORES CCACHE_DIR=$CCACHE_DIR"
          '' + old.preUnpack + lib.optionalString (!recovery) ''
            # Keep the changing dev output hash out of Kbuild's absolute include paths.
            kernelDevDir=$PWD
            cd "$NIX_BUILD_TOP"
          '';
          postBuild = (old.postBuild or "") + ''
            ${lib.getExe pkgs.ccache} --show-stats
          '' + (if recovery then ''
            ${lib.getExe pkgs.ccache} --trim-dir "$kcache" --trim-max-size 1GiB --trim-method mtime
          '' else ''
            if [[ -n $kernelShared ]]; then
              ${codec} export "$CCACHE_DIR" "$kcache" "$kernelShared" "$kernelSeed"
            else
              ${codec} pack "$TMPDIR/objects" "$kcache"
            fi
          '');
        } // lib.optionalAttrs (!recovery) {
          passthru = old.passthru // {configfile = filtered; unfiltered = original; requirements = required; inherit restoreSource;};
          configurePhase = let
            phase = builtins.replaceStrings [(toString original)] [(toString filtered)] old.configurePhase;
          in assert lib.assertMsg (phase != old.configurePhase) "Kernel builder no longer links the selected config"; phase;
          postInstall = restoreSource + old.postInstall + ''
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

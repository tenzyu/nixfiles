{
  wifi = {
    modules = ["cmac" "algif_hash" "algif_skcipher" "algif_aead" "iwlmvm"];
    symbols = [
      "CRYPTO_CMAC"
      "CRYPTO_AES"
      "CRYPTO_HMAC"
      "CRYPTO_SHA1"
      "CRYPTO_SHA256"
      "CRYPTO_SHA512"
      "CRYPTO_MD5"
      "CRYPTO_USER_API_HASH"
      "CRYPTO_USER_API_SKCIPHER"
      "CRYPTO_USER_API_AEAD"
      "CRYPTO_ECB"
      "CRYPTO_CBC"
      "CRYPTO_DES"
      "CRYPTO_CCM"
      "CRYPTO_GCM"
      "KEYS"
      "KEY_DH_OPERATIONS"
      "CFG80211"
      "MAC80211"
      "RFKILL"
      "IWLWIFI"
      "IWLMVM"
    ];
    keep = ["crypto"];
    probes = [["hash" "cmac(aes)"]];
  };
  boot = {
    modules = ["cpufreq_performance"];
    symbols = [
      "AUTOFS_FS"
      "EXT2_FS"
      "VIRTIO_BLK"
      "BLK_DEV_SD"
      "USB4"
      "AC97_BUS"
      "SND_DMAENGINE_PCM"
      "EFI_STUB"
      "BLK_DEV_NVME"
      "EXT4_FS"
      "VFAT_FS"
      "ZRAM"
      "SATA_AHCI"
      "BLK_DEV_SR"
      "MMC_REALTEK_PCI"
    ];
  };
  peripherals = {
    modules = [
      "wacom"
      "usbkbd"
      "usbmouse"
      "pcspkr"
      "snd_pcsp"
      "hid_logitech_dj"
      "hid_logitech_hidpp"
      "hid_multitouch"
      "hid_sony"
      "hid_playstation"
      "xpad"
      "usbhid"
      "uhid"
      "uinput"
      "uvcvideo"
      "snd_usb_audio"
      "usb_storage"
      "uas"
      "cdc_ether"
      "cdc_ncm"
      "rndis_host"
      "r8152"
      "ax88179_178a"
      "cdc_acm"
      "exfat"
      "ntfs3"
      "isofs"
      "udf"
      "btrfs"
      "vfat"
      "nls_utf8"
      "nls_cp437"
    ];
    symbols = [
      "USB_XHCI_PCI"
      "USB_STORAGE"
      "USB_UAS"
      "EXFAT_FS"
      "NTFS3_FS"
      "USB_HID"
      "HIDRAW"
      "UHID"
      "INPUT_UINPUT"
      "HID_WACOM"
      "HID_LOGITECH_HIDPP"
      "USB_VIDEO_CLASS"
      "SND_USB_AUDIO"
    ];
    keep = ["drivers/media/usb/uvc"];
  };
  audio = {
    # HDA common selects the observed SDW BPT module only through INTEL_LNL.
    symbols = [
      "SND_HDA_INTEL"
      "SND_HDA_CODEC_ALC269"
      "SND_HDA_CODEC_HDMI_INTEL"
      "SND_SOC_SDW_UTILS"
      "SND_SOF_SOF_HDA_SDW_BPT"
      "SND_SOC_INTEL_AVS"
    ];
    selectModules = [
      "SND_SOC_SOF_COMETLAKE"
      "SND_SOC_SOF_LUNARLAKE"
      "SND_SOC_SOF_INTEL_SOUNDWIRE"
      "SND_SOC_INTEL_SKL_HDA_DSP_GENERIC_MACH"
      "SND_SOC_INTEL_AVS_MACH_HDAUDIO"
      "SND_SOC_INTEL_AVS_MACH_DMIC"
    ];
  };
  controllers = {
    symbols = ["DRM_I915" "UCSI_ACPI" "E1000E" "USB_NET_AX88179_178A" "BT_HCIBTUSB"];
    keep = ["drivers/gpu/drm/i915"];
  };
  networkAndVM = {
    modules = [
      "virtio_pci"
      "virtio_blk"
      "virtio_net"
      "virtio_scsi"
      "vhost_net"
      "overlay"
      "fuse"
      "tun"
      "veth"
      "bridge"
      "br_netfilter"
      "wireguard"
      "loop"
      "dm_crypt"
      "dm_snapshot"
      "zram"
      "thunderbolt"
      "btusb"
      "sch_fq"
      "sch_fq_codel"
      "sch_cake"
      "ifb"
      "sch_htb"
      "cls_bpf"
      "act_mirred"
    ];
    symbols = [
      "TUN"
      "NET_NS"
      "WIREGUARD"
      "NF_TABLES"
      "KVM_INTEL"
      "VIRTIO_PCI"
      "OVERLAY_FS"
      "FUSE_FS"
    ];
    # Preserve the firewall and VPN rule extensions without recursively
    # reserving the IPVS and ipset subtrees on this laptop.
    keep = ["net/netfilter/Kconfig" "net/ipv4/netfilter" "net/ipv6/netfilter"];
  };
  latency = {
    symbols = [
      "BPF_SYSCALL"
      "DEBUG_INFO_BTF"
      "FTRACE"
      "PERF_EVENTS"
      "MQ_IOSCHED_KYBER"
      "RCU_NOCB_CPU"
      "RCU_LAZY"
      "SCHED_PDS"
      "SCHED_PDS_SLEEP_CREDIT"
      "PREEMPT_DYNAMIC"
      "X86_ACPI_CPUFREQ"
      "CPU_FREQ_GOV_PERFORMANCE"
      "MODULE_COMPRESS_ZSTD"
    ];
  };
  # streamline_config misses intel_vsec and the AC97 and DMA engine selectors.
  selectors = {
    selectModules = ["INTEL_VSEC" "SND_DESIGNWARE_I2S" "SND_SOC_AC97_CODEC" "SND_PCSP"];
  };
}

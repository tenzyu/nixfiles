{lib}: {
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
}

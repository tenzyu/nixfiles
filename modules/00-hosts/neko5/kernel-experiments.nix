{self, lib, ...}: {
  perSystem = {system, ...}: lib.mkIf (system == "x86_64-linux") {
    packages.neko5-kernel-minimal = (self.nixosConfigurations.neko5.extendModules {
      modules = [{
        boot.kernelPatches = [{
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
      }];
    }).config.boot.kernelPackages.kernel;
  };
}

{...}: {
  flake.local.featurePolicies.llama-cpp-cuda.unfree = [
    # CUDA >= 13.3 renamed the CCCL package; retain the legacy name for older sets.
    "cccl"
    "cuda_cccl"
    "cuda_cudart"
    "cuda_nvcc"
    "cuda_crt"
    "libnvvm"
    "libcublas"
    "cuda-merged"
    "cuda_cuobjdump"
    "cuda_gdb"
    "cuda_nvdisasm"
    "cuda_nvprune"
    "cuda_cupti"
    "cuda_cuxxfilt"
    "cuda_nvml_dev"
    "cuda_nvrtc"
    "cuda_nvtx"
    "cuda_profiler_api"
    "cuda_sanitizer_api"
    "libcufft"
    "libcurand"
    "libcusolver"
    "libnvjitlink"
    "libcusparse"
    "libnpp"
  ];

  flake.modules.nixos.llama-cpp-cuda = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.llama-cpp-cuda.enable {
      environment.systemPackages = [
        (pkgs.llama-cpp.override {cudaSupport = true;})
      ];
    };
  };
}

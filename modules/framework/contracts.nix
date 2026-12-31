{lib, ...}: let
  inherit (lib) mkOption types;
in {
  options.local.kernelTarget = mkOption {
    type = types.nullOr (types.submodule {
      options = {
        host = mkOption {
          type = types.str;
          description = "Host name whose custom kernel manifest is managed by operations/kernel.";
        };
        manifest = mkOption {
          type = types.str;
          description = "Repository-relative path to the observed module manifest file.";
        };
      };
    });
    default = null;
    description = "Typed kernel build target contract populated by a host and read by operations/kernel.";
  };
}

{
  config,
  lib,
  ...
}: let
  inherit (lib) mkOption types;
in {
  options.local = {
    kernelTarget = mkOption {
      type = types.nullOr (types.submodule {
        options = {
          host = mkOption {
            type = types.str;
            description = "Host name whose custom kernel manifest is managed by modules/ops/kernel.";
          };
          manifest = mkOption {
            type = types.str;
            description = "Repository-relative path to the observed module manifest file.";
          };
        };
      });
      default = null;
      description = "Typed kernel build target contract populated by a host and read by modules/ops/kernel.";
    };

    compute = {
      host = mkOption {
        type = types.str;
        description = "Compute host name supplying shared cluster endpoints and identity.";
      };
      identity = mkOption {
        type = types.attrsOf types.anything;
        description = "Evaluated identity metadata for local.compute.host.";
      };
      network = mkOption {
        type = types.attrsOf types.anything;
        readOnly = true;
        default = config.networking.hosts.${config.local.compute.host};
        description = "Evaluated network topology for local.compute.host (from options.networking.hosts).";
      };
    };
  };
}

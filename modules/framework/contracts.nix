{
  config,
  lib,
  options,
  ...
}: let
  inherit (lib) mkOption types;
  hostNameType = types.strMatching "[a-z][a-z0-9-]*";
  manifestPathType = types.strMatching "([a-zA-Z0-9_-]+/)*[a-zA-Z0-9_-]+\\.modules";
in {
  options.local = {
    kernelTarget = mkOption {
      type = types.nullOr (types.submodule {
        options = {
          host = mkOption {
            type = hostNameType;
            description = "Host name whose custom kernel manifest is managed by modules/ops/kernel.";
          };
          manifest = mkOption {
            type = manifestPathType;
            description = "Repository-relative path to the observed module manifest file.";
          };
        };
      });
      default = null;
      description = "Typed kernel build target contract populated by a host and read by modules/ops/kernel.";
    };

    compute = {
      host = mkOption {
        type = hostNameType;
        description = "Compute host name supplying shared cluster endpoints and identity.";
      };
      identity = mkOption {
        type = types.submodule {
          options = {
            host = mkOption {
              type = types.enum [config.local.compute.host];
              description = "Compute host name matching local.compute.host.";
            };
            deploymentPrefix = mkOption {
              type = hostNameType;
              description = "Deployment prefix used for workload images, guests, and units.";
            };
            keyName = mkOption {
              type = types.nonEmptyStr;
              description = "Binary cache signing key name for the compute host.";
            };
          };
        };
        description = "Evaluated identity metadata for local.compute.host.";
      };
      network = mkOption {
        # The source submodule has already merged the definitions under its
        # host name, including the read-only endpoint addresses and routes.
        type = let
          hostType = options.networking.hosts.type.nestedTypes.elemType;
        in
          types.mkOptionType {
            inherit (hostType) name description check getSubOptions nestedTypes;
            merge = lib.mergeOneOption;
          };
        readOnly = true;
        default = config.networking.hosts.${config.local.compute.host};
        description = "Evaluated network topology for local.compute.host (from options.networking.hosts).";
      };
    };
  };
}

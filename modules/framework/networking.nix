{lib, ...}: let
  inherit (lib) mkOption types;
  string = mkOption {type = types.str;};
  port = mkOption {type = types.ints.between 1 65535;};
  entries = module:
    mkOption {
      type = types.attrsOf (types.submodule module);
      default = {};
    };
in {
  # Evaluation-time topology only. Native services own listeners and routes.
  options.networking.hosts = entries ({
    config,
    name,
    ...
  }: let
    host = config;
    hostName = name;
  in {
    options = {
      interfaces = entries {
        options = {
          interface = string;
          address = string;
          prefixLength = mkOption {type = types.ints.between 0 32;};
          hostname = string;
        };
      };
      bridges = entries {
        options = {
          interface = string;
          gateway = string;
          cidr = string;
        };
      };
      links = entries {
        options = {
          hostAddress = string;
          localAddress = string;
        };
      };
      endpoints = entries ({config, ...}: {
        options = {
          bind = mkOption {
            type = types.str;
            default = "loopback";
            description = "Loopback, tailnet (the host name via MagicDNS), or a named private interface.";
          };
          inherit port;
          scheme = mkOption {
            type = types.enum ["http" "https"];
            default = "http";
          };
          address = mkOption {
            type = types.str;
            readOnly = true;
            default =
              if config.bind == "loopback"
              then "127.0.0.1"
              else if config.bind == "tailnet"
              then hostName
              else host.interfaces.${config.bind}.address;
          };
          authority = mkOption {
            type = types.str;
            readOnly = true;
            default = "${config.address}:${toString config.port}";
          };
          url = mkOption {
            type = types.str;
            readOnly = true;
            default = "${config.scheme}://${config.authority}";
          };
        };
      });
      tailnetHttpsRoutes = entries ({config, ...}: {
        options = {
          endpoint = string;
          inherit port;
          target = mkOption {
            type = types.str;
            readOnly = true;
            default = host.endpoints.${config.endpoint}.url;
          };
        };
      });
    };
  });
}

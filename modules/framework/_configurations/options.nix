{
  lib,
  nixosFeatureNames,
  userFeatureNames,
  features,
}: let
  inherit (lib) mkOption types;

  nullable = type:
    mkOption {
      type = types.nullOr type;
      default = null;
    };

  context = {
    flakePath = nullable types.str;
  };

  homeUser = {
    email = mkOption {
      type = types.str;
      default = "";
    };
  };

  aiContract = {
    capabilities = {
      cce = mkOption {
        type = types.bool;
        default = false;
        description = "Published by code-context-engine when semantic search is available.";
      };
      graphify = mkOption {
        type = types.bool;
        default = false;
        description = "Published by graphify when AST/dependency graph search is available.";
      };
      rtk = mkOption {
        type = types.bool;
        default = false;
        description = "Published by rtk when Bash output compaction is available.";
      };
      headroom = mkOption {
        type = types.bool;
        default = false;
        description = "Published by headroom when at least one proxy listener is active.";
      };
      harness = mkOption {
        type = types.bool;
        default = false;
        description = "Published by agent-harness when the shared harness core is enabled.";
      };
    };

    tools = {
      rtk = mkOption {
        type = types.nullOr types.package;
        default = null;
        description = "RTK package published for agent hook dispatchers.";
      };
    };

    proxies = mkOption {
      type = types.attrsOf (types.submodule {
        options = {
          unitName = mkOption {
            type = types.str;
            description = "systemd user unit name for this proxy listener.";
          };
          address = mkOption {
            type = types.str;
            default = "127.0.0.1";
            description = "Loopback or private bind address.";
          };
          port = mkOption {
            type = types.port;
            description = "Listening TCP port.";
          };
          url = mkOption {
            type = types.str;
            description = "Base HTTP URL of the proxy listener.";
          };
          upstreamUrl = mkOption {
            type = types.str;
            description = "Single upstream provider URL behind this listener.";
          };
          readyFile = mkOption {
            type = types.str;
            description = "XDG_RUNTIME_DIR-relative readiness marker written by ExecStartPost.";
          };
          apiFamily = mkOption {
            type = types.enum ["openai" "anthropic"];
            default = "openai";
            description = "Upstream wire API family.";
          };
          package = mkOption {
            type = types.package;
            description = "Proxy CLI package.";
          };
          probe = mkOption {
            type = types.str;
            description = "Health-probe command prefix used to check proxy readiness.";
          };
        };
      });
      default = {};
      description = "LLM proxy listeners published by headroom/proxy features and consumed by agent clients.";
    };

    clients = mkOption {
      type = types.attrsOf (types.submodule {
        options = {
          enable = lib.mkEnableOption "register this agent client with the shared harness core";
          guidePath = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = "Home-relative path where agent-harness writes the generated client guide.";
          };
          retrieveHint = mkOption {
            type = types.str;
            default = "`headroom_retrieve` by hash";
            description = "Client-specific recovery instruction for compressed output.";
          };
          extraGuide = mkOption {
            type = types.str;
            default = "";
            description = "Additional client-specific rules appended to the shared guide.";
          };
          useRtk = mkOption {
            type = types.nullOr types.bool;
            default = null;
            description = "Override whether this client advertises RTK (null = inherit local.ai.capabilities.rtk).";
          };
          headroomAvailable = mkOption {
            type = types.bool;
            default = true;
            description = "Whether the client adapter can use the published Headroom listeners.";
          };
          useHeadroom = mkOption {
            type = types.nullOr types.bool;
            default = null;
            description = "Use Headroom when available (null inherits availability, false disables compression and recovery hints).";
          };
        };
      });
      default = {};
      description = "Agent clients registered with agent-harness (N + M capability bus).";
    };
  };

  nixosOptions = {
    inherit context;
    features = features.actualFeatureOptions nixosFeatureNames;

    users = mkOption {
      default = {};
      type = types.attrsOf (types.submodule ({options, ...}: {
        options = {
          enable = mkOption {
            type = types.bool;
            default = true;
          };
          accountModule = mkOption {
            type = types.deferredModule;
            default = {};
            description = "Native NixOS user account module for this managed user.";
          };
          homeModule = mkOption {
            type = types.deferredModule;
            default = {};
            description = "Native user profile module for this managed user.";
          };
          features = features.selectionOptions userFeatureNames;
          featureSelectionLocations = mkOption {
            type = types.lazyAttrsOf (types.listOf types.str);
            internal = true;
            readOnly = true;
          };
        };
        config.featureSelectionLocations =
          lib.mapAttrs (_: feature: map (definition: toString definition.file) feature.enable.definitionsWithLocations)
          options.features;
      }));
    };
  };
in {
  nixosModule = {
    _file = toString ./options.nix;
    options.local = nixosOptions;
  };
  userModule = {
    _file = toString ./options.nix;
    imports = [./profile.nix ./files.nix ./xdg.nix];
    options.local = {
      user = homeUser;
      inherit context;
      ai = aiContract;
      features = features.actualFeatureOptions userFeatureNames;
    };
  };
}

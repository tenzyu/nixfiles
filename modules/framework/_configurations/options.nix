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

  relativePathType =
    types.addCheck types.nonEmptyStr
    (path: !(lib.hasPrefix "/" path) && !(lib.elem ".." (lib.splitString "/" path)));

  proxyType = types.submodule ({config, ...}: {
    options = {
      unitName = mkOption {
        type = types.nonEmptyStr;
        description = "systemd user unit name for this proxy listener.";
      };
      address = mkOption {
        type = types.nonEmptyStr;
        default = "127.0.0.1";
        description = "Loopback or private bind address.";
      };
      port = mkOption {
        type = types.port;
        description = "Listening TCP port.";
      };
      url = mkOption {
        type = types.enum ["http://${config.address}:${toString config.port}"];
        default = "http://${config.address}:${toString config.port}";
        description = "Base HTTP URL of the proxy listener, derived from address and port.";
      };
      upstreamUrl = mkOption {
        type = types.strMatching "https?://.+";
        description = "Single upstream provider URL behind this listener.";
      };
      readyFile = mkOption {
        type = types.nonEmptyStr;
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
        type = types.nonEmptyStr;
        description = "Health-probe command prefix used to check proxy readiness.";
      };
    };
  });

  toolsType = types.submodule {
    options = {
      harness = mkOption {
        type = types.nullOr types.package;
        default = null;
        description = "Launcher for required hook guards. A missing release fails closed.";
      };
      diffBlast = mkOption {
        type = types.nullOr types.package;
        default = null;
        description = "Combined review tool for semantic and dependency search.";
      };
      rtk = mkOption {
        type = types.nullOr types.package;
        default = null;
        description = "RTK package published for agent hook dispatchers.";
      };
    };
  };

  allUnique = values: builtins.length values == builtins.length (lib.unique values);

  aiAssertions = ai: let
    proxies = lib.attrValues ai.proxies;
    enabledGuidePaths =
      lib.filter (path: path != null)
      (map (client: client.guidePath) (lib.filter (client: client.enable) (lib.attrValues ai.clients)));
  in [
    {
      assertion = ai.capabilities.headroom == (ai.proxies != {});
      message = "local.ai.capabilities.headroom must match whether local.ai.proxies is non-empty.";
    }
    {
      assertion = !ai.capabilities.rtk || ai.tools.rtk != null;
      message = "local.ai.capabilities.rtk requires local.ai.tools.rtk.";
    }
    {
      assertion = !ai.capabilities.harness || ai.tools.harness != null;
      message = "local.ai.capabilities.harness requires local.ai.tools.harness.";
    }
    {
      assertion = allUnique (map (proxy: proxy.unitName) proxies);
      message = "local.ai.proxies entries must use distinct unitName values.";
    }
    {
      assertion = allUnique (map (proxy: proxy.readyFile) proxies);
      message = "local.ai.proxies entries must use distinct readyFile paths.";
    }
    {
      assertion = allUnique (map (proxy: "${proxy.address}:${toString proxy.port}") proxies);
      message = "local.ai.proxies entries must bind distinct address:port endpoints.";
    }
    {
      assertion = allUnique enabledGuidePaths;
      message = "Enabled local.ai.clients entries must not share the same guidePath.";
    }
  ];

  context = {
    flakePath = nullable types.str;
  };

  homeUser = {
    email = mkOption {
      type = types.str;
      default = "";
    };
  };

  aiContract = ai: {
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

    tools = mkOption {
      type = toolsType;
      default = {};
      description = "Typed package slots published for coding agent hooks and review tooling.";
    };

    proxies = mkOption {
      type = types.attrsOf proxyType;
      default = {};
      description = "LLM proxy listeners published by headroom/proxy features and consumed by agent clients.";
    };

    clients = mkOption {
      type = types.attrsOf (types.submodule ({config, ...}: {
        options = {
          enable = lib.mkEnableOption "register this agent client";
          rtk = mkOption {
            type = types.nullOr types.package;
            readOnly = true;
            default =
              if ai.capabilities.rtk && config.useRtk != false
              then ai.tools.rtk
              else null;
            description = "RTK executable package selected for both dispatch and guidance.";
          };
          proxy = mkOption {
            type = types.nullOr proxyType;
            readOnly = true;
            default =
              if ai.capabilities.headroom && config.headroomAvailable && config.useHeadroom != false
              then ai.proxies.default or null
              else null;
            description = "Published default listener selected for this client.";
          };
          guidePath = mkOption {
            type = types.nullOr relativePathType;
            default = null;
            description = "Home-relative path where agent-harness writes the generated client guide.";
          };
          retrieveHint = mkOption {
            type = types.nonEmptyStr;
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
            description = "Use RTK for dispatch and guidance when available (null inherits availability).";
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
      }));
      default = {};
      description = "Agent clients and their selected tools.";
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
  userModule = {config, ...}: {
    _file = toString ./options.nix;
    imports = [./profile.nix ./files.nix ./xdg.nix];
    options.local = {
      user = homeUser;
      inherit context;
      ai = aiContract config.local.ai;
      features = features.actualFeatureOptions userFeatureNames;
    };
    config.assertions = aiAssertions config.local.ai;
  };
}

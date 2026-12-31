{config, ...}: let
  computeNetwork = config.local.compute.network;
  inherit (computeNetwork.endpoints) headroom codex-lb;
in {
  flake.modules.user.headroom = {
    config,
    lib,
    pkgs,
    ...
  }: let
    inherit (import ./_headroom/runtime.nix {inherit lib pkgs;}) package probe readyFile runtimeDirectory;
    cli = lib.getExe package;
    cfg = config.local.headroom;

    instanceType = lib.types.submodule ({name, ...}: {
      options = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Enable this Headroom proxy listener instance.";
        };
        unitName = lib.mkOption {
          type = lib.types.str;
          default =
            if name == "default"
            then "headroom"
            else "headroom-${name}";
          description = "systemd user service name for this listener.";
        };
        runtimeDirectory = lib.mkOption {
          type = lib.types.str;
          default =
            if name == "default"
            then runtimeDirectory
            else "${runtimeDirectory}-${name}";
          description = "RuntimeDirectory name under XDG_RUNTIME_DIR.";
        };
        description = lib.mkOption {
          type = lib.types.str;
          default = "Headroom proxy (${name})";
          description = "systemd unit description.";
        };
        address = lib.mkOption {
          type = lib.types.str;
          default = "127.0.0.1";
          description = "Bind address for this listener.";
        };
        port = lib.mkOption {
          type = lib.types.port;
          description = "Bind port for this listener.";
        };
        apiFamily = lib.mkOption {
          type = lib.types.enum ["openai" "anthropic"];
          default = "openai";
          description = "Upstream wire API family routed by this single-upstream listener.";
        };
        upstreamUrl = lib.mkOption {
          type = lib.types.str;
          description = "Single upstream base URL for this listener.";
        };
        protectRecent = lib.mkOption {
          type = lib.types.ints.positive;
          default = 4;
          description = "HEADROOM_PROTECT_RECENT tool output slots.";
        };
        extraArgs = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [];
          description = "Additional arguments appended to headroom proxy.";
        };
      };
    });

    enabledInstances = lib.filterAttrs (_: inst: inst.enable) cfg.instances;

    mkService = _name: inst: let
      upstreamFlag =
        if inst.apiFamily == "anthropic"
        then "--anthropic-api-url"
        else "--openai-api-url";
      url = "http://${inst.address}:${toString inst.port}";
      ready =
        if inst.runtimeDirectory == runtimeDirectory
        then readyFile
        else "${inst.runtimeDirectory}/ready";
      extra = lib.optionalString (inst.extraArgs != []) (" " + lib.escapeShellArgs inst.extraArgs);
    in {
      name = inst.unitName;
      value = {
        Unit.Description = inst.description;
        Service = {
          Environment = [
            "HEADROOM_OFFLINE=1"
            "HEADROOM_PROTECT_RECENT=${toString inst.protectRecent}"
            "HEADROOM_DISABLE_KOMPRESS=1"
            "HEADROOM_SKIP_UPSTREAM_CHECK=1"
          ];
          ExecStart = "${cli} proxy --host ${inst.address} --port ${toString inst.port} ${upstreamFlag} ${inst.upstreamUrl} --stateless --no-cache --no-rate-limit --no-subscription-tracking${extra}";
          RuntimeDirectory = inst.runtimeDirectory;
          UMask = "0077";
          ExecStartPost = "${probe} --retry 30 --retry-connrefused --retry-delay 1 -o %t/${ready} ${url}/readyz";
          Restart = "on-failure";
          RestartSec = 5;
        };
        Install.WantedBy = ["default.target"];
      };
    };
  in {
    options.local.headroom = {
      defaultDescription = lib.mkOption {
        type = lib.types.str;
        default = "Default Headroom proxy";
        description = "systemd unit description for the default listener.";
      };
      instances = lib.mkOption {
        type = lib.types.attrsOf instanceType;
        default = {};
        description = "Isolated single-upstream Headroom listeners keyed by provider/API family.";
      };
    };

    config = lib.mkMerge [
      (lib.mkIf config.local.features.headroom.enable {
        local.headroom.instances.default = lib.mkDefault {
          description = cfg.defaultDescription;
          address = headroom.address;
          port = headroom.port;
          apiFamily = "openai";
          upstreamUrl = codex-lb.url;
        };
      })
      (lib.mkIf (enabledInstances != {}) {
        home.packages = [package];
        systemd.user.services = lib.mapAttrs' mkService enabledInstances;
        local.ai.capabilities.headroom = true;
        local.ai.proxies =
          lib.mapAttrs (_name: inst: {
            inherit (inst) unitName address port upstreamUrl apiFamily;
            url = "http://${inst.address}:${toString inst.port}";
            readyFile =
              if inst.runtimeDirectory == runtimeDirectory
              then readyFile
              else "${inst.runtimeDirectory}/ready";
            inherit package probe;
          })
          enabledInstances;
      })
    ];
  };
}

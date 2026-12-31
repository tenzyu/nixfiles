mkRuntime: {
  config,
  helpers,
  lib,
  pkgs,
  ...
}: let
  cfg = config.local.splitcast;
  enabled = name: helpers.featureEnabled name config.local.features;
  capture = enabled "splitcast-capture";
  production = enabled "splitcast-production";
  role =
    if production
    then "production"
    else "capture";
  runtime = mkRuntime pkgs {
    inherit role;
    inherit (cfg) package rustCandidate settings configFile environment;
    inherit (config.home) homeDirectory;
  };
  json = pkgs.formats.json {};
in {
  options.local.splitcast = {
    package = lib.mkOption {
      type = lib.types.package;
      default =
        (mkRuntime pkgs {
          inherit role;
          inherit (config.home) homeDirectory;
        }).package;
      description = "SplitCast package with example, rnnoise, and obs passthru attributes.";
    };
    rustCandidate = lib.mkEnableOption "the experimental SplitCast Rust agent";
    settings = lib.mkOption {
      type = lib.types.attrsOf json.type;
      default = {};
      description = "SplitCast TOML overrides. Use credential paths for secrets.";
    };
    configFile = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Absolute runtime configuration path. Null selects the generated TOML.";
    };
    environment = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = {};
      description = "Environment variables for the SplitCast agent.";
    };
  };

  config = lib.mkIf (capture || production) {
    assertions =
      runtime.assertions
      ++ [
        {
          assertion = !(capture && production);
          message = "SplitCast supports one agent role per user.";
        }
      ];
    home.packages = [cfg.package];
    xdg.configFile."splitcast/${role}.toml".source = runtime.generated;
    systemd.user.services.${runtime.name} = runtime.unit;
  };
}

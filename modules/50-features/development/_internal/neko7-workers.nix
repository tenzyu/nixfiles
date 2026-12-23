{
  lib,
  pkgs,
}: let
  # A new isolated execution profile needs only a name and one of these
  # existing policies. Build privilege is not a selectable exec policy.
  profiles = {
    default = "ordinary";
    loopback = "isolated";
    benchmark = "benchmark";
  };
  worker = suffix: profile: mode: {
    inherit profile;
    queue = "neko7-" + suffix;
    unit = "neko7-mcp-" + suffix;
    privateNetwork = mode == "isolated" || mode == "benchmark";
    exclusiveSingleCpu = mode == "benchmark";
  };
  workers = assert lib.assertMsg (profiles.default
    == "ordinary"
    && lib.all (
      name:
        builtins.match "[a-z][a-z0-9-]*" name
        != null
        && (name == "default" || lib.elem profiles.${name} ["isolated" "benchmark"])
    ) (lib.attrNames profiles)) "Invalid MCP execution profile";
    [(worker "build" null "ordinary")]
    ++ lib.mapAttrsToList (
      profile: mode:
        worker (
          if profile == "default"
          then "exec"
          else "exec-" + profile
        )
        profile
        mode
    )
    profiles;
in {
  inherit workers;
  file = pkgs.writeText "neko7-workers.json" (builtins.toJSON workers);
}

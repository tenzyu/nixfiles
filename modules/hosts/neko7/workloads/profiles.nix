{
  config,
  helpers,
  lib,
  ...
}: let
  home = config.local.profiles.tenzyu;
  profiles = "${home.xdg.stateHome}/nix/profiles";
  enabled = feature: helpers.featureEnabled feature home.local.features;
in {
  system.preSwitchChecks."${config.networking.hostName}-workload-profiles" = ''
    ${lib.optionalString (enabled "t3code-neko7") ''
      if ! test -L ${lib.escapeShellArg home.local.t3code.profile} ||
         ! test -x ${lib.escapeShellArg "${home.local.t3code.profile}/bin/t3"}; then
        echo "Seed the T3 runtime profile as the service user before activation." >&2
        exit 1
      fi
    ''}
    ${lib.optionalString (enabled "splitcast-production-profile") ''
      if ! test -L ${lib.escapeShellArg "${profiles}/splitcast-production"} ||
         ! test -r ${lib.escapeShellArg "${profiles}/splitcast-production/share/systemd/user/splitcast-production.service"} ||
         ! test -r ${lib.escapeShellArg "${profiles}/splitcast-production/share/splitcast/production.toml"}; then
        echo "Seed the gated SplitCast production profile before activation." >&2
        exit 1
      fi
    ''}
    true
  '';
}

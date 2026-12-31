{
  pkgs,
  defaultPackage,
}: {
  role,
  homeDirectory,
  package ? defaultPackage,
  rustCandidate ? false,
  settings ? {},
  configFile ? null,
  environment ? {},
}: let
  inherit (pkgs) lib;
  name = "splitcast-${role}";
  defaults = builtins.fromJSON (builtins.readFile package.example);
  roleDefaults = {
    inherit role;
    audio.rnnoise_plugin = "${package.rnnoise}/lib/ladspa/librnnoise_ladspa.so";
    obs.binary = "${package.obs}/bin/obs";
    peer =
      {
        ssh_host =
          if role == "production"
          then "capture-host"
          else "production-host";
      }
      // lib.optionalAttrs (role == "production") {
        control_port = 17871;
        remote_control_port = 17870;
        forward_control_port = 17873;
        token_file = "~/.config/splitcast/production.token";
        remote_token_file = "~/.config/splitcast/control.token";
      };
  };
  merged = lib.recursiveUpdate (lib.recursiveUpdate defaults roleDefaults) settings;
  generated = (pkgs.formats.toml {}).generate "${name}.toml" merged;
  configPath =
    if configFile == null
    then toString generated
    else configFile;
  command = action:
    pkgs.writeShellScript "splitcast-${action}" ''
      exec ${lib.getExe package} ${action} --config ${lib.escapeShellArg configPath}
    '';
  gated = pkgs.writeShellScript "splitcast-migration-gated" ''
    echo 'SplitCast service is disabled pending Rust parity and explicit cutover approval.' >&2
    exit 1
  '';
  unit = {
    Unit = {
      Description = "SplitCast ${role} control agent";
      After = ["network.target"];
      StartLimitIntervalSec = 60;
      StartLimitBurst = 3;
    };
    Service =
      {
        Type = "simple";
        LimitCORE = 0;
        ExecStart = toString (
          if rustCandidate
          then command "agent"
          else gated
        );
        Environment = lib.mapAttrsToList (key: value: "${key}=${value}") environment;
        Restart = "on-failure";
        RestartSec = 5;
        KillMode = "control-group";
        TimeoutStopSec = 25;
        ExecStopPost = toString (command "cleanup");
        SendSIGKILL = true;
        UMask = "0077";
        WorkingDirectory = homeDirectory;
        CPUWeight = 25;
        Nice = 10;
        MemoryMax = "2G";
      }
      // lib.optionalAttrs rustCandidate {ExecStop = toString (command "stop");};
    Install.WantedBy = [];
  };
  assertions = [
    {
      assertion = lib.hasPrefix "/" configPath;
      message = "local.splitcast.configFile must be an absolute path.";
    }
    {
      assertion = merged.role == role;
      message = "local.splitcast.settings.role must match the selected role.";
    }
  ];
  unitSections = lib.mapAttrs (_: lib.filterAttrs (_: value: value != [])) unit;
in {
  inherit name package generated unit assertions;
  unitFile = assert lib.assertMsg (lib.all (entry: entry.assertion) assertions)
  (lib.concatStringsSep "\n" (map (entry: entry.message) (lib.filter (entry: !entry.assertion) assertions)));
    pkgs.writeTextFile {
      name = "${name}.service";
      destination = "/${name}.service";
      text = lib.generators.toINI {
        listsAsDuplicateKeys = true;
        mkKeyValue = key: value: "${key}=${
          if builtins.isBool value
          then lib.boolToString value
          else toString value
        }";
      } (lib.filterAttrs (_: section: section != {}) unitSections);
    }
    + "/${name}.service";
}

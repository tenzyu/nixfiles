{
  perSystem = {
    lib,
    pkgs,
    system,
    ...
  }: {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      retain-neko5 =
        pkgs.runCommand "retain-neko5" {
          nativeBuildInputs = [pkgs.nix pkgs.jq];
        } ''
          bash ${./test-retain-neko5.sh} ${./retain-neko5.sh}
          touch "$out"
        '';
    };
  };

  configurations.nixos.neko7.module = {
    config,
    lib,
    pkgs,
    ...
  }: let
    uplink = config.networking.nat.externalInterface;
    telemetry = pkgs.writeText "nixfiles-host-telemetry.py" (builtins.readFile ../../../../operations/system/telemetry.py);
    state = "/var/lib/nixbuilder";
    forcedCommand = pkgs.writeShellScript "nixfiles-builder-command" ''
      ${lib.optionalString (uplink != null) ''
        if [[ "''${SSH_ORIGINAL_COMMAND-}" == nixfiles-build-telemetry-v1 ]]; then
          exec ${pkgs.python3}/bin/python3 -u ${telemetry} ${lib.escapeShellArg uplink}
        fi
      ''}
      if [[ ''${SSH_ORIGINAL_COMMAND-} == nixfiles-retain-neko5-v1* ]]; then
        export NIX_REMOTE=daemon PATH=${config.nix.package}/bin
        exec ${pkgs.runtimeShell} ${./retain-neko5.sh} ${state}/neko5
      fi
      exec ${config.nix.package}/bin/nix-daemon --stdio
    '';
  in {
    config = lib.mkIf config.local.features.nix-remote-builder.enable {
      users.users.nixbuilder.openssh.authorizedKeys.keys = [
        "restrict,command=\"${forcedCommand}\" ${lib.removeSuffix "\n" (builtins.readFile ./neko5-nixbuilder.pub)}"
      ];
    };
  };
}

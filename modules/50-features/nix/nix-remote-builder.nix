{...}: {
  flake.modules.nixos.nix-remote-builder = {
    config,
    lib,
    pkgs,
    ...
  }: let
    uplink = config.networking.nat.externalInterface;
    telemetry = pkgs.writeText "nixfiles-host-telemetry.py" (builtins.readFile ../../../tools/operator/telemetry.py);
    state = "/var/lib/nixbuilder";
    forcedCommand = pkgs.writeShellScript "nixfiles-builder-command" ''
      ${lib.optionalString (uplink != null) ''
        if [[ "''${SSH_ORIGINAL_COMMAND-}" == nixfiles-build-telemetry-v1 ]]; then
          exec ${pkgs.python3}/bin/python3 -u ${telemetry} ${lib.escapeShellArg uplink}
        fi
      ''}
      if [[ ''${SSH_ORIGINAL_COMMAND-} == nixfiles-retain-neko5-v1* ]]; then
        export NIX_REMOTE=daemon PATH=${config.nix.package}/bin
        exec ${pkgs.runtimeShell} ${../../../tools/operator/retain-neko5.sh} ${state}/neko5
      fi
      exec ${config.nix.package}/bin/nix-daemon --stdio
    '';
  in {
    config = lib.mkIf config.local.features.nix-remote-builder.enable {
      systemd.tmpfiles.rules = ["d ${state} 0700 nixbuilder nixbuilder -"];
      users.groups.nixbuilder = {};
      users.users.nixbuilder = {
        isSystemUser = true;
        group = "nixbuilder";
        useDefaultShell = true;
        openssh.authorizedKeys.keys = [
          "restrict,command=\"${forcedCommand}\" ${lib.removeSuffix "\n" (builtins.readFile ./neko5-nixbuilder.pub)}"
        ];
      };
      nix.settings = {
        # Required by ssh-ng remote builds per the Nix distributed-build
        # manual. Restrict access at the authorized key; do not drop trust
        # without independently proving the distributed build path.
        trusted-users = ["nixbuilder"];
      };
    };
  };
}

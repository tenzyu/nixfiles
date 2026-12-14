{...}: {
  flake.modules.nixos.nix-remote-builder = {
    config,
    lib,
    pkgs,
    ...
  }: let
    uplink = config.networking.nat.externalInterface;
    telemetry = pkgs.writeText "nixfiles-host-telemetry.py" (builtins.readFile ../../../tools/operator/telemetry.py);
    # Exact, read-only command; every other request retains the native daemon.
    forcedCommand = pkgs.writeShellScript "nixfiles-builder-command" ''
      ${lib.optionalString (uplink != null) ''
        if [[ "''${SSH_ORIGINAL_COMMAND-}" == nixfiles-build-telemetry-v1 ]]; then
          exec ${pkgs.python3}/bin/python3 -u ${telemetry} ${lib.escapeShellArg uplink}
        fi
      ''}
      exec ${config.nix.package}/bin/nix-daemon --stdio
    '';
  in {
    config = lib.mkIf config.local.features.nix-remote-builder.enable {
      users.groups.nixbuilder = {};
      users.users.nixbuilder = {
        isSystemUser = true;
        group = "nixbuilder";
        useDefaultShell = true;
        # ssh-ng needs a trusted remote daemon account. This *one key*
        # may only start the Nix stdio daemon or read host counters: no shell,
        # forwarding, agent, X11, PTY or user rc.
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

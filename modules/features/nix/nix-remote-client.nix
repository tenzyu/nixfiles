{self, ...}: {
  flake.modules.nixos.nix-remote-client = {
    config,
    lib,
    ...
  }: {
    config = lib.mkIf config.local.features.nix-remote-client.enable {
      preservation.preserveAt.nix-remote-client = lib.mkIf config.preservation.enable {
        persistentStoragePath = "/persist";
        directories = [
          {
            directory = "/root/.ssh";
            inInitrd = true;
            mode = "0700";
          }
        ];
      };

      boot.initrd.systemd.services = lib.mkIf config.preservation.enable {
        check-state.script = lib.mkAfter (
          lib.concatMapStringsSep "\n" (machine:
            lib.optionalString (machine.sshKey != null) "require_file ${lib.escapeShellArg machine.sshKey}")
          config.nix.buildMachines
        );
      };
      nix.distributedBuilds = true;
      nix.settings.builders-use-substitutes = true;
    };
  };

  perSystem = {
    lib,
    pkgs,
    system,
    ...
  }: {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      nix-remote-client-preservation = import ../../../tests/hardware/preservation-owner.nix {
        inherit lib pkgs;
        host = self.nixosConfigurations.neko5;
        owner = "nix-remote-client";
        path = "/root/.ssh";
      };
    };
  };
}

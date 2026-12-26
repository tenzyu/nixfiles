{
  config,
  lib,
  ...
}: {
  config = lib.mkIf (config.preservation.enable && config.sops.age.keyFile != null) {
    boot.initrd.systemd.services.check-state.script = lib.mkAfter ''
      require_file ${lib.escapeShellArg config.sops.age.keyFile}
    '';
    preservation.preserveAt.sops-nix = {
      persistentStoragePath = "/persist";
      directories = [
        {
          directory = builtins.dirOf config.sops.age.keyFile;
          mode = "0700";
          inInitrd = true;
        }
      ];
    };
  };
}

{
  config,
  lib,
  ...
}: {
  preservation.preserveAt.sops-nix = lib.mkIf (config.preservation.enable && config.sops.age.keyFile != null) {
    persistentStoragePath = "/persist";
    directories = [
      {
        directory = builtins.dirOf config.sops.age.keyFile;
        mode = "0700";
        inInitrd = true;
      }
    ];
  };
}

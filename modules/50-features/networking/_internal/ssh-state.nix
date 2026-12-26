{
  config,
  lib,
  ...
}: {
  preservation.preserveAt.ssh = lib.mkIf (config.preservation.enable && config.services.openssh.enable) {
    persistentStoragePath = "/persist";
    files =
      lib.concatMap (key: [
        {
          file = key.path;
          inInitrd = true;
          mode = "0600";
        }
        {
          file = "${key.path}.pub";
          inInitrd = true;
          mode = "0644";
        }
      ])
      config.services.openssh.hostKeys;
  };
}

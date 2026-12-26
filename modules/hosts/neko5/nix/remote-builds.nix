{
  configurations.nixos.neko5.module = {
    config,
    lib,
    ...
  }: {
    config = lib.mkIf config.local.features.nix-remote-client.enable {
      nix.buildMachines = [
        {
          hostName = "neko7";
          sshUser = "nixbuilder";
          sshKey = "/root/.ssh/neko7-nixbuilder";
          protocol = "ssh-ng";
          system = "x86_64-linux";
          maxJobs = 4;
          speedFactor = 1;
          supportedFeatures = ["big-parallel"];
        }
      ];
    };
  };
}

{self, ...}: {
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
          maxJobs = self.nixosConfigurations.neko7.config.nix.settings.max-jobs;
          speedFactor = 1;
          supportedFeatures = ["big-parallel"];
        }
      ];
    };
  };
}

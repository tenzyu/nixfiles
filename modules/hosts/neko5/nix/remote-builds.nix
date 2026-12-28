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

  perSystem = {
    lib,
    system,
    ...
  }: let
    hosts = self.nixosConfigurations;
    primary = hosts.neko5.config;
    server = hosts.neko7.config;
  in {
    hostContracts = lib.optionalAttrs (system == "x86_64-linux") {
      remote-builder-trust =
        lib.all (host: !hosts.${host}.config.nix.settings.accept-flake-config) ["neko5" "neko7"]
        && builtins.length server.users.users.nixbuilder.openssh.authorizedKeys.keys == 1
        && lib.all (key: lib.hasPrefix "restrict,command=" key && lib.hasInfix "-nixfiles-builder-command\" ssh-ed25519 " key)
        server.users.users.nixbuilder.openssh.authorizedKeys.keys
        && lib.elem "nixbuilder" server.nix.settings.trusted-users;
      remote-builder-connection =
        primary.nix.settings.max-jobs
        == 0
        && lib.any (m:
          m.hostName
          == "neko7"
          && m.protocol == "ssh-ng"
          && m.sshUser == "nixbuilder"
          && m.maxJobs == server.nix.settings.max-jobs)
        primary.nix.buildMachines;
    };
  };
}

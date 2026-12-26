{
  inputs,
  lib,
  self,
  ...
}: {
  # Make native sops-nix options available through the normal NixOS module
  # graph. Actual encrypted secrets must be defined by their consumers.
  flake.modules.nixos.sops-nix = {
    config,
    lib,
    ...
  }: {
    imports = [inputs.sops-nix.nixosModules.sops ./_sops-nix-state.nix];

    config = lib.mkIf config.local.features.sops-nix.enable {
      # Provision a distinct, backed-up identity on each host before adding secrets.
      sops.age.keyFile = lib.mkDefault "/var/lib/sops-nix/key.txt";
      # Override upstream default imports rather than merging empty lists.
      sops.age.sshKeyPaths = [];
      sops.gnupg.sshKeyPaths = [];
    };
  };

  perSystem = {leafFixture, ...}: {
    frameworkSuites.configurations = {
      testSopsUsesProvisionedAgeIdentityOnNeko5AndNeko7 = {
        expr = lib.genAttrs ["neko5" "neko7"] (host: let
          inherit (self.nixosConfigurations.${host}) config;
        in {
          enabled = config.local.features.sops-nix.enable;
          inherit (config.sops.age) keyFile generateKey sshKeyPaths;
          gnupgSshKeyPaths = config.sops.gnupg.sshKeyPaths;
        });
        expected = lib.genAttrs ["neko5" "neko7"] (_: {
          enabled = true;
          keyFile = "/var/lib/sops-nix/key.txt";
          generateKey = false;
          sshKeyPaths = [];
          gnupgSshKeyPaths = [];
        });
      };
    };
    frameworkSuites.leaf.sops = let
      inherit (leafFixture) os;
      sysOn = os ["sops-nix"] {};
    in {
      expr = {
        keyFile = sysOn.sops.age.keyFile;
        ssh = sysOn.sops.age.sshKeyPaths;
        gnupg = sysOn.sops.gnupg.sshKeyPaths;
        noSecrets = sysOn.sops.secrets == {};
      };
      expected = {
        gnupg = [];
        keyFile = "/var/lib/sops-nix/key.txt";
        noSecrets = true;
        ssh = [];
      };
    };
  };
}

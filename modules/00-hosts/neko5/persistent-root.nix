{
  inputs,
  self,
  ...
}: {
  perSystem = {
    lib,
    pkgs,
    system,
    ...
  }: let
    trial = import ./_internal/trial.nix {inherit inputs;};
  in
    lib.mkIf (system == "x86_64-linux") {
      packages.neko5-trial = trial;
      packages.neko5-state-test =
        pkgs.runCommand "neko5-state-test" {
          requiredSystemFeatures = ["kvm"];
          nativeBuildInputs = with pkgs; [
            age
            sops
            mkpasswd
            openssh
            e2fsprogs
            qemu_kvm
            (python3.withPackages (p: [p.pexpect]))
          ];
        } ''
          python3 ${../../../scripts/hardware/test-neko5-state.py} ${trial} ${../../../scripts/hardware/neko5-state-image.sh} ${pkgs.closureInfo {rootPaths = [trial];}}/store-paths
          touch "$out"
        '';
      packages.neko5-persistent = let
        host = self.nixosConfigurations.neko5;
        cache = host.config.local.features.nix-cache-client.enable;
        candidate = host.extendModules {
          modules = [
            (import ./_internal/persistent-root.nix {
              device = host.config.fileSystems."/".device;
              requiredFiles =
                (map (machine: machine.sshKey) (builtins.filter (machine: machine.sshKey != null) host.config.nix.buildMachines))
                ++ lib.optional cache "/var/lib/nix-cache-client/nix.conf";
              preservation = inputs.preservation.nixosModules.default;
            })
            {
              preservation.preserveAt."/persist".directories = lib.optional cache {
                directory = "/var/lib/nix-cache-client";
                inInitrd = true;
              };
            }
          ];
        };
      in
        candidate.config.system.build.toplevel;
    };
}

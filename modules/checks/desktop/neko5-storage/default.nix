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
    inherit (self.nixosConfigurations) neko5;
    claims = host: builtins.fromJSON host.config.environment.etc."preservation.json".text;
    probe = enabled:
      neko5.extendModules {
        modules = [
          {
            preservation.preserveAt.fixture = lib.mkIf enabled {
              persistentStoragePath = "/persist";
              directories = ["/var/lib/fixture"];
              files = [
                {
                  file = "/etc/fixture";
                  inInitrd = true;
                }
              ];
            };
          }
        ];
      };
    added = lib.filter (item: item.owner == "fixture") (claims (probe true));
    guest = import ./_fixtures/vm.nix {inherit inputs self;};
  in
    lib.mkIf (system == "x86_64-linux") {
      checks.preservation =
        assert claims (probe false) == claims neko5;
        assert lib.sort builtins.lessThan (map (item: item.path) added) == ["/etc/fixture" "/var/lib/fixture"];
          pkgs.runCommand "preservation" {} ''
            cp ${neko5.config.local.features.ephemeral-btrfs.persistScript} persist.py
            cp ${./_fixtures/test-persist.py} test-persist.py
            ${pkgs.python3}/bin/python3 test-persist.py > "$out"
          '';
      deferredChecks.neko5-state-test = {
        runBy = "stateful";
        reason = "Requires KVM for Btrfs reboot and recovery tests.";
        check =
          pkgs.runCommand "neko5-state-test" {
            requiredSystemFeatures = ["kvm"];
            nativeBuildInputs = with pkgs; [
              age
              sops
              mkpasswd
              openssh
              btrfs-progs
              fakeroot
              qemu_kvm
              (python3.withPackages (p: [p.pexpect]))
            ];
          } ''
            python3 ${./_fixtures/test-neko5-state.py} ${guest} ${./_fixtures/neko5-state-image.sh} ${pkgs.closureInfo {rootPaths = [guest];}}/store-paths
            touch "$out"
          '';
      };
    };
}

{inputs, ...}: {
  perSystem = {
    lib,
    pkgs,
    system,
    ...
  }: let
    guest = import ./vm.nix {inherit inputs;};
  in
    lib.mkIf (system == "x86_64-linux") {
      deferredChecks.neko5-state-test = {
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
            python3 ${./test-neko5-state.py} ${guest} ${./neko5-state-image.sh} ${pkgs.closureInfo {rootPaths = [guest];}}/store-paths
            touch "$out"
          '';
      };
    };
}

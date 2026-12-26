{inputs, ...}: {
  perSystem = {
    lib,
    pkgs,
    system,
    ...
  }: let
    trial = import ./_internal/trial.nix {inherit inputs;};
  in
    lib.mkIf (system == "x86_64-linux") {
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
    };
}

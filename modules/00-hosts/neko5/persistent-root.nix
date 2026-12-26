{
  inputs,
  self,
  ...
}: {
  configurations.nixos.neko5.module = import ./_internal/persistent-root.nix inputs.preservation;

  perSystem = {
    lib,
    pkgs,
    system,
    ...
  }: let
    inherit (self.nixosConfigurations) neko5 neko7;
    owners = host: map (item: item.owner) (builtins.fromJSON host.config.environment.etc."preservation.json".text);
    changed = neko5.extendModules {
      modules = [
        {
          local.features = {
            iwd.enable = lib.mkForce false;
            bluetooth.enable = lib.mkForce true;
            nix-remote-client.enable = lib.mkForce false;
          };
        }
      ];
    };
    guest = import ./_internal/state-vm.nix {inherit inputs;};
  in
    lib.mkIf (system == "x86_64-linux") {
      checks.preservation =
        assert !neko7.config.preservation.enable;
        assert builtins.elem "iwd" (owners neko5);
        assert builtins.elem "nix-remote-client" (owners neko5);
        assert !(builtins.elem "iwd" (owners changed));
        assert !(builtins.elem "nix-remote-client" (owners changed));
        assert builtins.elem "bluetooth" (owners changed);
          pkgs.runCommand "preservation" {} ''
            cp ${../../../tools/operator/persist.py} persist.py
            cp ${../../../tools/operator/test-persist.py} test-persist.py
            ${pkgs.python3}/bin/python3 test-persist.py > "$out"
          '';
      packages.neko5-state-test =
        pkgs.runCommand "neko5-state-test" {
          requiredSystemFeatures = ["kvm"];
          nativeBuildInputs = with pkgs; [
            age
            sops
            mkpasswd
            openssh
            btrfs-progs
            e2fsprogs
            qemu_kvm
            (python3.withPackages (p: [p.pexpect]))
          ];
        } ''
          python3 ${../../../scripts/hardware/test-neko5-state.py} ${guest} ${../../../scripts/hardware/neko5-state-image.sh} ${pkgs.closureInfo {rootPaths = [guest];}}/store-paths
          touch "$out"
        '';
    };
}

{lib, ...}: {
  perSystem = {computeFixture, ...}: {
    frameworkSuites.configurations = {
      testQemuGuestFollowsSelectionAndNativeOverride = let
        guest = enabled: overrides: let
          host =
            (computeFixture.host.extendModules {
              modules = [{local.features.qemu-guest-profile.enable = lib.mkForce enabled;} overrides];
            }).config;
        in {
          agent = host.services.qemuGuest.enable;
          early = lib.intersectLists host.boot.initrd.kernelModules ["virtio_balloon" "virtio_console"];
          available = lib.intersectLists host.boot.initrd.availableKernelModules ["virtio_pci" "virtio_scsi" "virtio_blk" "virtio_net"];
        };
      in {
        expr = {
          selected = guest true {};
          disabled = (guest false {}).agent;
          override = (guest true {services.qemuGuest.enable = false;}).agent;
        };
        expected = {
          selected = {
            agent = true;
            early = ["virtio_balloon" "virtio_console"];
            available = ["virtio_pci" "virtio_scsi" "virtio_blk" "virtio_net"];
          };
          disabled = false;
          override = false;
        };
      };
    };
  };
}

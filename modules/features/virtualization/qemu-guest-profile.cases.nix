{
  lib,
  self,
  ...
}: {
  perSystem = {computeFixture, ...}: {
    frameworkSuites.configurations = {
      testQemuGuestFollowsSelectionAndNativeOverride = let
        # The host exercises the real initrd merge. Only the boolean
        # priority probes need a separate module fixpoint.
        native = computeFixture.host.options.services.qemuGuest.enable;
        agent = enabled: overrides:
          (lib.evalModules {
            modules = [
              self.modules.nixos.qemu-guest-profile
              {
                options = {
                  local.features.qemu-guest-profile.enable = lib.mkEnableOption "guest profile";
                  services.qemuGuest.enable = lib.mkOption {inherit (native) type default;};
                  boot.initrd.kernelModules = lib.mkOption {type = lib.types.listOf lib.types.str;};
                  boot.initrd.availableKernelModules = lib.mkOption {type = lib.types.listOf lib.types.str;};
                };
                config.local.features.qemu-guest-profile.enable = enabled;
              }
              overrides
            ];
          }).config.services.qemuGuest.enable;
        selected = let
          host = computeFixture.host.config;
        in {
          enabled = host.local.features.qemu-guest-profile.enable;
          agent = host.services.qemuGuest.enable;
          early = lib.intersectLists host.boot.initrd.kernelModules ["virtio_balloon" "virtio_console"];
          available = lib.intersectLists host.boot.initrd.availableKernelModules ["virtio_pci" "virtio_scsi" "virtio_blk" "virtio_net"];
        };
      in {
        expr = {
          inherit selected;
          disabled = agent false {};
          override = agent true {services.qemuGuest.enable = false;};
        };
        expected = {
          selected = {
            enabled = true;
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

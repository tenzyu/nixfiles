{
  flake.modules.nixos.neko5-hardware = {config, lib, ...}: {
    config = lib.mkIf config.local.features.neko5-hardware.enable {
      # Experimental host-local firmware compatibility fix. On BIOS 3.70,
      # GET_CAPABILITY succeeds but GET_CONNECTOR_CAPABILITY returns EBUSY
      # even after a late rebind. Remove when the upstream fix is verified.
      boot.kernelPatches = [
        {
          name = "neko5-ucsi-connector-busy-retry";
          patch = ./ucsi-connector-busy-retry.patch;
        }
      ];
    };
  };
}

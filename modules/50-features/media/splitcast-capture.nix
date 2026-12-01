{inputs, ...}: {
  flake.modules.nixos.splitcast-capture = {
    config,
    lib,
    ...
  }: {
    imports = [inputs.splitcast.nixosModules.default];
    config = lib.mkIf config.local.features.splitcast-capture.enable {
      services.splitcast = {
        enable = true;
        role = "capture";
      };
      nix.settings = import ./splitcast-cache.lib.nix;
    };
  };
  flake.modules.homeManager.splitcast-capture = {
    config,
    lib,
    ...
  }: {
    imports = [inputs.splitcast.homeManagerModules.default];
    options.local.splitcast.peerSshHost = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
    };
    config = lib.mkMerge [
      (lib.mkIf (config.local.splitcast.peerSshHost != null) {
        services.splitcast.settings.peer.ssh_host = config.local.splitcast.peerSshHost;
      })
      (lib.mkIf config.local.features.splitcast-capture.enable {
        services.splitcast = {
          enable = true;
          role = "capture";
          rustCandidate = lib.mkDefault false;
        };
      })
    ];
  };
}

{
  inputs,
  self,
  ...
}: {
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
      nix.settings = import ./_splitcast-cache.nix;
    };
  };
  flake.modules.user.splitcast-capture.imports = [
    {
      key = toString ./_splitcast-user.nix;
      imports = [(import ./_splitcast-user.nix self.lib.splitcastRuntime)];
    }
  ];
}

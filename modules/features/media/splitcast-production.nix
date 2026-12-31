{
  inputs,
  self,
  ...
}: {
  flake.modules.nixos.splitcast-production = {
    config,
    lib,
    ...
  }: {
    imports = [inputs.splitcast.nixosModules.default];
    config = lib.mkIf config.local.features.splitcast-production.enable {
      services.splitcast = {
        enable = true;
        role = "production";
      };
      nix.settings = import ./_splitcast-cache.nix;
    };
  };
  # The release profile owns the unit and TOML independently of the host generation.
  flake.modules.user.splitcast-production-profile = {
    config,
    lib,
    ...
  }: let
    profile = "${config.xdg.stateHome}/nix/profiles/splitcast-production";
  in {
    config = lib.mkIf config.local.features.splitcast-production-profile.enable {
      assertions = [
        {
          assertion = !config.local.features.splitcast-production.enable;
          message = "SplitCast production must have one user-unit owner (release profile or embedded user configuration).";
        }
      ];
      home.sessionPath = ["${profile}/bin"];
      xdg.configFile."splitcast/production.toml".source =
        "${profile}/share/splitcast/production.toml";
      xdg.configFile."systemd/user/splitcast-production.service".source =
        "${profile}/share/systemd/user/splitcast-production.service";
    };
  };
  flake.modules.user.splitcast-production.imports = [
    {
      key = toString ./_splitcast-user.nix;
      imports = [(import ./_splitcast-user.nix self.lib.splitcastRuntime)];
    }
  ];
}

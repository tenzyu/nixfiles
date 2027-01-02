{
  flake.modules.user.nix-tools = {
    config,
    helpers,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.nix-tools.enable {
      home.packages = with pkgs;
        [
          jq
          jqp
          zip
          crosspipe
        ]
        ++ lib.optional (!(helpers.featureEnabled "dua" config.local.features)) pkgs.ncdu;
    };
  };
}

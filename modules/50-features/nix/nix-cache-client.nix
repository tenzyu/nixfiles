{inputs, ...}: {
  flake.modules.nixos.nix-cache-client = {
    config,
    lib,
    pkgs,
    ...
  }: let
    enrollment = "/var/lib/nix-cache-client/nix.conf";
    publicCaches = lib.unique (config.nix.settings.substituters ++ (config.nix.settings.extra-substituters or []));
  in {
    imports = [(import "${inputs.selector4nix}/nix/modules/nixos.nix" {
      withSystem = throw "Use the pinned static selector4nix release package";
    })];
    config = lib.mkIf config.local.features.nix-cache-client.enable {
      # Enrollment is explicit, so initial deployment has no new cache
      # dependency and no unauthenticated key discovery over HTTP.
      nix.extraOptions = ''
        !include ${enrollment}
      '';
      services.selector4nix = {
        enable = true;
        package = pkgs.callPackage ../../../pkgs/selector4nix/package.nix {};
        configureSubstituter = "keep";
        enablePersistentCaching = false;
        logLevel = "warn";
        settings = {
          server = {ip = "127.0.0.1"; port = 5496;};
          network = {
            nar_info_timeout_secs = 8;
            tolerance_msecs = 10;
            # Harmonia Range is uncompressed; prefer full zstd streams.
            chunked_streaming = false;
          };
          proxy = {
            rewrite_to_target = "upstream";
            resolution_policy = "preference";
          };
          cache_info.priority = 10;
          cache = {
            nar_info_ttl_secs = 30;
            nar_file_ttl_secs = 30;
          };
          substituters =
            (map (url: {inherit url; priority = 40;}) publicCaches)
            ++ [{url = "http://neko7:5000/"; priority = 50;}];
        };
      };
      systemd.services.selector4nix.unitConfig.ConditionPathExists = enrollment;
    };
  };
}

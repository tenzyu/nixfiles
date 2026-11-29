{
  flake.modules.homeManager.obs-studio = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.obs-studio.enable {
      # Keep the upstream package and its binary-cache eligibility.
      programs.obs-studio = {
        enable = true;
        plugins = with pkgs.obs-studio-plugins; [
          obs-stroke-glow-shadow
          obs-vkcapture
        ];
      };
    };
  };
}

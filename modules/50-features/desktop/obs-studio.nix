{
  flake.modules.homeManager.obs-studio = {
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.local.obsCapture;
    capture = assert pkgs.obs-studio-plugins.obs-vkcapture.version == "1.5.5";
      pkgs.obs-studio-plugins.obs-vkcapture.overrideAttrs (old: {
        patches = (old.patches or []) ++ [
          ../../../experiments/obs-vkcapture/acquisition-pacing.patch
          ../../../experiments/obs-vkcapture/obs-clock-phase.patch
        ];
      });
    launcher = pkgs.writeShellScriptBin "osu-lazer-capture" ''
      export SDL_EGL_LIBRARY="${lib.getLib pkgs.libGL}/lib/libEGL.so.1"
      export SDL_VIDEO_DRIVER=wayland
      export OSU_GRAPHICS_RENDERER=gl
      export OSU_GRAPHICS_SURFACE=OpenGL
      export OBS_VKCAPTURE_GL_FPS="''${OBS_VKCAPTURE_GL_FPS:-60}"
      exec ${pkgs.coreutils}/bin/env -u OBS_VKCAPTURE_GLVULKAN \
        ${capture}/bin/obs-gamecapture osu-lazer "$@"
    '';
  in {
    options.local.obsCapture.enable = lib.mkEnableOption "explicit osu! game capture launcher and matching OBS receiver";
    config = lib.mkIf config.local.features.obs-studio.enable {
      programs.obs-studio.enable = true;
      programs.obs-studio.plugins = lib.mkIf cfg.enable [capture];
      home.packages = lib.mkIf cfg.enable [launcher];
    };
  };
}

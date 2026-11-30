{inputs, ...}: {
  flake.modules.homeManager.obs-studio = {
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.local.obsCapture;
    zeroReady = cfg.zero.enable && cfg.zero.proxyPackage != null && builtins.pathExists cfg.zero.source;
    zeroPlugin = pkgs.callPackage "${cfg.zero.source}/plugin.nix" {
      obs-studio = config.programs.obs-studio.package;
    };
    zeroLauncher = pkgs.writeShellScriptBin "osu-lazer-zero" ''
      export PATH="${lib.makeBinPath [pkgs.coreutils pkgs.bash]}:$PATH"
      export SDL_EGL_LIBRARY="${lib.getLib pkgs.libGL}/lib/libEGL.so.1"
      export SDL_VIDEO_DRIVER=wayland
      export OSU_GRAPHICS_RENDERER=gl
      export OSU_GRAPHICS_SURFACE=OpenGL
      export ZC_OBS_PROXY="${lib.getExe' cfg.zero.proxyPackage "zc-obs-proxy"}"
      exec ${pkgs.bash}/bin/bash ${cfg.zero.source}/launch.sh session
    '';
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
    options.local.obsCapture = {
      enable = lib.mkEnableOption "explicit osu! game capture launcher and matching OBS receiver";
      zero = {
        enable = lib.mkEnableOption "experimental original-allocation OBS source and single-terminal launcher";
        source = lib.mkOption {
          type = lib.types.path;
          default = "${inputs.splitcast}/splitcast-zero/domains/capture/obs-native";
          description = "Splitcast Zero OBS capture source; normally supplied by the existing splitcast input.";
        };
        proxyPackage = lib.mkOption {
          type = lib.types.nullOr lib.types.package;
          default = lib.attrByPath ["packages" pkgs.stdenv.hostPlatform.system "splitcast-zero-obs-proxy"] null inputs.splitcast;
          description = "Reproducibly built Splitcast Zero proxy containing bin/zc-obs-proxy.";
        };
      };
    };
    config = lib.mkIf config.local.features.obs-studio.enable {
      assertions = [
        {
          assertion = !cfg.zero.enable || cfg.enable;
          message = "local.obsCapture.zero.enable requires local.obsCapture.enable (Phase4ms fallback).";
        }
        {
          assertion = !cfg.zero.enable || zeroReady;
          message = "Splitcast Zero requires its OBS source and reproducibly packaged proxy; update the splitcast input after upstream integration.";
        }
      ];
      programs.obs-studio.enable = true;
      programs.obs-studio.plugins = lib.mkIf cfg.enable ([capture] ++ lib.optional zeroReady zeroPlugin);
      home.packages = lib.mkIf cfg.enable ([launcher] ++ lib.optional zeroReady zeroLauncher);
    };
  };
}

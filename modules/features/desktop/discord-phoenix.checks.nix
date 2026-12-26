{self, ...}: {
  perSystem = {
    lib,
    pkgs,
    system,
    ...
  }: let
    hosts = self.nixosConfigurations;
    package = import ../../../tests/desktop/selected-package.nix {
      inherit lib;
      home = self.nixosConfigurations.neko5.config.home-manager.users.tenzyu;
    };
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      # Exercise the actual launcher with a stand-in media process; Phoenix
      # itself is manually installed and is not a Nix build input.
      phoenix-runtime = pkgs.runCommand "phoenix-runtime" {} ''
        export HOME="$TMPDIR/home"
        export XDG_CACHE_HOME="$TMPDIR/cache"
        export GST_REGISTRY_1_0="$TMPDIR/registry.bin"
        unset NIX_PROFILES NIX_LD_LIBRARY_PATH LD_LIBRARY_PATH LIBVA_DRIVERS_PATH
        unset GST_PLUGIN_PATH GST_PLUGIN_PATH_1_0 GST_PLUGIN_SYSTEM_PATH GST_PLUGIN_SYSTEM_PATH_1_0 GST_PLUGIN_SCANNER GST_PLUGIN_SCANNER_1_0
        app="$HOME/.local/opt/discord-phoenix/bin/discord-phoenix"
        mkdir -p "$(dirname "$app")" "$XDG_CACHE_HOME"
        ${lib.getBin hosts.neko5.pkgs.ffmpeg-headless}/bin/ffmpeg -hide_banner -loglevel error \
          -f lavfi -i testsrc2=size=64x64:rate=10 -f lavfi -i sine=frequency=440:sample_rate=44100 \
          -t 1 -c:v libx264 -pix_fmt yuv420p -c:a aac -y "$TMPDIR/sample.mp4"
        cat > "$app" <<'EOF'
        #!${pkgs.runtimeShell}
        set -eu
        test "$LIBVA_DRIVERS_PATH" = /run/opengl-driver/lib/dri
        test -x "$GST_PLUGIN_SCANNER_1_0"
        ${pkgs.python3}/bin/python3 - <<'PY'
        import ctypes
        import os

        for soname in ("libva.so.2", "libgstreamer-1.0.so.0", "libgstapp-1.0.so.0", "libgstvideo-1.0.so.0"):
            ctypes.CDLL(soname)
            assert any(os.path.isfile(os.path.join(p, soname))
                       for p in os.environ["NIX_LD_LIBRARY_PATH"].split(":")), soname
        PY
        gst=${lib.getBin hosts.neko5.pkgs.gst_all_1.gstreamer}/bin
        for element in filesrc queue fakesink appsrc appsink playbin decodebin qtdemux h264parse aacparse avdec_h264 avdec_aac vp8dec vp9dec; do
          "$gst/gst-inspect-1.0" "$element" > /dev/null
        done
        "$gst/gst-launch-1.0" -q filesrc location="$1" ! qtdemux name=demux \
          demux.video_0 ! queue ! h264parse ! avdec_h264 ! fakesink \
          demux.audio_0 ! queue ! aacparse ! avdec_aac ! fakesink
        EOF
        chmod +x "$app"
        ${package "discord-phoenix-native"}/bin/discord-phoenix-native "$TMPDIR/sample.mp4"
        touch "$out"
      '';
    };
  };
}

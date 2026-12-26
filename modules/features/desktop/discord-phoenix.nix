{
  flake.modules.nixos.discord-phoenix = {
    config,
    lib,
    ...
  }: {
    config = lib.mkIf config.local.features.discord-phoenix.enable {
      programs.nix-ld.enable = true;
    };
  };

  flake.modules.homeManager.discord-phoenix = {
    config,
    lib,
    pkgs,
    ...
  }: let
    gstLibraries = with pkgs.gst_all_1; [gstreamer gst-plugins-base];
    gstPlugins =
      gstLibraries
      ++ (with pkgs.gst_all_1; [
        gst-plugins-good
        gst-plugins-bad
        gst-libav
      ]);
    mediaLibraries = [pkgs.libva] ++ gstLibraries;
    libraries =
      (with pkgs; [
        alsa-lib
        libxkbcommon
        libxcb
        wayland
        vulkan-loader
        fontconfig.lib
        # The media engine loads these dynamically, so ldd misses them.
        pipewire
        libpulseaudio
      ])
      ++ mediaLibraries;
    # Keep the system variable fonts; use static CJK faces only for Phoenix.
    fontConfig = pkgs.writeText "discord-phoenix-fonts.conf" ''
      <?xml version="1.0"?>
      <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
      <fontconfig>
        <include>/etc/fonts/fonts.conf</include>
        <dir>${pkgs.noto-fonts-cjk-sans-static}/share/fonts</dir>
        <selectfont>
          <rejectfont>
            <glob>*/NotoSansCJK-VF.otf.ttc</glob>
          </rejectfont>
        </selectfont>
      </fontconfig>
    '';
    launcher = pkgs.writeShellScriptBin "discord-phoenix-native" ''
      # Scope the foreign runtime libraries to this manually installed app.
      export NIX_LD_LIBRARY_PATH="${lib.makeLibraryPath libraries}:''${NIX_LD_LIBRARY_PATH:-/run/current-system/sw/share/nix-ld/lib}"
      # Media helpers can bypass nix-ld. Expose only the dynamically loaded
      # media libraries here, retaining the active system GPU driver path.
      export LD_LIBRARY_PATH="${lib.makeLibraryPath mediaLibraries}:/run/opengl-driver/lib''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
      export LIBVA_DRIVERS_PATH="''${LIBVA_DRIVERS_PATH:-/run/opengl-driver/lib/dri}"
      # GStreamer discovers codecs independently of the ELF loader.
      export GST_PLUGIN_SYSTEM_PATH_1_0="${lib.makeSearchPath "lib/gstreamer-1.0" (map lib.getLib gstPlugins)}"
      export GST_PLUGIN_SCANNER_1_0="${lib.getLib pkgs.gst_all_1.gstreamer}/libexec/gstreamer-1.0/gst-plugin-scanner"
      export FONTCONFIG_FILE=${fontConfig}
      export LC_ALL=ja_JP.UTF-8
      export FC_LANG=ja
      exec "$HOME/.local/opt/discord-phoenix/bin/discord-phoenix" "$@"
    '';
  in {
    config = lib.mkIf config.local.features.discord-phoenix.enable {
      home.packages = [launcher];
      # Do not replace a user-created launcher or desktop entry.
      xdg.desktopEntries.discord-phoenix-native = {
        name = "Discord Phoenix (native)";
        exec = "${launcher}/bin/discord-phoenix-native";
        icon = "discord";
        terminal = false;
        categories = ["Network" "InstantMessaging"];
      };
    };
  };

  flake.modules.nixos._home-state = {
    config,
    helpers,
    ...
  }: {
    preservation.preserveAt.discord-phoenix = {
      persistentStoragePath = "/persist";
      users = helpers.mapUsersWithFeature "discord-phoenix" config (_: _: {
        directories = [".local/opt/discord-phoenix" ".config/discord-phoenix" ".local/share/discord-phoenix"];
      });
    };
  };
}

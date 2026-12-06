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
    libraries = with pkgs; [
      alsa-lib
      libxkbcommon
      libxcb
      wayland
      vulkan-loader
      fontconfig.lib
      # The media engine loads these dynamically, so ldd misses them.
      pipewire
      libpulseaudio
    ];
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
}

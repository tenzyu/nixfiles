{
  flake.local.featurePolicies.parsec.unfree = [
    "parsec-bin"
  ];

  flake.modules.homeManager.parsec = {
    config,
    lib,
    pkgs,
    ...
  }: let
    parsecPackage = pkgs.unstable.parsec-bin.overrideAttrs (_old: {
      version = "150_104a";
      src = pkgs.unstable.fetchurl {
        url = "https://builds.parsec.app/package/parsec-linux.deb";
        hash = "sha256-yKRAdxPXLcscWfCCl36B4bno/9Z50GZogs3kyKCCHdI=";
      };
    });

  in {
    config = lib.mkIf config.local.features.parsec.enable {
      home.packages = [
        (pkgs.writeShellApplication {
          name = "parsec-xwayland";
          runtimeInputs = [parsecPackage];
          text = ''
            set -euo pipefail

            export SDL_VIDEODRIVER=x11
            export GDK_BACKEND=x11
            export QT_QPA_PLATFORM=xcb

            export SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS=0
            export SDL_GAMECONTROLLER_IGNORE_DEVICES_EXCEPT=0x0000/0x0000
            export SDL_JOYSTICK_HIDAPI=0

            mkdir -p "$HOME/.parsec"
            cd "$HOME/.parsec"

            exec ${lib.escapeShellArg (lib.getExe parsecPackage)} "$@"
          '';
        })
      ];

      xdg.desktopEntries.parsec-xwayland = {
        name = "Parsec XWayland";
        genericName = "Remote Desktop Client";
        exec = "parsec-xwayland";
        terminal = false;
        categories = [
          "Network"
          "RemoteAccess"
        ];
        comment = "Run Parsec as an XWayland client under Hyprland.";
      };
    };
  };
}

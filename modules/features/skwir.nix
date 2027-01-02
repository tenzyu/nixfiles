{
  flake.modules.user.skwir = {
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.local.skwir;
    toml = pkgs.formats.toml {};
    settings = toml.generate "skwir-settings.toml" cfg.settings;
    checkedSettings = package:
      pkgs.runCommand "skwir-settings-checked.toml" {} ''
        export HOME="$TMPDIR/home" XDG_CONFIG_HOME="$TMPDIR/config" XDG_CACHE_HOME="$TMPDIR/cache"
        export XDG_STATE_HOME="$TMPDIR/state" XDG_DATA_HOME="$TMPDIR/data" XDG_RUNTIME_DIR="$TMPDIR/run"
        mkdir -m 700 "$HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_STATE_HOME" "$XDG_DATA_HOME" "$XDG_RUNTIME_DIR"
        ${lib.getExe package} cmd settings.check ${lib.escapeShellArg (builtins.toJSON {file = toString settings;})} >/dev/null
        cp ${settings} "$out"
      '';
    configure = package:
      if cfg.settings == {}
      then package
      else
        package.overrideAttrs (old: {
          # Skwir reads only the user config root and may rename invalid files.
          # Extend the existing shell wrapper so skw retains its viewer argv[0].
          postInstall =
            (old.postInstall or "")
            + ''
              install -Dm444 ${
                if cfg.checkSettings
                then checkedSettings package
                else settings
              } "$out/etc/xdg/skwir/settings.toml"
              sed -i "2i export XDG_CONFIG_HOME=$out/etc/xdg" "$out/bin/skwir"
              sed -i -E "s@^Exec=(skwir|skw) @Exec=$out/bin/\1 @" "$out"/share/applications/org.skwir.skwir*.desktop
            '';
        });
    portalConfig = desktop: "xdg-desktop-portal/${lib.optionalString (desktop != "common") "${desktop}-"}portals.conf";
  in {
    options.local.skwir = {
      package = lib.mkOption {
        type = lib.types.package;
        default = pkgs.skwir.override {
          fileChooser = cfg.fileChooser.enable;
          inherit (cfg) defaultFileManager;
        };
        apply = configure;
        description = "Skwir package installed in the user profile.";
      };
      settings = lib.mkOption {
        inherit (toml) type;
        default = {};
        description = "Nonempty settings select a read-only Skwir configuration in the package.";
      };
      checkSettings = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Validate declared settings with Skwir while building the package.";
      };
      defaultFileManager = lib.mkEnableOption "Skwir as the default directory handler";
      fileChooser = {
        enable = lib.mkEnableOption "Skwir as the portal file chooser";
        desktops = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = ["common"];
          description = "Desktops for which the portal routes file chooser calls to Skwir.";
        };
      };
    };

    config = lib.mkIf config.local.features.skwir.enable {
      home.packages = [cfg.package];
      xdg.mimeApps.defaultApplications."inode/directory" = lib.mkIf cfg.defaultFileManager (lib.mkBefore ["org.skwir.skwir.desktop"]);

      xdg.configFile = lib.mkIf cfg.fileChooser.enable (lib.genAttrs (map portalConfig cfg.fileChooser.desktops) (_: {
        text = lib.generators.toINI {} {
          preferred."org.freedesktop.impl.portal.FileChooser" = "skwir";
        };
      }));
      xdg.dataFile = lib.mkIf cfg.fileChooser.enable {
        "xdg-desktop-portal/portals/skwir.portal".source = "${cfg.package}/share/xdg-desktop-portal/portals/skwir.portal";
        "dbus-1/services/org.freedesktop.impl.portal.desktop.skwir.service".source = "${cfg.package}/share/dbus-1/services/org.freedesktop.impl.portal.desktop.skwir.service";
      };
    };
  };

  perSystem = {
    config,
    lib,
    pkgs,
    system,
    ...
  }: {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      skwir-config = import ./_skwir-check.nix {
        inherit lib pkgs;
        inherit (config.frameworkTesting.adapterFixture) profileWith;
        inherit (config.packages) skwir;
      };
    };
  };

  flake.modules.nixos._home-state = {
    config,
    helpers,
    ...
  }: {
    preservation.preserveAt.skwir = {
      persistentStoragePath = "/persist";
      users = helpers.mapUsersWithFeature "skwir" config (_: _: {
        directories = [".config/skwir" ".local/state/skwir"];
      });
    };
  };
}

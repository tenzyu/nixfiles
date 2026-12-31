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
    checkedSettings = pkgs.runCommand "skwir-settings-checked.toml" {} ''
      export HOME="$TMPDIR/home" XDG_CONFIG_HOME="$TMPDIR/config" XDG_CACHE_HOME="$TMPDIR/cache"
      export XDG_STATE_HOME="$TMPDIR/state" XDG_DATA_HOME="$TMPDIR/data" XDG_RUNTIME_DIR="$TMPDIR/run"
      mkdir -m 700 "$HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_STATE_HOME" "$XDG_DATA_HOME" "$XDG_RUNTIME_DIR"
      ${lib.getExe cfg.package} cmd settings.check ${lib.escapeShellArg (builtins.toJSON {file = toString settings;})} >/dev/null
      cp ${settings} "$out"
    '';
    portalConfig = desktop: "xdg-desktop-portal/${lib.optionalString (desktop != "common") "${desktop}-"}portals.conf";
  in {
    options.local.skwir = {
      package = lib.mkOption {
        type = lib.types.package;
        default = pkgs.skwir.override {
          fileChooser = cfg.fileChooser.enable;
          inherit (cfg) defaultFileManager;
        };
        description = "Skwir package installed in the user profile.";
      };
      settings = lib.mkOption {
        inherit (toml) type;
        default = {};
        description = "Skwir settings written to its XDG configuration directory.";
      };
      checkSettings = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Validate declared settings with Skwir while building the profile.";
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

      xdg.configFile =
        lib.optionalAttrs (cfg.settings != {}) {
          "skwir/settings.toml".source =
            if cfg.checkSettings
            then checkedSettings
            else settings;
        }
        // lib.optionalAttrs cfg.fileChooser.enable (lib.genAttrs (map portalConfig cfg.fileChooser.desktops) (_: {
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
    desktopFixture,
    lib,
    system,
    ...
  }: let
    inherit (desktopFixture) package;
  in {
    hostContracts = lib.optionalAttrs (system == "x86_64-linux") {
      skwir-version = let
        lock = builtins.fromJSON (builtins.readFile ../../../flake.lock);
        source = lock.nodes.${lock.nodes.${lock.root}.inputs.skwir};
      in
        source.original.ref == "v${(package "skwir").version}";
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

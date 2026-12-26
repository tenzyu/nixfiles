{inputs, ...}: {
  flake.modules.homeManager.osu-lazer = {
    config,
    lib,
    pkgs,
    ...
  }: let
    osu = inputs.osu-lazer.packages.${pkgs.stdenv.hostPlatform.system}.osu-lazer-bin;
    archiveTypes = {
      "application/x-osu-beatmap" = {
        extension = "osz";
        label = "osu! beatmap archive";
      };
      "application/x-osu-skin" = {
        extension = "osk";
        label = "osu! skin archive";
      };
    };
    mimePackage = pkgs.writeTextDir "share/mime/packages/osu-lazer.xml" ''
      <?xml version="1.0" encoding="UTF-8"?>
      <mime-info xmlns="http://www.freedesktop.org/standards/shared-mime-info">
      ${lib.concatStringsSep "\n" (lib.mapAttrsToList (mime: format: ''
          <mime-type type="${mime}">
            <comment>${format.label}</comment>
            <sub-class-of type="application/zip"/>
            <glob pattern="*.${format.extension}" weight="80"/>
          </mime-type>
        '')
        archiveTypes)}
      </mime-info>
    '';
    osuLauncher = pkgs.writeShellScriptBin "osu-lazer" ''
      set -euo pipefail

      # Gen9 i915 rejects Y_TILED_CCS for async flips. Scope the opt-in to
      # this process tree, not the desktop or other Mesa clients.
      ${lib.optionalString config.local.osuLazer.disableIntelCcs ''
        export INTEL_DEBUG="''${INTEL_DEBUG:+$INTEL_DEBUG,}noccs"
      ''}

      exec "${lib.getExe osu}" "$@"
    '';
  in {
    options.local.osuLazer.disableIntelCcs = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Disable Intel Mesa CCS only for the osu! launcher.";
    };

    config = lib.mkIf config.local.features.osu-lazer.enable {
      # Home Manager compiles shared-mime-info and desktop caches into the
      # profile; no mutable MIME database or file-manager-specific hook.
      home.packages = [osuLauncher mimePackage];
      xdg.mime.enable = true;
      xdg.mimeApps = {
        enable = true;
        defaultApplications = lib.mapAttrs (_: _: ["osu-lazer.desktop"]) archiveTypes;
      };

      xdg.desktopEntries.osu-lazer = {
        name = "osu! lazer";
        genericName = "Rhythm Game";
        exec = "osu-lazer %F";
        mimeType = lib.attrNames archiveTypes;
        terminal = false;
        categories = ["Game"];
        comment = "Launch osu! lazer or import archives.";
      };
    };
  };

  flake.modules.nixos._home-state = {
    config,
    helpers,
    ...
  }: {
    preservation.preserveAt.osu-lazer = {
      persistentStoragePath = "/persist";
      users = helpers.mapUsersWithFeature "osu-lazer" config (_: _: {
        directories = [".local/share/osu"];
      });
    };
  };
}

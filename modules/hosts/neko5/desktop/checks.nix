{
  inputs,
  self,
  ...
}: {
  perSystem = {
    pkgs,
    config,
    system,
    ...
  }: let
    inherit (inputs.nixpkgs) lib;
    host = self.nixosConfigurations.neko5;
    user = "tenzyu";
    hm = host.config.local.profiles.${user};
    mimeApps = hm.xdg.configFile."mimeapps.list";
    mimeAppsFile =
      if (mimeApps.text or null) != null
      then pkgs.writeText "mimeapps.list" mimeApps.text
      else mimeApps.source;
    package = name:
      lib.findFirst (p: lib.getName p == name)
      (throw "Missing selected desktop package: ${name}")
      hm.home.packages;
    localApps = lib.attrNames (lib.intersectAttrs
      (self.overlays.local-packages {} host.pkgs)
      (lib.filterAttrs (_: choice: choice.enable == true) host.config.local.users.${user}.features));
  in {
    _module.args.desktopFixture = {inherit host user hm package;};
    hostContracts = lib.optionalAttrs (system == "x86_64-linux") {
      local-package-selection =
        lib.all (name: let
          installed = package name;
          output = config.packages.${name}.outPath;
        in
          hm.local.features.${name}.enable
          && (installed.outPath == output || (installed.unwrapped.outPath or null) == output)
          && host.pkgs.${name}.outPath == output)
        localApps;
    };
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      # Exercise the same XML, desktop entry and default applications as
      # the user profile, without launching the game or building it.
      desktop-mime =
        pkgs.runCommand "desktop-mime" {
          nativeBuildInputs = [pkgs.shared-mime-info pkgs.desktop-file-utils pkgs.perlPackages.FileMimeInfo pkgs.xdg-utils pkgs.glib pkgs.python3];
        } ''
          export HOME="$TMPDIR/home" XDG_DATA_HOME="$TMPDIR/data" XDG_CONFIG_HOME="$TMPDIR/config"
          export XDG_CACHE_HOME="$TMPDIR/cache" XDG_STATE_HOME="$TMPDIR/state" XDG_RUNTIME_DIR="$TMPDIR/runtime"
          export XDG_DATA_DIRS="$XDG_DATA_HOME" XDG_CONFIG_DIRS="$XDG_CONFIG_HOME"
          export XDG_CURRENT_DESKTOP=jay
          mkdir -m 700 "$XDG_RUNTIME_DIR"
          mkdir -p "$HOME" "$XDG_DATA_HOME/mime/packages" "$XDG_DATA_HOME/applications" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_STATE_HOME" "$TMPDIR/bin"
          cp ${pkgs.shared-mime-info}/share/mime/packages/*.xml "$XDG_DATA_HOME/mime/packages/"
          cp ${package "osu-lazer.xml"}/share/mime/packages/osu-lazer.xml "$XDG_DATA_HOME/mime/packages/"
          cp ${package "osu-lazer.desktop"}/share/applications/osu-lazer.desktop "$XDG_DATA_HOME/applications/"
          cp ${package "zex"}/share/applications/zex.desktop "$XDG_DATA_HOME/applications/"
          cp ${mimeAppsFile} "$XDG_CONFIG_HOME/mimeapps.list"
          # An executable stub keeps default-application discovery independent of
          # the installed game; no import or launch is performed by this check.
          printf '#!%s\nexit 99\n' "${pkgs.runtimeShell}" > "$TMPDIR/bin/osu-lazer"
          chmod +x "$TMPDIR/bin/osu-lazer"
          export PATH="$TMPDIR/bin:${package "zex"}/bin:$PATH"
          PKGSYSTEM_ENABLE_FSYNC=0 update-mime-database "$XDG_DATA_HOME/mime"
          desktop-file-validate "$XDG_DATA_HOME/applications/osu-lazer.desktop"
          update-desktop-database "$XDG_DATA_HOME/applications"
          python3 -c 'import zipfile; z=zipfile.ZipFile("archive.zip", "w"); z.writestr("test.txt", "fixture"); z.close()'
          cp archive.zip "beat map.osz"
          cp archive.zip skin.osk
          for pair in "beat map.osz|application/x-osu-beatmap" "skin.osk|application/x-osu-skin" "archive.zip|application/zip"; do
            file="''${pair%|*}"
            expected="''${pair#*|}"
            test "$(xdg-mime query filetype "$file")" = "$expected"
            gio info -a standard::content-type "$file" | grep -F "standard::content-type: $expected"
          done
          for mime in application/x-osu-beatmap application/x-osu-skin; do
            test "$(xdg-mime query default "$mime")" = osu-lazer.desktop
            gio mime "$mime" | grep -F "osu-lazer.desktop"
          done
          test "$(xdg-mime query default inode/directory)" = zex.desktop
          test "$(xdg-mime query default application/zip)" != osu-lazer.desktop
          touch "$out"
        '';
    };
  };
}

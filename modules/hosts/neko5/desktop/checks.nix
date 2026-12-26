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
    hosts = self.nixosConfigurations;
    desktop = (import ../../../../scripts/desktop/evaluate-desktop.nix {flake = self;}).result;
    primary = hosts.neko5.config;
    hm = primary.home-manager.users.tenzyu;
    packages = hm.home.packages;
    localApps = lib.attrNames (lib.intersectAttrs
      (self.overlays.local-packages {} hosts.neko5.pkgs)
      (lib.filterAttrs (_: choice: choice.enable == true) primary.local.users.tenzyu.features));
    package = import ../../../../tests/desktop/selected-package.nix {
      inherit lib;
      home = hm;
    };
    profilePasses = p:
      lib.all (name: p.${name}) [
        "profile"
        "launcher"
        "legacyDesktopDisabled"
        "systemPolicy"
        "identity"
        "audio"
        "realtime"
        "hardwareAudio"
        "desktopPackages"
      ]
      && lib.hasSuffix ".drv" p.drv;
    deployment = {
      neko5-desktop =
        desktop.recoveryLayouts
        && desktop.audioIsolated
        && desktop.presentationCcsScope
        && profilePasses desktop.primary
        && profilePasses desktop.probe
        && desktop.primary.resourcePolicy
        && desktop.probe.resourcePolicy;
      neko5-demand-driven = desktop.demandDriven;
      neko5-credential-and-audio-lifecycle =
        lib.all (
          host:
            host.services.gnome.gnome-keyring.enable
            && host.services.gnome.gcr-ssh-agent.enable
            && !host.programs.ssh.startAgent
            && host.systemd.user.services.gcr-ssh-agent.wantedBy == []
            && host.systemd.user.sockets.gcr-ssh-agent.wantedBy == ["sockets.target"]
            && host.services.pipewire.enable
            && host.services.pipewire.pulse.enable
            && host.services.pipewire.socketActivation
            && host.systemd.user.sockets.pipewire-pulse.wantedBy == ["sockets.target"]
        ) [
          primary
          (hosts.neko5.extendModules {
            modules = [self.lib.neko5GamescopeModule];
          }).config
        ];
      neko5-xwayland-policy = desktop.xwaylandPolicy;
      neko5-network-ownership =
        primary.networking.wireless.iwd.enable
        && primary.networking.wireless.iwd.settings.General.EnableNetworkConfiguration
        && !primary.networking.networkmanager.enable
        && primary.networking.dhcpcd.enable
        && primary.networking.dhcpcd.allowInterfaces == ["en*" "eth*"]
        && primary.networking.dhcpcd.wait == "if-carrier-up";
      local-package-selection =
        lib.all (name: let
          installed = package name;
          output = config.packages.${name}.outPath;
        in
          hm.local.features.${name}.enable
          && (installed.outPath == output || (installed.unwrapped.outPath or null) == output)
          && hosts.neko5.pkgs.${name}.outPath == output)
        localApps
        && !lib.any (p: lib.getName p == "fileman") packages
        && hm.local.features.ark.enable
        && hm.local.features.file-services.enable
        && primary.local.features.file-services.enable
        && hm.local.features.alacritty.enable
        && hm.local.features.herdr.enable
        && !hm.local.features.obsidian.enable;
      associations =
        desktop.skinAssociation
        == ["osu-lazer.desktop"]
        && desktop.beatmapAssociation == ["osu-lazer.desktop"]
        && desktop.fileAssociation == ["zex.desktop"]
        && hm.xdg.mime.enable
        && hm.local.zex.defaultFileManager
        && hm.xdg.desktopEntries.osu-lazer.exec == "osu-lazer %F"
        && hm.xdg.desktopEntries.osu-lazer.mimeType == ["application/x-osu-beatmap" "application/x-osu-skin"]
        && !(hm.xdg.mimeApps.defaultApplications ? "application/zip");
    };
  in {
    hostContracts = lib.optionalAttrs (system == "x86_64-linux") deployment;
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      # Exercise the same XML, desktop entry and default applications as
      # the Home Manager profile, without launching the game or building it.
      desktop-mime =
        pkgs.runCommand "desktop-mime" {
          nativeBuildInputs = [pkgs.shared-mime-info pkgs.desktop-file-utils pkgs.perlPackages.FileMimeInfo pkgs.xdg-utils pkgs.glib pkgs.python3];
        } ''
          export HOME="$TMPDIR/home" XDG_DATA_HOME="$TMPDIR/data" XDG_CONFIG_HOME="$TMPDIR/config"
          export XDG_DATA_DIRS="$XDG_DATA_HOME" XDG_CONFIG_DIRS="$XDG_CONFIG_HOME"
          export XDG_CURRENT_DESKTOP=jay
          mkdir -p "$HOME" "$XDG_DATA_HOME/mime/packages" "$XDG_DATA_HOME/applications" "$XDG_CONFIG_HOME" "$TMPDIR/bin"
          cp ${pkgs.shared-mime-info}/share/mime/packages/*.xml "$XDG_DATA_HOME/mime/packages/"
          cp ${package "osu-lazer.xml"}/share/mime/packages/osu-lazer.xml "$XDG_DATA_HOME/mime/packages/"
          cp ${package "osu-lazer.desktop"}/share/applications/osu-lazer.desktop "$XDG_DATA_HOME/applications/"
          cp ${package "zex"}/share/applications/zex.desktop "$XDG_DATA_HOME/applications/"
          cp ${hm.xdg.configFile."mimeapps.list".source} "$XDG_CONFIG_HOME/mimeapps.list"
          # An executable stub keeps default-application discovery independent of
          # the installed game; no import or launch is performed by this check.
          printf '#!%s\nexit 99\n' "${pkgs.runtimeShell}" > "$TMPDIR/bin/osu-lazer"
          chmod +x "$TMPDIR/bin/osu-lazer"
          export PATH="$TMPDIR/bin:${package "zex"}/bin:$PATH"
          update-mime-database "$XDG_DATA_HOME/mime"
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

      memory-snapshot =
        pkgs.runCommand "memory-snapshot-tests" {
          nativeBuildInputs = [pkgs.python3];
        } ''
          cp ${../../../../scripts/desktop/memory-snapshot.py} memory-snapshot.py
          cp ${../../../../scripts/desktop/test-memory-snapshot.py} test-memory-snapshot.py
          cp ${../../../../scripts/desktop/capability_paths.py} capability_paths.py
          cp ${../../../../scripts/desktop/test-capability-paths.py} test-capability-paths.py
          python3 test-memory-snapshot.py
          python3 test-capability-paths.py
          touch "$out"
        '';
    };
  };
}

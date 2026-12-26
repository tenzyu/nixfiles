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
    desktop = (import ../../scripts/desktop/evaluate-desktop.nix {flake = self;}).result;
    # Parse only for inspection: fromTOML rejects derivation string contexts.
    # The actual Home Manager file retains its runtime store references.
    jay = builtins.fromTOML (builtins.unsafeDiscardStringContext desktop.jay);
    primary = hosts.neko5.config;
    kernelPkgs = hosts.neko5.pkgs.stable;
    server = hosts.neko7.config;
    hm = primary.home-manager.users.tenzyu;
    usbPolicy =
      lib.findFirst (p: lib.getName p == "neko5-usb-policy")
      (throw "Missing neko5 USB reliability policy")
      primary.environment.systemPackages;
    keys = jay.shortcuts;
    startup = map (action: action.exec) jay.on-graphics-initialized;
    privileged = action: builtins.isAttrs action && (action.privileged or false);
    # These are local integration contracts, not tests of upstream Jay.
    startupContract =
      builtins.length startup
      == 3
      && builtins.isList (builtins.elemAt startup 0)
      && lib.hasSuffix "/bin/dbus-update-activation-environment" (builtins.head (builtins.elemAt startup 0))
      && (builtins.elemAt startup 1)
      == {
        prog = "cclip-start";
        args = [];
        privileged = true;
      }
      && lib.hasSuffix "/bin/fcitx5" (builtins.elemAt startup 2).prog
      && (builtins.elemAt startup 2).args == ["-r"]
      && privileged (builtins.elemAt startup 2)
      && !((builtins.elemAt startup 2) ? tag)
      && keys.logo-ctrl-i.exec == builtins.elemAt startup 2
      && builtins.length (builtins.filter privileged startup) == 2
      && jay.clients
      == [
        {
          match.tag = "nixfiles-lock";
          capabilities = ["session-lock" "layer-shell"];
        }
      ];
    shortcutPrivileges =
      lib.attrNames (lib.filterAttrs (_: action:
          builtins.isAttrs action && privileged (action.exec or null))
        keys)
      == ["Print" "logo-Print" "logo-ctrl-i" "logo-shift-s"];
    workspaceContract =
      jay.workspace-display-order
      == "sorted"
      && jay.actions.next-workspace == "$workspace-2"
      && jay.actions.previous-workspace == "$workspace-10"
      && keys.logo-Tab == "$next-workspace"
      && keys.logo-shift-Tab == "$previous-workspace"
      && lib.all (n: let
        name = toString n;
        key = toString (
          if n == 10
          then 0
          else n
        );
        action = "$workspace-${name}";
        next = toString (
          if n == 10
          then 1
          else n + 1
        );
        prev = toString (
          if n == 1
          then 10
          else n - 1
        );
      in
        keys."logo-${key}"
        == action
        && keys."logo-shift-${key}"
        == [
          {
            type = "move-to-workspace";
            inherit name;
          }
          action
        ]
        && jay.actions."workspace-${name}"
        == [
          {
            type = "show-workspace";
            inherit name;
          }
          {
            type = "define-action";
            name = "next-workspace";
            action = "$workspace-${next}";
          }
          {
            type = "define-action";
            name = "previous-workspace";
            action = "$workspace-${prev}";
          }
        ]) (lib.range 1 10);
    packages = hm.home.packages;
    package = import ../../tests/desktop/selected-package.nix {
      inherit lib;
      home = hm;
    };
    appPrefix = [
      (builtins.unsafeDiscardStringContext (lib.getExe (package "app2unit")))
      "-t"
      "scope"
      "-s"
      "app.slice"
      "-C"
      "--"
    ];
    appCommandPrefix = lib.concatStringsSep " " appPrefix;
    applicationScopes =
      hm.local.features.app2unit.enable
      && keys.logo-b.exec == (appPrefix ++ ["firefox"])
      && keys.logo-o.exec == (appPrefix ++ ["osu-lazer"])
      && lib.init keys.logo-Return.exec == appPrefix
      && lib.hasSuffix "/bin/alacritty" (lib.last keys.logo-Return.exec)
      && lib.all (
        key:
          lib.elem "-run-command" keys.${key}.exec
          && lib.elem "${appCommandPrefix} {cmd}" keys.${key}.exec
          && lib.elem "-run-shell-command" keys.${key}.exec
          && lib.elem "${appCommandPrefix} {terminal} -e {cmd}" keys.${key}.exec
      ) ["logo-space" "logo-r"];
    capturePlugin =
      lib.findFirst (p: lib.getName p == "splitcast-zero-obs")
      (throw "Missing Splitcast Zero OBS plugin on neko5")
      hm.programs.obs-studio.plugins;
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
    checks = {
      host-evaluation =
        lib.all (host: lib.hasSuffix ".drv" host.config.system.build.toplevel.drvPath)
        (lib.attrValues hosts);
      remote-builder-trust =
        lib.all (host: !hosts.${host}.config.nix.settings.accept-flake-config) ["neko5" "neko7"]
        && builtins.length server.users.users.nixbuilder.openssh.authorizedKeys.keys == 1
        && lib.all (key: lib.hasPrefix "restrict,command=" key && lib.hasInfix "-nixfiles-builder-command\" ssh-ed25519 " key)
        server.users.users.nixbuilder.openssh.authorizedKeys.keys
        && lib.elem "nixbuilder" server.nix.settings.trusted-users
        && lib.any (m: m.protocol == "ssh-ng" && m.sshUser == "nixbuilder") primary.nix.buildMachines;
      remote-builder-capacity =
        primary.nix.settings.max-jobs
        == 0
        && lib.any (m:
          m.hostName
          == "neko7"
          && m.maxJobs == server.nix.settings.max-jobs)
        primary.nix.buildMachines;
      neko5-desktop =
        desktop.recoveryLayouts
        && desktop.audioIsolated
        && desktop.presentationCcsScope
        && profilePasses desktop.primary
        && profilePasses desktop.probe
        && desktop.primary.resourcePolicy
        && desktop.probe.resourcePolicy;
      neko5-demand-driven = desktop.demandDriven;
      neko5-jay-controls = desktop.jayControls;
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
      neko5-dbus-activation =
        lib.all (host: let
          c = hosts.${host}.config;
          active = host == "neko5";
        in
          (lib.any (p: p.name == "neko5-dbus-activation-contract") c.system.checks) == active)
        (lib.attrNames hosts)
        && !lib.any (p: toString p == toString primary.system.path) primary.services.dbus.packages
        && !(lib.elem "/share/dbus-1" primary.environment.pathsToLink)
        && !(lib.elem "/etc/dbus-1" primary.environment.pathsToLink);
      neko5-recovery-kernel = let
        recovery = primary.specialisation.neko5-recovery.configuration.boot;
        stock = kernelPkgs.linuxPackages_zen.kernel;
      in
        recovery.kernelPackages.kernel.drvPath
        == stock.drvPath
        && recovery.kernelPatches == []
        && primary.boot.kernelPackages.kernel ? kcache
        && primary.boot.kernelPackages.kernel.drvPath != stock.drvPath;
      neko5-usb-policy =
        lib.all (host: let
          c = hosts.${host}.config;
          enabled = host == "neko5";
        in
          (lib.elem "usbcore.autosuspend=-1" c.boot.kernelParams)
          == enabled
          && (c.systemd.services ? neko5-usb-policy) == enabled
          && (lib.hasInfix "neko5-usb-policy" c.services.udev.extraRules) == enabled)
        (lib.attrNames hosts)
        && primary.systemd.services.neko5-usb-policy.serviceConfig.ExecStart
        == "${lib.getExe usbPolicy} apply";
      neko5-huc =
        primary.hardware.enableRedistributableFirmware
        && lib.all (host: let
          guc = builtins.filter (lib.hasPrefix "i915.enable_guc=") hosts.${host}.config.boot.kernelParams;
        in
          guc
          == (
            if host == "neko5"
            then ["i915.enable_guc=2"]
            else []
          ))
        (lib.attrNames hosts);
      presentation =
        jay.direct-scanout
        && jay.tearing.mode == "variant3"
        && (builtins.head jay.outputs).tearing.mode == "variant2"
        && (builtins.head jay.outputs).match.connector == "eDP-1"
        && (builtins.head jay.outputs).mode
        == {
          width = 1366;
          height = 768;
        }
        && (builtins.head jay.outputs).scale == 1.0
        && jay.vrr.mode == "never"
        && !jay.xwayland.enabled;
      clipboard-ime =
        desktop.alacrittyOsc52
        == "OnlyCopy"
        && desktop.herdrReusesStock
        && keys.logo-v.exec == ["cclip-picker"]
        && lib.hasSuffix "/bin/fcitx5-remote" (builtins.head keys.logo-i.exec)
        && keys.logo-ctrl-i.exec.privileged
        && keys.logo-shift-s.exec.privileged
        && keys.Print.exec.privileged
        && builtins.tail keys.logo-i.exec == ["-t"]
        && startupContract
        && shortcutPrivileges;
      workspace-cycle = workspaceContract;
      application-scopes = applicationScopes && desktop.applicationScopeIsolation;
      capture-packages =
        lib.getVersion capturePlugin
        == lib.getVersion (package "osu-lazer-capture")
        && lib.getVersion capturePlugin == lib.getVersion hosts.neko5.pkgs.splitcast-zero-obs-proxy
        && lib.all (p: lib.getName p != "obs-vkcapture") hm.programs.obs-studio.plugins;
      local-package-selection =
        lib.all (name:
          hm.local.features.${name}.enable
          && (package name).outPath == config.packages.${name}.outPath
          && hosts.neko5.pkgs.${name}.outPath == config.packages.${name}.outPath)
        ["skwir" "zex" "tty7" "quiet-md" "aviary" "sysman" "cclip"]
        && !lib.any (p: lib.getName p == "fileman") packages
        && hm.local.features.ark.enable
        && hm.local.features.file-services.enable
        && primary.local.features.file-services.enable
        && hm.local.features.alacritty.enable
        && hm.local.features.herdr.enable
        && !hm.local.features.obsidian.enable;
      skwir-integration =
        hm.programs.skwir.enable
        && !hm.programs.skwir.fileChooser.enable
        && !hm.programs.skwir.defaultFileManager
        && hm.programs.skwir.checkSettings
        && (let
          lock = builtins.fromJSON (builtins.readFile ../../flake.lock);
          source = lock.nodes.${lock.nodes.${lock.root}.inputs.skwir};
        in
          source.original.ref == "v${(package "skwir").version}" && source.flake == false)
        && !(hm.xdg.dataFile ? "xdg-desktop-portal/portals/skwir.portal")
        && !(hm.xdg.dataFile ? "dbus-1/services/org.freedesktop.impl.portal.desktop.skwir.service");
      sysman-integration =
        (hm.systemd.user.services.sysmand.Install.WantedBy or [])
        == []
        && !(primary.systemd.services ? sysman-helper);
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
    failures = lib.attrNames (lib.filterAttrs (_: passed: !passed) checks);
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      host-policy = assert lib.assertMsg (failures == []) ("Host contract violations: " + builtins.toJSON failures);
        pkgs.runCommand "host-policy" {} "touch $out";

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

      # Each derivation owns its actual verification inputs. A change to a
      # launcher must not build the independently released capture plugin.
      # package-cclip/package-zex and local-package-selection already check
      # the same selected package outputs.
      clipboard-artifacts = pkgs.runCommand "clipboard-artifacts" {} ''
        test -x ${package "cclip-start"}/bin/cclip-start
        test -x ${package "cclip-picker"}/bin/cclip-picker
        touch "$out"
      '';
      application-scope-artifacts = pkgs.runCommand "application-scope-artifacts" {} ''
        test -x ${package "jay-rofi-actions"}/bin/jay-rofi-actions
        test -x ${package "app2unit"}/bin/app2unit
        test -x ${package "app-cpu-weight"}/bin/app-cpu-weight
        bash ${../../tests/desktop/app-cpu-weight.sh} ${../../scripts/desktop/app-cpu-weight.sh}
        touch "$out"
      '';
      capture-artifacts = pkgs.runCommand "capture-artifacts" {} ''
        test -f ${capturePlugin}/lib/obs-plugins/splitcast-zero-obs.so
        test -x ${package "osu-lazer-capture"}/bin/osu-lazer-capture
        desktopEntry=${package "osu-lazer-capture"}/share/applications/osu-lazer-capture.desktop
        grep -Fx 'Exec=osu-lazer-capture' "$desktopEntry"
        grep -Fx 'Terminal=false' "$desktopEntry"
        touch "$out"
      '';
      clipboard =
        pkgs.runCommand "clipboard-integration" {
          nativeBuildInputs = [pkgs.python3 pkgs.bash pkgs.coreutils pkgs.util-linux];
        } ''
          mkdir desktop
          cp ${../../scripts/desktop/cclip-picker.sh} desktop/cclip-picker.sh
          cp ${../../scripts/desktop/cclip-start.sh} desktop/cclip-start.sh
          cp ${../../scripts/desktop/herdr-wl-copy.sh} desktop/herdr-wl-copy.sh
          cp ${../../scripts/desktop/jay-screenshot.sh} desktop/jay-screenshot.sh
          cp ${../../scripts/desktop/jay-native-screenshot.sh} desktop/jay-native-screenshot.sh
          cp ${../../scripts/desktop/rofi-actions.sh} desktop/rofi-actions.sh
          cp ${../../scripts/desktop/test-clipboard-integration.py} desktop/test-clipboard-integration.py
          chmod u+w desktop/test-clipboard-integration.py
          # Fixture subprocesses use /bin/bash; the sandbox does not provide it.
          substituteInPlace desktop/test-clipboard-integration.py --replace-fail /bin/bash ${pkgs.bash}/bin/bash
          python3 desktop/test-clipboard-integration.py
          touch "$out"
        '';

      memory-snapshot =
        pkgs.runCommand "memory-snapshot-tests" {
          nativeBuildInputs = [pkgs.python3];
        } ''
          cp ${../../scripts/desktop/memory-snapshot.py} memory-snapshot.py
          cp ${../../scripts/desktop/test-memory-snapshot.py} test-memory-snapshot.py
          cp ${../../scripts/desktop/capability_paths.py} capability_paths.py
          cp ${../../scripts/desktop/test-capability-paths.py} test-capability-paths.py
          python3 test-memory-snapshot.py
          python3 test-capability-paths.py
          touch "$out"
        '';
    };
  };
}

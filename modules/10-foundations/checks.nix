{inputs, self, ...}: {
  perSystem = {pkgs, config, system, ...}: let
    inherit (inputs.nixpkgs) lib;
    hosts = self.nixosConfigurations;
    desktop = (import ../../scripts/desktop/evaluate-desktop.nix {flake = self;}).result;
    # Parse only for inspection: fromTOML rejects derivation string contexts.
    # The actual Home Manager file retains its runtime store references.
    jay = builtins.fromTOML (builtins.unsafeDiscardStringContext desktop.jay);
    primary = hosts.neko5.config;
    server = hosts.neko7.config;
    hm = primary.home-manager.users.tenzyu;
    keys = jay.shortcuts;
    startup = map (action: action.exec) jay.on-graphics-initialized;
    privileged = action: builtins.isAttrs action && (action.privileged or false);
    # These are local integration contracts, not tests of upstream Jay.
    startupContract = builtins.length startup == 3
      && builtins.isList (builtins.elemAt startup 0)
      && lib.hasSuffix "/bin/dbus-update-activation-environment" (builtins.head (builtins.elemAt startup 0))
      && (builtins.elemAt startup 1) == {prog = "cclip-start"; args = []; privileged = true;}
      && lib.hasSuffix "/bin/fcitx5" (builtins.elemAt startup 2).prog
      && (builtins.elemAt startup 2).args == ["-r"]
      && privileged (builtins.elemAt startup 2)
      && !((builtins.elemAt startup 2) ? tag)
      && keys.logo-ctrl-i.exec == builtins.elemAt startup 2
      && builtins.length (builtins.filter privileged startup) == 2
      && (jay.clients or []) == [];
    shortcutPrivileges = lib.attrNames (lib.filterAttrs (_: action:
      builtins.isAttrs action && privileged (action.exec or null)) keys)
      == ["Print" "logo-ctrl-i" "logo-shift-s"];
    workspaceContract = jay.workspace-display-order == "sorted"
      && jay.actions.next-workspace == "$workspace-2"
      && jay.actions.previous-workspace == "$workspace-10"
      && keys.logo-Tab == "$next-workspace" && keys.logo-shift-Tab == "$previous-workspace"
      && lib.all (n: let
        name = toString n;
        key = toString (if n == 10 then 0 else n);
        action = "$workspace-${name}";
        next = toString (if n == 10 then 1 else n + 1);
        prev = toString (if n == 1 then 10 else n - 1);
      in keys."logo-${key}" == action
        && keys."logo-shift-${key}" == [{type = "move-to-workspace"; inherit name;} action]
        && jay.actions."workspace-${name}" == [
          {type = "show-workspace"; inherit name;}
          {type = "define-action"; name = "next-workspace"; action = "$workspace-${next}";}
          {type = "define-action"; name = "previous-workspace"; action = "$workspace-${prev}";}
        ]) (lib.range 1 10);
    packages = hm.home.packages;
    package = name: lib.findFirst (p: lib.getName p == name)
      (throw "Missing selected desktop package: ${name}") packages;
    appPrefix = [
      (builtins.unsafeDiscardStringContext (lib.getExe (package "app2unit")))
      "-t" "scope" "-s" "app.slice" "-C" "--"
    ];
    appCommandPrefix = lib.concatStringsSep " " appPrefix;
    applicationScopes = hm.local.features.app2unit.enable
      && keys.logo-b.exec == (appPrefix ++ ["firefox"])
      && keys.logo-o.exec == (appPrefix ++ ["osu-lazer"])
      && lib.init keys.logo-Return.exec == appPrefix
      && lib.hasSuffix "/bin/alacritty" (lib.last keys.logo-Return.exec)
      && lib.all (key:
        lib.elem "-run-command" keys.${key}.exec
        && lib.elem "${appCommandPrefix} {cmd}" keys.${key}.exec
        && lib.elem "-run-shell-command" keys.${key}.exec
        && lib.elem "${appCommandPrefix} {terminal} -e {cmd}" keys.${key}.exec
      ) ["logo-space" "logo-r"];
    capturePlugin = lib.findFirst (p: lib.getName p == "splitcast-zero-obs")
      (throw "Missing Splitcast Zero OBS plugin on neko5") hm.programs.obs-studio.plugins;
    profilePasses = p: lib.all (name: p.${name}) [
      "profile" "launcher" "legacyDesktopDisabled" "systemPolicy" "identity"
      "audio" "realtime" "hardwareAudio" "desktopPackages"
    ] && lib.hasSuffix ".drv" p.drv;
    checks = {
      host-evaluation = lib.all (host: lib.hasSuffix ".drv" host.config.system.build.toplevel.drvPath)
        (lib.attrValues hosts);
      state-versions = lib.all (host: hosts.${host}.config.system.stateVersion == "26.05") ["neko5" "neko7"];
      remote-builder-trust = lib.all (host: !hosts.${host}.config.nix.settings.accept-flake-config) ["neko5" "neko7"]
        && builtins.length server.users.users.nixbuilder.openssh.authorizedKeys.keys == 1
        && lib.all (key: lib.hasPrefix "restrict,command=" key && lib.hasInfix "/bin/nix-daemon --stdio" key && lib.hasInfix "ssh-ed25519 " key)
          server.users.users.nixbuilder.openssh.authorizedKeys.keys
        && lib.elem "nixbuilder" server.nix.settings.trusted-users
        && lib.any (m: m.protocol == "ssh-ng" && m.sshUser == "nixbuilder") primary.nix.buildMachines;
      neko5-desktop = desktop.onlyProbe && desktop.audioIsolated && desktop.presentationCcsScope
        && profilePasses desktop.primary && profilePasses desktop.probe
        && desktop.primary.resourcePolicy && desktop.probe.resourcePolicy;
      neko5-huc = primary.hardware.enableRedistributableFirmware
        && lib.all (host:
          let
            guc = builtins.filter (lib.hasPrefix "i915.enable_guc=") hosts.${host}.config.boot.kernelParams;
          in guc == (if host == "neko5" then ["i915.enable_guc=2"] else []))
          (lib.attrNames hosts);
      presentation = jay.direct-scanout && jay.tearing.mode == "variant3"
        && (builtins.head jay.outputs).tearing.mode == "variant2"
        && (builtins.head jay.outputs).match.connector == "eDP-1"
        && (builtins.head jay.outputs).mode == {width = 1366; height = 768;}
        && (builtins.head jay.outputs).scale == 1.0
        && jay.vrr.mode == "never" && !jay.xwayland.enabled;
      clipboard-ime = desktop.alacrittyOsc52 == "OnlyCopy" && desktop.herdrReusesStock
        && keys.logo-v.exec == ["cclip-picker"]
        && lib.hasSuffix "/bin/fcitx5-remote" (builtins.head keys.logo-i.exec)
        && keys.logo-ctrl-i.exec.privileged
        && keys.logo-shift-s.exec.privileged && keys.Print.exec.privileged
        && builtins.tail keys.logo-i.exec == ["-t"]
        && startupContract && shortcutPrivileges;
      workspace-cycle = workspaceContract;
      application-scopes = applicationScopes;
      capture-packages = lib.getVersion capturePlugin == lib.getVersion (package "osu-lazer-capture")
        && lib.getVersion capturePlugin == lib.getVersion hosts.neko5.pkgs.splitcast-zero-obs-proxy
        && lib.all (p: lib.getName p != "obs-vkcapture") hm.programs.obs-studio.plugins;
      gpui-trial-policy =
        lib.all (name: hm.local.features.${name}.enable && lib.getName (package name) == name)
          ["skwir" "zex" "tty7" "quiet-md" "aviary" "sysman"]
        && hm.local.features.fileman.enable && hm.local.features.cclip.enable
        && hm.local.features.alacritty.enable && hm.local.features.herdr.enable
        && hm.local.features.obsidian.enable
        && hm.programs.skwir.enable
        && !hm.programs.skwir.fileChooser.enable
        && !hm.programs.skwir.defaultFileManager
        && hm.programs.skwir.checkSettings
        && (let lock = builtins.fromJSON (builtins.readFile ../../flake.lock);
          in lock.nodes.${lock.nodes.${lock.root}.inputs.skwir}.original.ref == "v${(package "skwir").version}"
          && lock.nodes.${lock.nodes.${lock.root}.inputs.skwir}.flake == false)
        && !(hm.xdg.dataFile ? "xdg-desktop-portal/portals/skwir.portal")
        && !(hm.xdg.dataFile ? "dbus-1/services/org.freedesktop.impl.portal.desktop.skwir.service")
        && (hm.systemd.user.services.sysmand.Install.WantedBy or []) == []
        && !(hm.systemd.user.services ? clpd)
        && !(primary.systemd.services ? sysman-helper)
        && lib.elem "https://catvert.cachix.org" primary.nix.settings.extra-substituters
        && !(lib.elem "https://catvert.cachix.org" server.nix.settings.extra-substituters)
        && lib.all (name: (package name).outPath == self.packages.${system}.${name}.outPath)
          ["skwir" "zex" "tty7" "quiet-md" "aviary" "sysman" "fileman" "cclip"];
      associations = desktop.skinAssociation == ["org.kde.ark.desktop"]
        && desktop.fileAssociation == ["dev.fileman.Files.desktop"];
    };
    failures = lib.attrNames (lib.filterAttrs (_: passed: !passed) checks);
    fastChecks = [
      "framework" "host-policy" "desktop-packages" "gpui-trial" "package-updater" "phoenix-runtime" "docs" "clipboard" "memory-snapshot"
      "t3-serve" "network-authority" "opencode-direnv"
      "rtk-rewrites" "steam-gaming" "safety-shell"
      "game-backup-minecraft" "game-server-cli" "splitcast-cache-cli" "operator-interface" "neko7-mcp-build" "neko7-mcp-discovery"
    ];
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      host-policy =
        assert lib.assertMsg (failures == []) ("Host contract violations: " + builtins.toJSON failures);
        pkgs.runCommand "host-policy" {} "touch $out";

      neko7-mcp-build = pkgs.runCommand "neko7-mcp-build-tests" {nativeBuildInputs = [pkgs.python3];} ''
        python3 ${../50-features/development/_internal/test-neko7-build.py} ${../50-features/development/_internal/neko7-build.py}
        touch "$out"
      '';

      neko7-mcp-discovery = pkgs.runCommand "neko7-mcp-discovery-syntax" {nativeBuildInputs = [pkgs.nodejs_24];} ''
        node --check ${../50-features/development/_internal/neko7-mcp-discovery.mjs}
        touch "$out"
      '';

      neko7-mcp-build-vm = import ../50-features/development/_internal/neko7-build-vm.nix {
        inherit pkgs;
        module = self.modules.nixos.neko7-mcp;
        nixPackage = server.nix.package;
      };

      # Check the launcher and libva runtime closure without building OBS.
      phoenix-runtime = pkgs.runCommand "phoenix-runtime" {} ''
        phoenix=${package "discord-phoenix-native"}/bin/discord-phoenix-native
        test -x "$phoenix"
        test -r ${lib.getLib hosts.neko5.pkgs.libva}/lib/libva.so.2
        grep -F 'export LD_LIBRARY_PATH="${lib.makeLibraryPath [hosts.neko5.pkgs.libva]}:/run/opengl-driver/lib' "$phoenix"
        grep -F 'export LIBVA_DRIVERS_PATH=' "$phoenix"
        touch "$out"
      '';

      # Validate the packaged artifacts, not mocked upstream implementation.
      desktop-packages = pkgs.runCommand "desktop-packages" {} ''
        test -x ${package "cclip"}/bin/cclip
        test -x ${package "cclip"}/bin/cclipd
        test -x ${package "fileman"}/bin/fileman
        test -f ${package "fileman"}/share/applications/dev.fileman.Files.desktop
        test -x ${package "cclip-start"}/bin/cclip-start
        test -x ${package "cclip-picker"}/bin/cclip-picker
        test -x ${package "jay-rofi-actions"}/bin/jay-rofi-actions
        test -x ${package "app2unit"}/bin/app2unit
        test -x ${package "app-cpu-weight"}/bin/app-cpu-weight
        bash ${../../tests/desktop/app-cpu-weight.sh} ${../../scripts/desktop/app-cpu-weight.sh}
        test -f ${capturePlugin}/lib/obs-plugins/splitcast-zero-obs.so
        test -x ${package "osu-lazer-capture"}/bin/osu-lazer-capture
        desktopEntry=${package "osu-lazer-capture"}/share/applications/osu-lazer-capture.desktop
        grep -Fx 'Exec=osu-lazer-capture' "$desktopEntry"
        grep -Fx 'Terminal=false' "$desktopEntry"
        service=${package "mako"}/share/dbus-1/services/org.freedesktop.Notifications.service
        test -f "$service"
        grep -Fx 'Name=org.freedesktop.Notifications' "$service"
        grep -Fx 'SystemdService=mako.service' "$service"
        grep -Fx 'Type=dbus' ${package "mako"}/lib/systemd/user/mako.service
        grep -Fx 'BusName=org.freedesktop.Notifications' ${package "mako"}/lib/systemd/user/mako.service
        touch "$out"
      '';

      gpui-trial = pkgs.linkFarm "gpui-trial" (map (name: {
        inherit name;
        path = config.checks."package-${name}";
      }) ["skwir" "zex" "tty7" "quiet-md" "aviary" "sysman"]);

      gpui-binaries = pkgs.linkFarm "gpui-binaries" (map (name: {
        inherit name;
        path = config.checks."package-${name}";
      }) ["skwir" "zex" "tty7" "quiet-md" "sysman"]);

      package-skwir = pkgs.runCommand "package-skwir" {
        nativeBuildInputs = [pkgs.desktop-file-utils];
        root = package "skwir";
      } ''
        source ${../../scripts/ci/check-trial-desktop.sh}
        check_app "$root" skwir org.skwir.skwir.desktop
        test -x "$root/lib/skwir/skwir-archive-worker"
        test -x "$root/bin/skw"
        test ! -e "$root/share/applications/org.skwir.skwir.view.desktop"
        export HOME="$TMPDIR/skwir-home" XDG_RUNTIME_DIR="$TMPDIR/skwir-run"
        mkdir -p "$HOME" "$XDG_RUNTIME_DIR"
        chmod 700 "$XDG_RUNTIME_DIR"
        printf '[core]\nstartup = "last"\n' > "$TMPDIR/skwir-settings.toml"
        "$root/bin/skwir" cmd settings.check "$(printf '{"file":"%s"}' "$TMPDIR/skwir-settings.toml")"
        "$root/lib/skwir/skwir-archive-worker" --probe
        touch "$out"
      '';

      package-zex = pkgs.runCommand "package-zex" {
        nativeBuildInputs = [pkgs.desktop-file-utils];
        root = package "zex";
      } ''
        source ${../../scripts/ci/check-trial-desktop.sh}
        check_app "$root" zex zex.desktop
        touch "$out"
      '';

      package-tty7 = pkgs.runCommand "package-tty7" {
        nativeBuildInputs = [pkgs.desktop-file-utils];
        root = package "tty7";
      } ''
        source ${../../scripts/ci/check-trial-desktop.sh}
        check_app "$root" tty7-app tty7.desktop
        test -x "$root/bin/tty7"
        test -d "$root/bin/completions"
        touch "$out"
      '';

      package-quiet-md = pkgs.runCommand "package-quiet-md" {
        nativeBuildInputs = [pkgs.desktop-file-utils];
        root = package "quiet-md";
      } ''
        source ${../../scripts/ci/check-trial-desktop.sh}
        check_app "$root" quiet_md com.s1dashu.quietmd.desktop
        test -x "$root/bin/quiet"
        touch "$out"
      '';

      package-aviary = pkgs.runCommand "package-aviary" {
        nativeBuildInputs = [pkgs.desktop-file-utils];
        root = package "aviary";
      } ''
        source ${../../scripts/ci/check-trial-desktop.sh}
        check_app "$root" aviary aviary.desktop
        touch "$out"
      '';

      package-sysman = pkgs.runCommand "package-sysman" {
        nativeBuildInputs = [pkgs.desktop-file-utils];
        root = package "sysman";
      } ''
        source ${../../scripts/ci/check-trial-desktop.sh}
        check_app "$root" sysman sysman.desktop
        test -x "$root/bin/sysmand"
        test ! -e "$root/bin/sysman-helper"
        touch "$out"
      '';

      package-cclip = pkgs.runCommand "package-cclip" {
        nativeBuildInputs = [pkgs.desktop-file-utils];
        root = package "cclip";
      } ''
        test -x "$root/bin/cclip"
        test -x "$root/bin/cclipd"
        touch "$out"
      '';

      package-fileman = pkgs.runCommand "package-fileman" {
        nativeBuildInputs = [pkgs.desktop-file-utils];
        root = package "fileman";
      } ''
        test -x "$root/bin/fileman"
        desktop-file-validate "$root/share/applications/dev.fileman.Files.desktop"
        touch "$out"
      '';

      clipboard = pkgs.runCommand "clipboard-integration" {
        nativeBuildInputs = [pkgs.python3 pkgs.bash pkgs.coreutils pkgs.util-linux];
      } ''
        mkdir desktop
        cp ${../../scripts/desktop/cclip-picker.sh} desktop/cclip-picker.sh
        cp ${../../scripts/desktop/cclip-start.sh} desktop/cclip-start.sh
        cp ${../../scripts/desktop/herdr-wl-copy.sh} desktop/herdr-wl-copy.sh
        cp ${../../scripts/desktop/jay-screenshot.sh} desktop/jay-screenshot.sh
        cp ${../../scripts/desktop/rofi-actions.sh} desktop/rofi-actions.sh
        cp ${../../scripts/desktop/test-clipboard-integration.py} desktop/test-clipboard-integration.py
        chmod u+w desktop/test-clipboard-integration.py
        # Fixture subprocesses use /bin/bash; the sandbox does not provide it.
        substituteInPlace desktop/test-clipboard-integration.py --replace-fail /bin/bash ${pkgs.bash}/bin/bash
        python3 desktop/test-clipboard-integration.py
        touch "$out"
      '';

      memory-snapshot = pkgs.runCommand "memory-snapshot-tests" {
        nativeBuildInputs = [pkgs.python3];
      } ''
        cp ${../../scripts/desktop/memory-snapshot.py} memory-snapshot.py
        cp ${../../scripts/desktop/test-memory-snapshot.py} test-memory-snapshot.py
        python3 test-memory-snapshot.py
        touch "$out"
      '';

      t3-serve = pkgs.runCommand "t3-serve-contract" {
        nativeBuildInputs = [pkgs.bash pkgs.coreutils pkgs.jq];
      } ''
        cp ${../../scripts/test-t3code-tailnet.sh} test.sh
        chmod u+w test.sh
        substituteInPlace test.sh --replace-fail /usr/bin/env ${pkgs.coreutils}/bin/env
        bash test.sh ${pkgs.writeText "t3-serve-restore" server.systemd.services.t3code-tailnet.script}
        touch "$out"
      '';

      # Only the offline argument boundary; signed remote verification is on demand.
      splitcast-cache-cli = pkgs.runCommand "splitcast-cache-cli" {nativeBuildInputs = [pkgs.bash pkgs.coreutils pkgs.jq pkgs.gnused pkgs.gnugrep];} ''
        script=${../../scripts/ci/audit-splitcast-cache.sh}
        bash -n "$script"
        bash "$script" --help
        status=0
        bash "$script" --unknown-option || status=$?
        test "$status" = 2
        status=0
        bash "$script" --strict extra || status=$?
        test "$status" = 2
        bash ${../../scripts/ci/test-splitcast-cache.sh} "$script"
        touch "$out"
      '';

      # The pinned nixpkgs package owns Markdown parsing and local URL resolution.
      docs = pkgs.runCommand "documentation-links" {
        nativeBuildInputs = [pkgs.lychee];
        # Lychee initializes its TLS client even for an offline link check.
        SSL_CERT_FILE = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
      } ''
        cd ${self}
        lychee --offline --root-dir "$PWD" README.md AGENTS.md MEMORY.md ROADMAP.md 'docs/**/*.md' 'assets/**/*.md' 'modules/**/*.md' 'fixtures/**/*.md'
        touch "$out"
      '';

      # Nix tracks actual derivation inputs and substitution; no source-path
      # selector, test-of-selector or branch-name-dependent policy.
      # CI separates expensive source builds from ordinary package/host checks.
      validation-core = pkgs.linkFarm "nixfiles-validation-core" (map (name: {
        inherit name;
        path = config.checks.${name};
      }) ((lib.remove "gpui-trial" fastChecks) ++ ["gpui-binaries"]));

      package-updater = pkgs.runCommand "package-updater-tests" {nativeBuildInputs = [pkgs.python3];} ''
        cd ${../../scripts/ci}
        python3 -m unittest -v test_package_updates
        touch "$out"
      '';

      validation = pkgs.linkFarm "nixfiles-validation" (map (name: {
        inherit name;
        path = config.checks.${name};
      }) fastChecks);
    };
  };
}

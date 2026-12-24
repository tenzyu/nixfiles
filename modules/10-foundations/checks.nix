top @ {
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
    package = name:
      lib.findFirst (p: lib.getName p == name)
      (throw "Missing selected desktop package: ${name}")
      packages;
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
      state-versions =
        lib.all (
          host:
            hosts.${host}.config.system.stateVersion
            == "26.11"
            && hosts.${host}.config.home-manager.users.tenzyu.home.stateVersion == "26.11"
        ) ["neko5" "neko6" "neko7"]
        && lib.all (home: home.config.home.stateVersion == "26.11") (lib.attrValues self.homeConfigurations);
      iets-client = lib.all (
        host:
          host.config.local.features.iets.enable
          && lib.any (p: p.outPath == inputs.iets.packages.${system}.default.outPath)
          host.config.environment.systemPackages
          && host.config.nix.package.outPath == host.pkgs.nixVersions.stable.outPath
      ) (lib.attrValues hosts);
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
        desktop.onlyRecovery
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
        stock = hosts.neko5.pkgs.linuxPackages_zen.kernel;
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
    deferredChecks = {
      multi-machine-lab = "Compute integration VM";
      platform-services = "Compute integration VM";
      workload-lifecycle = "Compute workload lifecycle VM";
      tailnet-ingress = "Compute network integration VM";
      compute-host-container = "Compute host container integration VM";
      neko7-mcp-build-vm = "MCP backend continuity and worker lifecycle VM";
      codex-rtk = "Codex system hook VM integration";
      personal-workload-immich = "Immich workload VM";
      personal-workload-syncthing = "Syncthing workload VM";
      splitcast-configs = "Upstream SplitCast binary selfcheck and configuration validation (on demand)";
      neko5-dbus-activation-contract = "Full neko5 profile activation coverage (also required by the system build)";
    };
    registeredChecks = removeAttrs config.checks ["validation"];
    unknownDeferred = lib.subtractLists (lib.attrNames registeredChecks) (lib.attrNames deferredChecks);
    focusedChecks = assert lib.assertMsg (unknownDeferred == []) ("Unknown deferred checks: " + builtins.toJSON unknownDeferred);
      removeAttrs registeredChecks (lib.attrNames deferredChecks);
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      host-policy = assert lib.assertMsg (failures == []) ("Host contract violations: " + builtins.toJSON failures);
        pkgs.runCommand "host-policy" {} "touch $out";

      neko5-dbus-activation-contract =
        lib.findFirst
        (p: p.name == "neko5-dbus-activation-contract")
        (throw "Missing neko5 D-Bus activation contract")
        primary.system.checks;

      neko5-dbus-activation-fixtures =
        pkgs.runCommand "neko5-dbus-activation-fixtures" {
          nativeBuildInputs = [pkgs.python3];
        } ''
          python3 ${../../tests/hardware/dbus-activation.py} ${../../scripts/hardware/check-dbus-activation.py}
          touch "$out"
        '';

      # The fixture exercises boot/switch reconciliation and late hub bind,
      # using the exact executable installed by the host module.
      neko5-ucsi-recovery =
        pkgs.runCommand "neko5-ucsi-recovery-test" {
          nativeBuildInputs = [pkgs.python3];
        } ''
          python3 ${../../tests/hardware/ucsi-recovery.py} ${../../scripts/hardware/neko5-ucsi-recover.py}
          touch "$out"
        '';

      neko5-usb-policy =
        pkgs.runCommand "neko5-usb-policy-test" {
          nativeBuildInputs = [pkgs.bash pkgs.coreutils pkgs.systemd];
        } ''
          bash ${../../tests/hardware/neko5-usb-policy.sh} ${lib.getExe usbPolicy}
          udevadm verify --resolve-names=late --no-style ${pkgs.writeText "99-neko5-usb-policy.rules" primary.services.udev.extraRules}
          touch "$out"
        '';

      # No daemon, store mutation, network or evaluator fallback in this test.
      iets-smoke =
        pkgs.runCommand "iets-evaluator-smoke" {
          nativeBuildInputs = [inputs.iets.packages.${system}.default pkgs.nix pkgs.diffutils];
        } ''
          export HOME="$TMPDIR/home" XDG_CACHE_HOME="$TMPDIR/cache"
          mkdir -p "$HOME" "$XDG_CACHE_HOME"
          expr='{ arithmetic = 6 * 7; toml = builtins.fromTOML "a = 5"; }'
          nix-instantiate --eval --strict --json -E "$expr" > native.json
          iets eval --readonly-mode --json --no-cache -E "$expr" > iets.json
          diff -u native.json iets.json
          mkdir fixture
          printf '%s\n' "{ outputs = { self }: { value = builtins.foldl' (a: b: a + b) 0 [1 2 3]; }; }" > fixture/flake.nix
          test "$(iets eval --readonly-mode --json --no-cache ./fixture#value)" = 6
          touch "$out"
        '';

      neko7-mcp-ordering = let
        plan = import ../50-features/development/_internal/neko7-workers.nix {inherit lib pkgs;};
        listener = server.systemd.services.neko7-mcp;
        names = lib.filter (name: lib.hasPrefix "neko7-mcp-" name && lib.hasSuffix ".path" name) listener.requires;
        units = lib.genAttrs names (name: server.systemd.units.${name}.text);
        fixture = pkgs.writeText "neko7-mcp-watchers.json" (builtins.toJSON units);
        contract =
          lib.sort builtins.lessThan names
          == lib.sort builtins.lessThan (map (w: w.unit + ".path") plan.workers)
          && lib.all (
            w: let
              watcher = server.systemd.paths.${w.unit};
              svc = server.systemd.services.${w.unit}.serviceConfig;
              state = "/var/lib/neko7-mcp/.local/state/${w.queue}";
            in
              lib.elem (w.unit + ".path") listener.after
              && watcher.pathConfig.Unit == w.unit + ".service"
              && watcher.pathConfig.PathExists == state + "/active"
              && lib.hasPrefix (state + "/pending/") watcher.pathConfig.PathExistsGlob
              && (svc.PrivateNetwork or false) == w.privateNetwork
              && svc.SocketBindDeny
              == (
                if w.privateNetwork
                then []
                else ["ipv4:tcp" "ipv6:tcp"]
              )
              && svc.NoNewPrivileges
              && svc.PrivateDevices
              && svc.CapabilityBoundingSet == ""
              && lib.hasSuffix (
                if w.profile == null
                then "/bin/neko7-build worker"
                else if w.profile == "default"
                then "/bin/neko7-exec worker"
                else "/bin/neko7-exec --profile ${w.profile} worker"
              )
              svc.ExecStart
              && svc.ExecStopPost == lib.removeSuffix " worker" svc.ExecStart + " recover"
          )
          plan.workers;
      in
        assert lib.assertMsg contract "MCP worker plan and generated units disagree";
          pkgs.runCommand "neko7-mcp-ordering" {nativeBuildInputs = [pkgs.python3];} ''
            python3 ${../50-features/development/_internal/test-neko7-ordering.py} ${fixture} --static
            python3 ${../../scripts/test-measure-neko7-mcp.py} ${../../scripts/measure-neko7-mcp.py}
            touch "$out"
          '';

      neko7-mcp-build = let
        plan = import ../50-features/development/_internal/neko7-workers.nix {inherit lib pkgs;};
      in
        pkgs.runCommand "neko7-mcp-build-tests" {nativeBuildInputs = [pkgs.python3];} ''
          python3 ${../50-features/development/_internal/test-neko7-build.py} ${../50-features/development/_internal/neko7-build.py} ${plan.file}
          touch "$out"
        '';

      neko7-mcp-discovery = pkgs.runCommand "neko7-mcp-discovery-syntax" {nativeBuildInputs = [pkgs.nodejs_24];} ''
        node --check ${../50-features/development/_internal/neko7-mcp-discovery.mjs}
        touch "$out"
      '';

      neko7-mcp-admission-syntax =
        pkgs.runCommand "neko7-mcp-admission-syntax" {
          nativeBuildInputs = [pkgs.tlaplus];
        } ''
          cp ${../50-features/development/_internal/Admission.tla} Admission.tla
          cp ${../50-features/development/_internal/Admission.cfg} Admission.cfg
          # TLC 1.7.4 exports a local RMI object even for one worker. The
          # hermetic build unit forbids TCP bind; check SANY here and run
          # actual TLC in the private-network NixOS VM fixture instead.
          tlasany Admission.tla > sany.log 2>&1 || { cat sany.log; exit 1; }
          cat sany.log
          grep -F "Semantic processing of module Admission" sany.log
          if grep -Eq "Parse Error|Semantic errors|Fatal errors" sany.log; then
            exit 1
          fi
          cp sany.log "$out"
        '';

      neko7-mcp-build-vm = import ../50-features/development/_internal/neko7-build-vm.nix {
        inherit pkgs;
        module = self.modules.nixos.neko7-mcp;
        nixPackage = server.nix.package;
      };

      # Exercise the actual launcher with a stand-in media process; Phoenix
      # itself is manually installed and is not a Nix build input.
      phoenix-runtime = pkgs.runCommand "phoenix-runtime" {} ''
        export HOME="$TMPDIR/home"
        export XDG_CACHE_HOME="$TMPDIR/cache"
        export GST_REGISTRY_1_0="$TMPDIR/registry.bin"
        unset NIX_PROFILES NIX_LD_LIBRARY_PATH LD_LIBRARY_PATH LIBVA_DRIVERS_PATH
        unset GST_PLUGIN_PATH GST_PLUGIN_PATH_1_0 GST_PLUGIN_SYSTEM_PATH GST_PLUGIN_SYSTEM_PATH_1_0 GST_PLUGIN_SCANNER GST_PLUGIN_SCANNER_1_0
        app="$HOME/.local/opt/discord-phoenix/bin/discord-phoenix"
        mkdir -p "$(dirname "$app")" "$XDG_CACHE_HOME"
        ${lib.getBin hosts.neko5.pkgs.ffmpeg-headless}/bin/ffmpeg -hide_banner -loglevel error \
          -f lavfi -i testsrc2=size=64x64:rate=10 -f lavfi -i sine=frequency=440:sample_rate=44100 \
          -t 1 -c:v libx264 -pix_fmt yuv420p -c:a aac -y "$TMPDIR/sample.mp4"
        cat > "$app" <<'EOF'
        #!${pkgs.runtimeShell}
        set -eu
        test "$LIBVA_DRIVERS_PATH" = /run/opengl-driver/lib/dri
        test -x "$GST_PLUGIN_SCANNER_1_0"
        ${pkgs.python3}/bin/python3 - <<'PY'
        import ctypes
        import os

        for soname in ("libva.so.2", "libgstreamer-1.0.so.0", "libgstapp-1.0.so.0", "libgstvideo-1.0.so.0"):
            ctypes.CDLL(soname)
            assert any(os.path.isfile(os.path.join(p, soname))
                       for p in os.environ["NIX_LD_LIBRARY_PATH"].split(":")), soname
        PY
        gst=${lib.getBin hosts.neko5.pkgs.gst_all_1.gstreamer}/bin
        for element in filesrc queue fakesink appsrc appsink playbin decodebin qtdemux h264parse aacparse avdec_h264 avdec_aac vp8dec vp9dec; do
          "$gst/gst-inspect-1.0" "$element" > /dev/null
        done
        "$gst/gst-launch-1.0" -q filesrc location="$1" ! qtdemux name=demux \
          demux.video_0 ! queue ! h264parse ! avdec_h264 ! fakesink \
          demux.audio_0 ! queue ! aacparse ! avdec_aac ! fakesink
        EOF
        chmod +x "$app"
        ${package "discord-phoenix-native"}/bin/discord-phoenix-native "$TMPDIR/sample.mp4"
        touch "$out"
      '';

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
      notification-activation = pkgs.runCommand "notification-activation" {} ''
        service=${package "mako"}/share/dbus-1/services/org.freedesktop.Notifications.service
        test -f "$service"
        grep -Fx 'Name=org.freedesktop.Notifications' "$service"
        grep -Fx 'SystemdService=mako.service' "$service"
        grep -Fx 'Type=dbus' ${package "mako"}/lib/systemd/user/mako.service
        grep -Fx 'BusName=org.freedesktop.Notifications' ${package "mako"}/lib/systemd/user/mako.service
        touch "$out"
      '';

      # Negative fixtures demand the rendered TOML itself, not just an
      # assertion evaluated later when building a system.
      jay-composition = let
        renderWith = definitions:
          (hosts.neko5.extendModules {
            modules = [{home-manager.users.tenzyu.local.jay = definitions;}];
          }).config.home-manager.users.tenzyu.xdg.configFile."jay/config.toml".text;
        rejects = definitions: !(builtins.tryEval (builtins.deepSeq (renderWith definitions) true)).success;
        changed =
          (hosts.neko5.extendModules {
            modules = [
              ({pkgs, ...}: {
                local.jay.package = pkgs.unstable.jay.overrideAttrs (_: {name = "jay-selection-fixture";});
              })
            ];
          }).config;
        selected = changed.local.jay.package;
        changedHome = changed.home-manager.users.tenzyu;
        parse = home: builtins.fromTOML (builtins.unsafeDiscardStringContext home.xdg.configFile."jay/config.toml".text);
        renamed =
          parse
          (hosts.neko5.extendModules {
            modules = [{networking.hostName = lib.mkForce "jay-identity-fixture";}];
          }).config.home-manager.users.tenzyu;
        outputIdentity =
          renamed.actions.share-output-create.name
          == "jay-identity-fixture-share"
          && renamed.actions.share-output-remove.name == renamed.actions.share-output-create.name
          && (lib.last renamed.outputs).match.connector == "VO-" + renamed.actions.share-output-create.name;
        beforeKeys = (parse hm).shortcuts;
        afterKeys = (parse changedHome).shortcuts;
        findPackage = name: ps:
          lib.findFirst (p: lib.getName p == name)
          (throw "Missing package in Jay authority fixture: ${name}")
          ps;
        differs = name: old: new: (findPackage name old).drvPath != (findPackage name new).drvPath;
        followsOwner =
          selected.drvPath
          != primary.local.jay.package.drvPath
          && lib.any (p: p.drvPath == selected.drvPath) changed.xdg.portal.extraPortals
          && lib.any (p: p.drvPath == selected.drvPath) changed.environment.systemPackages
          && differs "start-jay" primary.environment.systemPackages changed.environment.systemPackages
          && differs "jay-portal-dbus-activation" primary.services.dbus.packages changed.services.dbus.packages
          && lib.all (name: differs name hm.home.packages changedHome.home.packages) ["cclip-picker" "jay-rofi-actions"]
          && afterKeys.Print.exec.prog != beforeKeys.Print.exec.prog
          && afterKeys.logo-shift-s.exec.prog == beforeKeys.logo-shift-s.exec.prog;
      in
        assert lib.assertMsg (rejects {applicationShortcuts.logo-Return = ["fixture-extra-argv"];})
        "Two owners can concatenate application argv";
        assert lib.assertMsg (rejects {shortcuts.logo-h = "focus-right";})
        "An integration can replace a core shortcut";
        assert lib.assertMsg followsOwner "Jay runtime consumers did not follow the selected package";
        assert lib.assertMsg outputIdentity "Jay virtual output identities did not follow the host";
          pkgs.runCommand "jay-composition" {} "touch $out";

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

      cclip-data-control =
        pkgs.runCommand "cclip-ext-data-control" {
          nativeBuildInputs = [pkgs.python3];
        } ''
          python3 ${../../scripts/desktop/test-cclip-data-control.py} ${package "cclip"}/bin
          touch "$out"
        '';

      jay-config-schema = let
        python = pkgs.python3.withPackages (ps: [ps.jsonschema]);
        upstream = primary.local.jay.package.src;
        # Schema validation reads argv as data; never realize application closures.
        # Actual Home Manager configuration retains every store reference.
        daily = pkgs.writeText "jay-neko5.toml" (builtins.unsafeDiscardStringContext desktop.jay);
        idle = pkgs.writeText "jay-idle-lock-fixture.toml" (builtins.unsafeDiscardStringContext desktop.jayIdleToml);
      in
        pkgs.runCommand "jay-config-schema" {nativeBuildInputs = [python];} ''
          python3 ${../../scripts/desktop/test-jay-schema.py} ${upstream}/toml-spec/spec/spec.generated.json ${daily} ${idle}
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

      t3-serve =
        pkgs.runCommand "t3-serve-contract" {
          nativeBuildInputs = [pkgs.bash pkgs.coreutils pkgs.jq];
        } ''
          cp ${../../scripts/test-t3code-tailnet.sh} test.sh
          chmod u+w test.sh
          substituteInPlace test.sh --replace-fail /usr/bin/env ${pkgs.coreutils}/bin/env
          bash test.sh ${pkgs.writeText "t3-serve-restore" server.systemd.services.t3code-tailnet.script}
          touch "$out"
        '';

      # Verify the selected binary without starting a compositor or requiring a GPU.
      # This gate belongs to the ordinary focused DAG, not a second CI build.
      jay-package = pkgs.runCommand "jay-package" {} ''
        test -x ${lib.getExe primary.local.jay.package}
        ${lib.getExe primary.local.jay.package} version
        touch "$out"
      '';

      cache-producer = assert import ../../scripts/kernel/test-profile.nix lib;
        pkgs.runCommandCC "ci-cache-producer" {
          nativeBuildInputs = [pkgs.python3 pkgs.ccache pkgs.jq];
          passthru.plan = let
            kernel = primary.boot.kernelPackages.kernel;
            rom = config.packages.operator-rom;
            endpoints = top.config.networking.hosts.neko7.endpoints;
          in
            assert kernel.isZen && kernel.meta.license.spdxId == "GPL-2.0-only"; {
              cachePort = endpoints.nix-cache.port;
              notifyPort = endpoints.kernel-notify.port;
              config = kernel.configfile.outPath;
              outputs = {
                kernel = kernel.out.outPath;
                modules = kernel.modules.outPath;
                jay = primary.local.jay.package.outPath;
                rom = rom.outPath;
                monitor = rom.monitor.outPath;
              };
            };
        } ''
          python3 -B ${../../scripts/kernel}/test.py
          python3 -B ${../../scripts/kernel}/test_proposal.py
          bash ${../../scripts/kernel}/test-generation.sh
          python3 -B ${../../scripts/ci}/test_kernel_hook.py
          bash ${../../scripts/ci/test-produce-kernel.sh} ${../../scripts/ci/produce-kernel.sh}
          touch "$out"
        '';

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
      docs =
        pkgs.runCommand "documentation-links" {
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
      validation = (pkgs.linkFarm "nixfiles-validation" (lib.mapAttrsToList (name: path: {
          inherit name path;
        })
        focusedChecks)).overrideAttrs (old: {
        passthru =
          (old.passthru or {})
          // {
            plan = {
              focused = lib.attrNames focusedChecks;
              deferred = deferredChecks;
            };
          };
      });
    };
  };
}

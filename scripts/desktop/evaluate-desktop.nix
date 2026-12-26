{flake}: let
  f = flake;
  inherit (f.inputs.nixpkgs) lib;
  c = f.nixosConfigurations.neko5.config;
  h = c.home-manager.users.tenzyu;
  probe =
    (f.nixosConfigurations.neko5.extendModules {
      modules = [f.lib.neko5GamescopeModule];
    }).config;
  nativeIdle =
    (f.nixosConfigurations.neko5.extendModules {
      modules = [
        {
          home-manager.users.tenzyu.local.jay.idleLockMinutes = 10;
        }
      ];
    }).config;
  withoutScopes =
    (f.nixosConfigurations.neko5.extendModules {
      modules = [{home-manager.users.tenzyu.local.features.app2unit.enable = lib.mkForce false;}];
    }).config.home-manager.users.tenzyu;
  audioRulePath = "pipewire/client.conf.d/90-neko5-osu-quantum.conf";
  clientRtPath = "pipewire/client.conf.d/90-neko5-rtkit.conf";
  rtArgs = {
    "rtportal.enabled" = false;
    "rtkit.enabled" = true;
  };

  routes = home: {
    inherit (home.home) sessionVariables sessionPath;
    serviceVariables = home.systemd.user.sessionVariables;
    firefox = home.programs.firefox.configPath;
    zsh = home.programs.zsh.history.path;
  };
  check = compositor: s: let
    sh = s.home-manager.users.tenzyu;
    audio = s.services.pipewire.extraConfig;
    rate = audio.pipewire."90-neko5-rate"."context.properties";
    rules = builtins.fromJSON sh.xdg.configFile.${audioRulePath}.text;
    clientRt = builtins.fromJSON sh.xdg.configFile.${clientRtPath}.text;
    pulseRt = audio.pipewire-pulse."90-neko5-rtkit";
    alsa = (builtins.head s.services.pipewire.wireplumber.extraConfig."90-neko5-alc257-lowlatency"."monitor.alsa.rules").actions."update-props";
    names = map (p: p.name or "") s.environment.systemPackages;
  in {
    profile = s.local.features.jay.enable == (compositor == "jay") && sh.local.features.jay.enable == (compositor == "jay") && s.local.features.gamescope.enable == (compositor == "gamescope");
    launcher = (builtins.elem "start-jay" names) == (compositor == "jay") && (builtins.elem "start-gamescope" names) == (compositor == "gamescope");
    legacyDesktopDisabled = !s.programs.hyprland.enable && !sh.local.features.waybar.enable && !sh.local.features.hyprpaper.enable;
    systemPolicy =
      s.local.features.neko5-hardware.enable
      && s.boot.kernelPackages.kernel.isZen
      && builtins.all (param: let
        key = builtins.head (lib.splitString "=" param);
      in
        builtins.filter (lib.hasPrefix (key + "=")) s.boot.kernelParams == [param]) [
        "preempt=full"
        "intel_pstate=disable"
        "i915.enable_guc=2"
        "rcu_nocbs=all"
        "rcutree.enable_rcu_lazy=0"
      ]
      && builtins.any (line:
        builtins.all (token: lib.hasInfix token line) [
          ''ENV{DEVTYPE}=="disk"''
          ''KERNEL=="nvme[0-9]*n[0-9]*"''
          ''ATTR{queue/scheduler}=="*kyber*"''
          ''ATTR{queue/scheduler}="kyber"''
        ]) (lib.splitString "\n" s.services.udev.extraRules)
      && s.powerManagement.cpuFreqGovernor == "performance"
      && !(s.systemd.services ? neko5-hwp-epp)
      && builtins.elem "multi-user.target" s.systemd.services.neko5-cpu-latency.wantedBy
      && s.services.tailscale.enable
      && s.services.pipewire.enable
      && s.services.openssh.enable
      && s.nix.distributedBuilds;
    resourcePolicy = let
      vm = s.boot.kernel.sysctl;
      prefs = sh.programs.firefox.profiles.default.settings;
    in
      vm."vm.swappiness"
      == 60
      && vm."vm.vfs_cache_pressure" == 100
      && vm."vm.page-cluster" == 0
      && s.zramSwap.enable
      && s.zramSwap.algorithm == "lz4"
      && s.zramSwap.memoryPercent == 50
      && s.zramSwap.priority == 100
      && !s.nix.settings.auto-optimise-store
      && s.nix.settings.max-jobs == 0
      && s.nix.gc.automatic
      && !s.nix.gc.persistent
      && s.nix.optimise.automatic
      && !s.nix.optimise.persistent
      && prefs."browser.tabs.unloadOnLowMemory"
      && lib.all (name: !(builtins.hasAttr name prefs)) [
        "dom.ipc.processPriorityManager.enabled"
        "gfx.webrender.all"
        "layers.acceleration.force-enabled"
        "media.ffmpeg.vaapi.enabled"
        "media.hardware-video-decoding.force-enabled"
        "widget.dmabuf.force-enabled"
      ];
    identity = s.networking.hostName == c.networking.hostName && s.system.stateVersion == c.system.stateVersion && sh.home.stateVersion == h.home.stateVersion && sh.home.homeDirectory == h.home.homeDirectory && routes sh == routes h;
    audio =
      rate."default.clock.rate"
      == 48000
      && rate."default.clock.allowed-rates" == [48000]
      && !(audio.pipewire ? "99-neko5-experiment")
      && !(audio.client ? "90-neko5-osu-quantum")
      && rules
      == {
        "stream.rules" = [
          {
            matches = [{"node.name" = "alsa_playback.osu!";}];
            actions.update-props."node.max-latency" = "64/48000";
          }
        ];
      };
    realtime = s.security.rtkit.enable && clientRt == {"module.rt.args" = rtArgs;} && pulseRt == clientRt && !(audio.pipewire ? "90-neko5-rtkit") && !(audio.client ? "90-neko5-rtkit");
    hardwareAudio = alsa."api.alsa.headroom" == 0 && alsa."api.alsa.period-size" == 128 && alsa."api.alsa.period-num" == 3 && !alsa."api.alsa.disable-tsched";
    desktopPackages = let
      pkgs = sh.home.packages;
      has = name: builtins.any (p: lib.getName p == name) pkgs;
      herdr = builtins.filter (p: (p.pname or "") == "herdr") pkgs;
    in
      !has "cliphist"
      && !has "grimblast"
      && has "cclip-picker" == (compositor == "jay")
      && has "jay-rofi-actions" == (compositor == "jay")
      && has "app2unit"
      && has "app-cpu-weight" == (compositor == "jay")
      && !has "tofi"
      && sh.programs.rofi.enable
      && !sh.local.features.tofi.enable
      && sh.local.features.desktop-tools.enable
      && sh.local.features.obs-studio.enable
      && sh.programs.obs-studio.enable
      && sh.local.features.easyeffects.enable
      && has "easyeffects"
      && sh.local.features.chatterino.enable
      && builtins.any (p: p.drvPath == f.nixosConfigurations.neko5.pkgs.chatterino2.drvPath) pkgs
      && !s.services.gvfs.enable
      && s.services.udisks2.enable
      && builtins.length herdr == 1
      && (
        if compositor == "jay"
        then (builtins.head herdr).unwrapped.drvPath == f.nixosConfigurations.neko5.pkgs.herdr.drvPath
        else (builtins.head herdr).drvPath == f.nixosConfigurations.neko5.pkgs.herdr.drvPath
      );
    drv = s.system.build.toplevel.drvPath;
  };
in {
  result = {
    primary = check "jay" c;
    probe = check "gamescope" probe;
    applicationScopeIsolation = let
      parse = home: (builtins.fromTOML (builtins.unsafeDiscardStringContext home.xdg.configFile."jay/config.toml".text)).shortcuts;
      active = parse h;
      inactive = parse withoutScopes;
      prefix = builtins.unsafeDiscardStringContext (lib.escapeShellArgs h.local.app2unit.scope.argv);
      unscopedPackages = map lib.getName withoutScopes.home.packages;
    in
      h.local.app2unit.scope.argv
      != []
      && withoutScopes.local.app2unit.scope.argv == []
      && h.local.app2unit.scope.slice == withoutScopes.local.app2unit.scope.slice
      && inactive.logo-b.exec == ["firefox"]
      && inactive.logo-o.exec == ["osu-lazer"]
      && inactive.logo-Return.exec == [(lib.last active.logo-Return.exec)]
      && lib.all (
        key:
          lib.elem (prefix + " {cmd}") active.${key}.exec
          && !(lib.elem "-run-command" inactive.${key}.exec)
          && !(lib.elem "-run-shell-command" inactive.${key}.exec)
      ) ["logo-space" "logo-r"]
      && !(lib.elem "app2unit" unscopedPackages)
      && !(lib.elem "app-cpu-weight" unscopedPackages);
    jayControls = let
      parse = home: builtins.fromTOML (builtins.unsafeDiscardStringContext home.xdg.configFile."jay/config.toml".text);
      actual = parse h;
      idle = parse nativeIdle.home-manager.users.tenzyu;
      modeOperations = {
        m = "toggle-mono";
        p = "focus-parent";
        b = "toggle-bar";
        t = "toggle-titles";
        d = "toggle-visualize-compositing";
        s = {
          type = "toggle-overlay";
          name = "scratch";
        };
        h = "hide-overlays";
        a = "create-mark";
        j = "jump-to-mark";
        o = "$share-output-create";
        x = "$share-output-remove";
        Escape = "clear-modes";
      };
    in
      h.local.jay.idleLockMinutes
      == null
      && actual.shortcuts.Print.exec.privileged
      && lib.hasSuffix "/bin/jay-native-screenshot" actual.shortcuts.Print.exec.prog
      && actual.shortcuts.Print.exec.args == []
      && actual.shortcuts.logo-Print.exec.privileged
      && lib.hasSuffix "/bin/jay-screenshot" actual.shortcuts.logo-Print.exec.prog
      && actual.shortcuts.logo-Print.exec.args == ["full"]
      && actual.shortcuts.logo-shift-s.exec == (actual.shortcuts.logo-Print.exec // {args = ["area"];})
      && builtins.length actual.shortcuts.logo-semicolon == 3
      && builtins.head actual.shortcuts.logo-semicolon
      == {
        type = "latch-mode";
        name = "desktop";
      }
      && builtins.elemAt actual.shortcuts.logo-semicolon 1
      == {
        type = "set-theme";
        theme.bar-bg-color = "#454f84";
      }
      && lib.hasSuffix "/bin/notify-send" (builtins.head (lib.last actual.shortcuts.logo-semicolon).exec)
      && lib.all (key: lib.hasInfix (key + "  ") (lib.last (lib.last actual.shortcuts.logo-semicolon).exec))
      (lib.attrNames modeOperations)
      && h.services.mako.settings."app-name=Jay".height == 360
      && actual.shortcuts.logo-ctrl-l == "$lock"
      && actual.actions.lock.exec.tag == "nixfiles-lock"
      && !(actual.actions.lock.exec ? privileged)
      && lib.hasSuffix "/bin/swaylock" actual.actions.lock.exec.prog
      && actual.clients
      == [
        {
          match.tag = "nixfiles-lock";
          capabilities = ["session-lock" "layer-shell"];
        }
      ]
      && c.security.pam.services ? swaylock
      && actual.modes.desktop.shortcuts
      == lib.mapAttrs (_: action: [
        {
          type = "set-theme";
          theme.bar-bg-color = actual.theme.bar-bg-color;
        }
        action
      ]) (actual.shortcuts // modeOperations)
      && actual.actions.share-output-create
      == {
        type = "create-virtual-output";
        name = "neko5-share";
      }
      && actual.actions.share-output-remove
      == {
        type = "remove-virtual-output";
        name = "neko5-share";
      }
      && actual.workspaces.scratch.type == "overlay"
      && builtins.length actual.outputs == 2
      && (lib.last actual.outputs)
      == {
        name = "share";
        match.connector = "VO-neko5-share";
        enabled = true;
        mode = {
          width = 1280;
          height = 720;
          refresh-rate = 60.0;
        };
      }
      && actual.device-config-filter == "new"
      && !actual.auto-reload
      && !(actual ? on-idle)
      && !(actual ? idle)
      && idle.on-idle == "$lock"
      && idle.idle
      == {
        minutes = 10;
        grace-period.seconds = 5;
      }
      && builtins.removeAttrs idle ["on-idle" "idle"] == actual;
    jayIdleToml = nativeIdle.home-manager.users.tenzyu.xdg.configFile."jay/config.toml".text;
    demandDriven = let
      actual = builtins.fromTOML (builtins.unsafeDiscardStringContext h.xdg.configFile."jay/config.toml".text);
      networkPolicy = host: let
        home = host.home-manager.users.tenzyu;
        registrations =
          map (p: lib.toLower (lib.getName p))
          (host.services.dbus.packages ++ host.systemd.packages ++ host.environment.systemPackages);
        legacy = ["networkmanager" "wpa_supplicant" "gvfs"];
      in
        host.local.features.iwd.enable
        && lib.elem "wheel" host.users.users.tenzyu.extraGroups
        && host.systemd.services ? iwd
        && !(host.systemd.services ? NetworkManager)
        && !(host.systemd.services ? wpa_supplicant)
        && lib.elem "iwd" registrations
        && lib.all (name: !(lib.elem name registrations)) legacy
        && host.services.pipewire.socketActivation
        && home.local.features.iwd.enable
        && !host.networking.networkmanager.enable
        && !host.networking.wireless.enable
        && host.networking.wireless.iwd.enable
        && host.local.users.tenzyu.features.networkmanager-access.enable != true
        && !(lib.elem "networkmanager" host.users.users.tenzyu.extraGroups)
        && host.networking.wireless.iwd.settings.General.EnableNetworkConfiguration
        && host.networking.wireless.iwd.settings.Network.NameResolvingService == "resolvconf"
        && host.networking.wireless.iwd.settings.Network.EnableIPv6
        && host.networking.wireless.iwd.settings.Network.RoutePriorityOffset == 300
        && host.networking.wireless.iwd.settings.DriverQuirks.PowerSaveDisable == "*"
        && host.networking.resolvconf.enable
        && host.networking.dhcpcd.allowInterfaces == ["en*" "eth*"]
        && host.networking.nameservers == ["1.1.1.1" "1.0.0.1" "8.8.8.8" "8.8.4.4"]
        && host.services.tailscale.enable
        && host.services.openssh.enable
        && home.programs.zsh.shellAliases.wifi == "iwctl"
        && host.i18n.inputMethod.enable
        && host.i18n.inputMethod.type == c.i18n.inputMethod.type
        && host.services.pipewire.enable
        && !host.services.gvfs.enable
        && host.services.udisks2.enable
        && home.xdg.mime.enable
        && host.xdg.mime.enable
        && host.xdg.menus.enable
        && home.xdg.mimeApps.defaultApplications == h.xdg.mimeApps.defaultApplications;
    in
      lib.all networkPolicy [c probe]
      && c.networking.firewall.interfaces == probe.networking.firewall.interfaces
      && lib.any (p: lib.getName p == "iwmenu") h.home.packages
      && builtins.isList actual.shortcuts.logo-n.exec
      && lib.hasSuffix "/bin/iwmenu" (builtins.elemAt actual.shortcuts.logo-n.exec ((builtins.length actual.shortcuts.logo-n.exec) - 3))
      && lib.drop ((builtins.length actual.shortcuts.logo-n.exec) - 2) actual.shortcuts.logo-n.exec == ["-l" "rofi"]
      && !(lib.any (p: lib.getName p == "iwmenu") probe.home-manager.users.tenzyu.home.packages);
    xwaylandPolicy = let
      names = host: map lib.getName (host.environment.systemPackages ++ host.home-manager.users.tenzyu.home.packages);
      absent = ["xclip" "parsec-xwayland" "parsec-xwayland.desktop" "xwayland" "gamescope" "steam-gamescope" "steam-gaming" "steam-gaming.desktop" "game-scope"];
      comparison = names probe;
    in
      !c.programs.gamescope.enable
      && !c.programs.steam.gamescopeSession.enable
      && c.programs.steam.enable
      && c.programs.gamemode.enable
      && !h.local.features.parsec.enable
      && !h.local.features.xclip.enable
      && lib.all (name: !(lib.elem name (names c))) absent
      && probe.programs.gamescope.enable
      && probe.programs.steam.gamescopeSession.enable
      && lib.elem "xwayland" comparison
      && lib.elem "steam-gaming" comparison
      && lib.elem "game-scope" comparison
      && lib.all (name: f.nixosConfigurations.${name}.config.home-manager.users.tenzyu.local.features.xclip.enable) ["neko6" "neko7"];
    recoveryLayouts = lib.all (
      host: let
        rescue = host.specialisation.neko5-rescue.configuration;
      in
        builtins.attrNames host.specialisation
        == ["neko5-recovery" "neko5-rescue"]
        && host.preservation.enable
        && host.fileSystems."/".fsType == "tmpfs"
        && host.boot.tmp.cleanOnBoot
        && !host.boot.tmp.useTmpfs
        && host.fileSystems."/tmp".device == "/root/volume/scratch"
        && !host.specialisation.neko5-rescue.inheritParentConfig
        && rescue.fileSystems."/root/volume".device == host.fileSystems."/root/volume".device
        && lib.elem "ro" rescue.fileSystems."/root/volume".options
        && !rescue.services.openssh.enable
        && host.specialisation.neko5-recovery.configuration.boot.kernelPackages.kernel.outPath
        != host.boot.kernelPackages.kernel.outPath
    ) [c probe];
    audioIsolated = lib.all (name: let
      otherSystem = f.nixosConfigurations.${name}.config;
      other = otherSystem.home-manager.users.tenzyu;
    in
      !(builtins.hasAttr audioRulePath other.xdg.configFile)
      && !(builtins.hasAttr clientRtPath other.xdg.configFile)
      && !(otherSystem.services.pipewire.extraConfig.pipewire-pulse ? "90-neko5-rtkit")) ["neko6" "neko7"];
    presentationCcsScope =
      h.local.osuLazer.disableIntelCcs
      && !probe.home-manager.users.tenzyu.local.osuLazer.disableIntelCcs
      && lib.all (name: !(f.nixosConfigurations.${name}.config.home-manager.users.tenzyu.local.osuLazer.disableIntelCcs or false)) ["neko6" "neko7"];
    jay = h.xdg.configFile."jay/config.toml".text;
    skinAssociation = h.xdg.mimeApps.defaultApplications."application/x-osu-skin";
    beatmapAssociation = h.xdg.mimeApps.defaultApplications."application/x-osu-beatmap";
    fileAssociation = h.xdg.mimeApps.defaultApplications."inode/directory";
    alacrittyOsc52 = h.programs.alacritty.settings.terminal.osc52;
    herdrReusesStock = let
      packages = builtins.filter (p: (p.pname or "") == "herdr") h.home.packages;
      stock = f.nixosConfigurations.neko5.pkgs.herdr;
    in
      builtins.length packages == 1 && (builtins.head packages).unwrapped.drvPath == stock.drvPath;
  };
}

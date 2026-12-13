{flake}: let
  f = flake;
  inherit (f.inputs.nixpkgs) lib;
  c = f.nixosConfigurations.neko5.config;
  h = c.home-manager.users.tenzyu;
  probe = (f.nixosConfigurations.neko5.extendModules {
    modules = [f.lib.neko5GamescopeModule];
  }).config;
  iwd = (f.nixosConfigurations.neko5.extendModules {
    modules = [f.lib.neko5IwdModule];
  }).config;
  noGvfs = (f.nixosConfigurations.neko5.extendModules {
    modules = [f.lib.neko5NoGvfsModule];
  }).config;
  native = (f.nixosConfigurations.neko5.extendModules {
    modules = [f.lib.neko5JayNativeModule];
  }).config;
  nativeIdle = (f.nixosConfigurations.neko5.extendModules {
    modules = [f.lib.neko5JayNativeModule {
      home-manager.users.tenzyu.local.jay.idleLockMinutes = 10;
    }];
  }).config;
  audioRulePath = "pipewire/client.conf.d/90-neko5-osu-quantum.conf";
  clientRtPath = "pipewire/client.conf.d/90-neko5-rtkit.conf";
  rtArgs = { "rtportal.enabled" = false; "rtkit.enabled" = true; };

  routes = home: {
    inherit (home.home) sessionVariables sessionPath;
    serviceVariables = home.systemd.user.sessionVariables;
    firefox = home.programs.firefox.configPath;
    zsh = home.programs.zsh.history.path;
  };
  check = compositor: s:
    let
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
      systemPolicy = s.local.features.neko5-hardware.enable && (builtins.elem "preempt=full" s.boot.kernelParams) && s.powerManagement.cpuFreqGovernor == "powersave" && (s.systemd.services ? neko5-hwp-epp) && s.services.tailscale.enable && s.services.pipewire.enable && s.services.openssh.enable && s.nix.distributedBuilds;
      resourcePolicy = let
        vm = s.boot.kernel.sysctl;
        prefs = sh.programs.firefox.profiles.default.settings;
      in
        vm."vm.swappiness" == 60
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
      audio = rate."default.clock.rate" == 48000 && rate."default.clock.allowed-rates" == [48000] && !(audio.pipewire ? "99-neko5-experiment") && !(audio.client ? "90-neko5-osu-quantum") && rules == { "stream.rules" = [{ matches = [{ "node.name" = "alsa_playback.osu!"; }]; actions.update-props."node.max-latency" = "64/48000"; }]; };
      realtime = s.security.rtkit.enable && clientRt == { "module.rt.args" = rtArgs; } && pulseRt == clientRt && !(audio.pipewire ? "90-neko5-rtkit") && !(audio.client ? "90-neko5-rtkit");
      hardwareAudio = alsa."api.alsa.headroom" == 0 && alsa."api.alsa.period-size" == 128 && alsa."api.alsa.period-num" == 3 && !alsa."api.alsa.disable-tsched";
      desktopPackages = let
        pkgs = sh.home.packages;
        has = name: builtins.any (p: lib.getName p == name) pkgs;
        herdr = builtins.filter (p: (p.pname or "") == "herdr") pkgs;
      in !has "cliphist" && !has "grimblast"
        && has "cclip-picker" == (compositor == "jay")
        && has "jay-rofi-actions" == (compositor == "jay")
        && has "app2unit"
        && has "app-cpu-weight" == (compositor == "jay")
        && !has "tofi"
        && sh.programs.rofi.enable && !sh.local.features.tofi.enable
        && sh.local.features.desktop-tools.enable
        && sh.local.features.obs-studio.enable && sh.programs.obs-studio.enable
        && sh.local.features.easyeffects.enable && has "easyeffects"
        && sh.local.features.chatterino.enable
        && builtins.any (p: p.drvPath == f.nixosConfigurations.neko5.pkgs.chatterino2.drvPath) pkgs
        && s.services.gvfs.enable && s.services.udisks2.enable
        && builtins.length herdr == 1
        && (if compositor == "jay"
          then (builtins.head herdr).unwrapped.drvPath == f.nixosConfigurations.neko5.pkgs.herdr.drvPath
          else (builtins.head herdr).drvPath == f.nixosConfigurations.neko5.pkgs.herdr.drvPath);
      drv = s.system.build.toplevel.drvPath;
    };
in {
  result = {
  primary = check "jay" c;
  probe = check "gamescope" probe;
  jayNativeCandidate = let
    parse = home: builtins.fromTOML (builtins.unsafeDiscardStringContext home.xdg.configFile."jay/config.toml".text);
    baseline = parse h;
    nh = native.home-manager.users.tenzyu;
    actual = parse nh;
    idle = parse nativeIdle.home-manager.users.tenzyu;
    additions = ["logo-semicolon" "logo-ctrl-l" "logo-Print" "Print"];
  in !h.local.jay.nativeControls && h.local.jay.idleLockMinutes == null
    && nh.local.jay.nativeControls && nh.local.jay.idleLockMinutes == null
    && builtins.removeAttrs actual ["actions" "shortcuts" "outputs" "modes" "workspaces" "clients" "auto-reload" "device-config-filter"] == builtins.removeAttrs baseline ["actions" "shortcuts" "outputs"]
    && builtins.removeAttrs actual.shortcuts additions == builtins.removeAttrs baseline.shortcuts ["Print"]
    && builtins.removeAttrs actual.actions ["lock" "share-output-create" "share-output-remove"] == baseline.actions
    && actual.shortcuts.logo-Print == baseline.shortcuts.Print
    && actual.shortcuts.logo-shift-s == baseline.shortcuts.logo-shift-s
    && actual.shortcuts.Print.exec.privileged
    && lib.hasSuffix "/bin/jay-native-screenshot" actual.shortcuts.Print.exec.prog
    && actual.shortcuts.Print.exec.args == []
    && actual.shortcuts.logo-semicolon == {type = "latch-mode"; name = "desktop";}
    && actual.shortcuts.logo-ctrl-l == "$lock"
    && actual.actions.lock.exec.tag == "nixfiles-lock"
    && !(actual.actions.lock.exec ? privileged)
    && lib.hasSuffix "/bin/swaylock" actual.actions.lock.exec.prog
    && actual.clients == [{match.tag = "nixfiles-lock"; capabilities = ["session-lock" "layer-shell"];}]
    && native.security.pam.services ? swaylock
    && actual.modes.desktop.shortcuts.o == "$share-output-create"
    && actual.modes.desktop.shortcuts.x == "$share-output-remove"
    && actual.modes.desktop.shortcuts.Escape == "clear-modes"
    && actual.actions.share-output-create == {type = "create-virtual-output"; name = "neko5-share";}
    && actual.actions.share-output-remove == {type = "remove-virtual-output"; name = "neko5-share";}
    && actual.workspaces.scratch.type == "overlay"
    && lib.init actual.outputs == baseline.outputs
    && (lib.last actual.outputs) == {
      name = "share"; match.connector = "VO-neko5-share"; enabled = true;
      mode = {width = 1280; height = 720; refresh-rate = 60.0;};
    }
    && actual.device-config-filter == "new" && !actual.auto-reload
    && !(actual ? on-idle) && !(actual ? idle)
    && idle.on-idle == "$lock" && idle.idle == {minutes = 10; grace-period.seconds = 5;}
    && builtins.removeAttrs idle ["on-idle" "idle"] == actual
    && native.services.tailscale.enable && native.services.pipewire.enable
    && native.i18n.inputMethod.type == c.i18n.inputMethod.type
    && nh.local.osuLazer.disableIntelCcs == h.local.osuLazer.disableIntelCcs;
  jayNativeToml = native.home-manager.users.tenzyu.xdg.configFile."jay/config.toml".text;
  demandDrivenCandidates = let
    ih = iwd.home-manager.users.tenzyu;
    gh = noGvfs.home-manager.users.tenzyu;
    it = builtins.fromTOML (builtins.unsafeDiscardStringContext ih.xdg.configFile."jay/config.toml".text);
    bt = builtins.fromTOML (builtins.unsafeDiscardStringContext h.xdg.configFile."jay/config.toml".text);
    equalExceptWifi = builtins.removeAttrs it.shortcuts ["logo-n"] == bt.shortcuts;
  in
    c.networking.networkmanager.enable && c.services.gvfs.enable
    && !c.networking.wireless.iwd.enable && h.programs.zsh.shellAliases.wifi == "nmtui"
    && !iwd.networking.networkmanager.enable && !iwd.networking.wireless.enable
    && iwd.networking.wireless.iwd.enable
    && !iwd.local.users.tenzyu.features.networkmanager-access.enable
    && !(lib.elem "networkmanager" iwd.users.users.tenzyu.extraGroups)
    && iwd.networking.wireless.iwd.settings.General.EnableNetworkConfiguration
    && iwd.networking.wireless.iwd.settings.Network.NameResolvingService == "resolvconf"
    && iwd.networking.resolvconf.enable && iwd.networking.dhcpcd.allowInterfaces == ["en*" "eth*"]
    && iwd.networking.nameservers == c.networking.nameservers
    && iwd.services.tailscale.enable && iwd.services.openssh.enable
    && iwd.networking.firewall.interfaces == c.networking.firewall.interfaces
    && iwd.services.gvfs.enable && iwd.services.udisks2.enable
    && ih.programs.zsh.shellAliases.wifi == "iwctl"
    && lib.any (p: lib.getName p == "iwmenu") ih.home.packages
    && equalExceptWifi && builtins.isList it.shortcuts.logo-n.exec
    && lib.hasSuffix "/bin/iwmenu" (builtins.elemAt it.shortcuts.logo-n.exec ((builtins.length it.shortcuts.logo-n.exec) - 3))
    && lib.drop ((builtins.length it.shortcuts.logo-n.exec) - 2) it.shortcuts.logo-n.exec == ["-l" "rofi"]
    && it.on-graphics-initialized == bt.on-graphics-initialized
    && !noGvfs.services.gvfs.enable && noGvfs.services.udisks2.enable
    && noGvfs.networking.networkmanager.enable
    && gh.xdg.mimeApps.defaultApplications == h.xdg.mimeApps.defaultApplications
    && gh.xdg.mime.enable && noGvfs.xdg.mime.enable && noGvfs.xdg.menus.enable
    && gh.xdg.configFile."jay/config.toml".text == h.xdg.configFile."jay/config.toml".text
    && lib.all (candidate: candidate.services.pipewire.enable
      && candidate.home-manager.users.tenzyu.local.osuLazer.disableIntelCcs == h.local.osuLazer.disableIntelCcs
      && candidate.i18n.inputMethod.enable && candidate.i18n.inputMethod.type == c.i18n.inputMethod.type
      && candidate.services.tailscale.enable) [iwd noGvfs];
  onlyProbe = c.specialisation == {} && probe.specialisation == {};
  audioIsolated = lib.all (name: let
    otherSystem = f.nixosConfigurations.${name}.config;
    other = otherSystem.home-manager.users.tenzyu;
  in !(builtins.hasAttr audioRulePath other.xdg.configFile)
    && !(builtins.hasAttr clientRtPath other.xdg.configFile)
    && !(otherSystem.services.pipewire.extraConfig.pipewire-pulse ? "90-neko5-rtkit")) ["neko6" "neko7"];
  presentationCcsScope = h.local.osuLazer.disableIntelCcs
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
  in builtins.length packages == 1 && (builtins.head packages).unwrapped.drvPath == stock.drvPath;
  };
}

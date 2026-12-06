{flake}: let
  f = flake;
  inherit (f.inputs.nixpkgs) lib;
  c = f.nixosConfigurations.neko5.config;
  h = c.home-manager.users.tenzyu;
  probe = (f.nixosConfigurations.neko5.extendModules {
    modules = [f.lib.neko5GamescopeModule];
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
        held = builtins.elem "firefox" sh.local.homeMigration.legacyGroups;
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
        && (held || (
          prefs."browser.tabs.unloadOnLowMemory"
          && lib.all (name: !(builtins.hasAttr name prefs)) [
            "dom.ipc.processPriorityManager.enabled"
            "gfx.webrender.all"
            "layers.acceleration.force-enabled"
            "media.ffmpeg.vaapi.enabled"
            "media.hardware-video-decoding.force-enabled"
            "widget.dmabuf.force-enabled"
          ]
        ));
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
          then (builtins.head herdr).unwrapped.drvPath == f.nixosConfigurations.neko5.pkgs.llm-agents.herdr.drvPath
          else (builtins.head herdr).drvPath == f.nixosConfigurations.neko5.pkgs.llm-agents.herdr.drvPath);
      drv = s.system.build.toplevel.drvPath;
    };
in {
  result = {
  primary = check "jay" c;
  probe = check "gamescope" probe;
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
  fileAssociation = h.xdg.mimeApps.defaultApplications."inode/directory";
  alacrittyOsc52 = h.programs.alacritty.settings.terminal.osc52;
  herdrReusesStock = let
    packages = builtins.filter (p: (p.pname or "") == "herdr") h.home.packages;
    stock = f.nixosConfigurations.neko5.pkgs.llm-agents.herdr;
  in builtins.length packages == 1 && (builtins.head packages).unwrapped.drvPath == stock.drvPath;
  };
}

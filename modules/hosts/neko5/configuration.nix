{
  inputs,
  lib,
  self,
  ...
}: {
  imports = [
    ./audio/pipewire.nix
    ./audio/pipewire-osu-lazer.nix
    ./desktop/checks.nix
    ./desktop/dbus-activation.nix
    ./desktop/gamescope.nix
    ./hardware-configuration.nix
    ./kernel/performance.nix
    ./nix/remote-builds.nix
    ./storage/checks.nix
    ./storage/disk.nix
    ./usb/ucsi-recovery.nix
    ./usb/policy.nix
  ];

  perSystem.frameworkSuites.configurations.testSshAccessKeysAreScopedToTheirTargetHost = {
    expr = lib.attrNames (lib.filterAttrs (_: host:
        lib.any (key: lib.hasSuffix "neko7-to-neko5" key)
        (host.config.users.users.tenzyu.openssh.authorizedKeys.keys or []))
      self.nixosConfigurations);
    expected = ["neko5"];
  };

  configurations.nixos.neko5.module = {
    imports = [
      (import ./storage/ephemeral-root.nix inputs.preservation)
      self.modules.nixos._home-state
      ./storage/home.nix
    ];

    # This key permits the neko7 -> neko5 SSH path only.
    # Generic SSH enablement must not grant access to other hosts.
    local.users.tenzyu.accountModule.openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBeiSmoim2RKyd6smA5t86Pr7Lt+nOF1oXEHQjsw74O5 neko7-to-neko5"
    ];

    # Physical panel and personal application bindings, not generic Jay defaults.
    local.users.tenzyu.homeModule.local.jay = {
      output = {
        connector = "eDP-1";
        width = 1366;
        height = 768;
        scale = 1.0;
        # osu! EGL did not request tearing; variant3 stayed at 60 sync flips/s.
        # Variant2 + osu!-scoped noccs sustained 480 async flips/s on this panel.
        # Other fullscreen apps may fall back to sync if their buffers are incompatible.
        tearingMode = "variant2";
      };
      applicationShortcuts = {
        logo-b = ["firefox"];
        logo-o = ["osu-lazer"];
      };
    };
    # Preserve direct scanout while avoiding the Gen9 CCS async-flip rejection.
    local.users.tenzyu.homeModule.local.osuLazer.disableIntelCcs = true;
    local.users.tenzyu.homeModule.local.zex.defaultFileManager = true;

    # Standalone iwd owns Wi-Fi; keep the previous DNS and no-power-save policy.
    networking.nameservers = ["1.1.1.1" "1.0.0.1" "8.8.8.8" "8.8.4.4"];
    networking.wireless.iwd.settings.DriverQuirks.PowerSaveDisable = "*";

    # iwd configures Wi-Fi independently. Do not wait for an IP address on
    # unplugged Ethernet interfaces; retain DHCP startup waiting when an
    # admitted wired interface has carrier.
    networking.dhcpcd.wait = "if-carrier-up";

    # Keep MIME, menus, local file opening and udisks2 without the GVFS daemon.
    services.gvfs.enable = false;

    system.stateVersion = "26.11";

    local = {
      context = {
        flakePath = "/home/tenzyu/.nixfiles";
      };
      features = {
        neko5-hardware.enable = true;
        laptop-input.enable = true;

        kernel-latest.enable = false;
        systemd-boot.enable = true;
        zsh.enable = true;

        time.enable = true;
        locale.enable = true;
        fonts.enable = true;
        gnome-keyring.enable = true;

        nix.enable = true;
        iets.enable = true;
        nix-remote-client.enable = true;
        nix-cache-client.enable = true;
        stub-ld.enable = true;

        iwd.enable = true;
        nsncd-resolver-lifecycle.enable = true;
        ssh.enable = true;
        sops-nix.enable = true;
        tailscale.enable = true;

        pipewire.enable = true;
        udiskie.enable = true;
        file-services.enable = true;
        fcitx5.enable = true;

        intel-graphics.enable = true;
        wayland-session.enable = false;
        jay.enable = true;
        hyprland-core.enable = false;
        hyprland-tenzyu.enable = false;
        desktop-performance.enable = true;
        splitcast-zero-obs.enable = true;
        gaming-mouse.enable = true;
        open-tablet-driver.enable = true;
        otd-access.enable = true; # for flash custom firmware

        # NOTE: Under configuration.
        splitcast-capture.enable = false;

        docker-rootless.enable = false;
        hyprlock.enable = false;
        waydroid.enable = false;
        bluetooth.enable = false;
      };
    };

    local.users.tenzyu = {
      enable = true;
      accountModule.extraGroups = ["wheel"];
      homeModule = {
        imports = [./desktop/home.nix ./kernel/module-history.nix];
        services.splitcast.settings.peer.ssh_host = "neko7";
        home.stateVersion = "26.11";
        # Only explicit output links should pin completed builds on this laptop.
        xdg.configFile."iets/iets.toml".text = "build-gc-root = false\n";
        local.user.email = "tenzyu.on@gmail.com";
      };

      features = {
        iwd.enable = true;
        nix-access.enable = true;
        catppuccin.enable = true;
        zsh.enable = true;
        nh.enable = true;
        nix-tools.enable = true;
        dua.enable = true;
        git-tools.enable = true;
        gitui.enable = true;
        disk-tools.enable = true;
        herdr.enable = true;

        common.enable = true;
        packages-common.enable = true;
        xclip.enable = false;
        btop.enable = true;
        fastfetch.enable = true;
        fzf.enable = true;
        git.enable = true;
        neovim.enable = true;
        starship.enable = true;
        tmux.enable = false;
        yazi.enable = true;
        zoxide.enable = true;

        jay.enable = true;
        kitty.enable = false;
        alacritty.enable = true;
        # Restore the stock Wayland-capable launcher after intermittent Tofi startup.
        rofi.enable = true;
        app2unit.enable = true;
        tofi.enable = false;
        cclip.enable = true;
        waybar.enable = false;
        mako.enable = true;
        wlogout.enable = true;
        hyprpaper.enable = false;
        desktop-tools.enable = true;
        obs-studio.enable = true;
        splitcast-zero-obs.enable = true;
        easyeffects.enable = true;
        firefox.enable = true;
        chromium.enable = true;
        zed-editor.enable = false;
        hyprland-tenzyu.enable = false;
        hyprland-core.enable = false;
        skwir.enable = true;
        zex.enable = true;
        tty7.enable = true;
        quiet-md.enable = true;
        aviary.enable = true;
        sysman.enable = true;
        osu-lazer.enable = true;
        parsec.enable = false;
        dolphin.enable = false;
        file-services.enable = true;
        ark.enable = true;
        steam.enable = true;
        discord.enable = true;
        discord-phoenix.enable = true;
        chatterino.enable = true;
        prismlauncher.enable = true;

        home-layout.enable = true;

        # NOTE: under construction.
        splitcast-capture.enable = false;

        # NOTE: it's running on neko7 now.
        opencode.enable = false;
        rtk.enable = false;

        codex.enable = false;
        onair.enable = false;
        llmproxy.enable = false;
        castalia.enable = false;
        android-mic.enable = false;
      };
    };
  };
}

{
  computeProducer,
  self,
  ...
}: {
  _module.args.computeProducer = "neko7";

  perSystem._module.args.computeFixture = {
    host = self.nixosConfigurations.${computeProducer};
    user = "tenzyu";
  };

  imports = [
    ./hardware-configuration.nix
    ./kernel/producer.nix
    ./network/endpoints.nix
    ./nix/neko5.nix
    ./workloads/profiles.nix
    ./workloads/splitcast.nix
  ];

  configurations.nixos.neko7.module = {
    # Keep the T3 user service running after logout and across reboots.
    local.users.tenzyu.accountModule.linger = true;

    # 16 available CPUs; four parallel derivations with four build threads each.
    nix.settings = {
      max-jobs = 4;
      cores = 4;
      max-substitution-jobs = 64;
      http-connections = 128;
    };

    # Host-specific uplink belongs to the host, not to a game bundle.
    networking.nat = {
      enable = true;
      externalInterface = "ens18";
    };
    # Android (nekosm1) access to neko7; preserve existing authorized keys.
    local.users.tenzyu.accountModule.openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICFSHWkNf1cLdqztiXeoYTmN5eetgZLKaupqH3hk9uBL neko7 key"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDY3E3vfeka0KAjF247PPJ0xwQSaChBDAjlT//oPUENp nekosm1-termux-neko7"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEA48dVV7Lh9zkdbfeZ3tmvaG0IdKX4nspUNqedg0pTj herdr"
    ];

    system.stateVersion = "26.11";

    local = {
      context = {
        flakePath = "/home/tenzyu/.nixfiles";
      };
      features = {
        # Physical machine, boot, kernel, storage
        neko7-hardware.enable = true;
        systemd-boot.enable = true;
        qemu-guest-profile.enable = true;
        kernel-latest.enable = false;
        nvidia-graphics.enable = true;

        # Network and ingress boundary
        networkmanager.enable = true;
        disable-ipv6.enable = true;
        resolvconf-blacklist-gateway.enable = true;
        tailscale.enable = true;
        ssh.enable = true;
        tailnet-ingress.enable = true;
        preview-gateway.enable = true;

        # Nix and execution substrate
        nix.enable = true;
        iets.enable = true;
        nix-remote-builder.enable = true;
        nix-cache-server.enable = true;
        incus.enable = true;
        docker-rootless.enable = true;
        codex-rtk.enable = true;
        codex-sandbox.enable = true;
        t3code-browser.enable = true;
        stub-ld.enable = true;
        nix-ld.enable = true;
        llama-cpp-cuda.enable = true;

        # Operator telemetry, credentials and control plane
        sops-nix.enable = true;
        neko7-mcp.enable = true;
        platform-observability.enable = true;
        execution-discovery.enable = true;
        t3code-tailnet.enable = true;

        # Persistent workload placement
        splitcast-production.enable = true;
        game-ark.enable = false;
        game-rust.enable = false;
        game-minecraft.enable = true;
        game-server-tools.enable = true;
        neko7-workload-profiles.enable = true;

        # Common host environment
        time.enable = true;
        locale.enable = true;
        ja-extra-locales.enable = true;
        us-xserver-keyboard.enable = true;
        fonts.enable = true;
      };
    };

    local.users.tenzyu = {
      enable = true;
      accountModule.extraGroups = ["wheel"];
      homeModule = {
        home.stateVersion = "26.11";
        local.user.email = "tenzyu.on@gmail.com";
      };

      features = {
        # The production role is deployed independently of the host generation.
        splitcast-production.enable = false;
        splitcast-production-profile.enable = true;
        zsh.enable = true;
        common.enable = true;
        packages-common.enable = true;
        xclip.enable = true;
        btop.enable = true;
        fastfetch.enable = true;
        fzf.enable = true;
        git.enable = true;
        neovim.enable = true;
        starship.enable = true;
        tmux.enable = false;
        yazi.enable = true;
        zoxide.enable = true;

        catppuccin.enable = true;
        nix-access.enable = true;
        nh.enable = true;
        nix-tools.enable = true;
        git-tools.enable = true;
        herdr.enable = true;
        rtk.enable = true;
        opencode-direnv.enable = true;
        codex.enable = true;
        code-context-engine.enable = true;
        graphify.enable = true;
        headroom.enable = true;
        codex-headroom.enable = true;
        t3code-neko7.enable = true;
      };
    };
  };
}

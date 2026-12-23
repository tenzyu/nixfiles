{
  flake,
  lib,
  ...
}: let
  f = flake;
  hm = features: extra:
    ((f.debug.extendModules {
      modules = [
        {
          configurations.homeManager.audit.module = lib.mkMerge [
            {
              home = {
                username = "fixture";
                homeDirectory = "/fixture/home";
                stateVersion = "26.11";
              };
              local.features = lib.genAttrs features (_: {enable = true;});
            }
            extra
          ];
        }
      ];
    }).config.flake.homeConfigurations.audit).config;
  os = features: extra:
    ((f.debug.extendModules {
      modules = [
        {
          configurations.nixos.audit.module = lib.mkMerge [
            {
              system.stateVersion = "26.11";
              local.features = lib.genAttrs features (_: {enable = true;});
            }
            extra
          ];
        }
      ];
    }).config.flake.nixosConfigurations.audit).config;
  has = name: ps: lib.any (p: lib.getName p == name) ps;
  homeOn = hm ["packages-common" "fzf" "xclip" "ark" "discord" "obsidian" "prismlauncher" "nh" "parsec"] {
    local.context.flakePath = "/fixture/repo";
  };
  homeOff = hm [] {};
  common = hm ["packages-common"] {};
  onlyXclip = hm ["xclip"] {};
  nhNoPath = hm ["nh"] {};
  homePolicy = h: name:
    h.nixpkgs.config.allowUnfreePredicate {
      pname = name;
      version = "1";
    };
  offPkg = name: !(has name homeOff.home.packages);
  onPkg = name: has name homeOn.home.packages;
  sysOn = os ["desktop-performance" "iets" "sops-nix" "gnome-keyring" "llama-cpp-cuda"] {};
  sysOff = os [] {};
  sysOverride = os ["desktop-performance"] {
    powerManagement.cpuFreqGovernor = "powersave";
    zramSwap.algorithm = "zstd";
  };
  sysGcrOff = os ["gnome-keyring"] {services.gnome.gcr-ssh-agent.enable = false;};
  observations = {
    packagesCommon = {
      bat = has "bat" common.home.packages;
      fd = has "fd" common.home.packages;
      xclip = has "xclip" common.home.packages;
      standaloneXclip = has "xclip" onlyXclip.home.packages;
      off = offPkg "bat";
    };
    fzf = {
      on = homeOn.programs.fzf.enable;
      off = homeOff.programs.fzf.enable;
      common = homeOn.programs.fzf.defaultCommand == homeOn.programs.fzf.fileWidget.command;
      fileHidden = lib.hasInfix "--hidden" homeOn.programs.fzf.fileWidget.command;
      dirHidden = lib.hasInfix "--hidden" homeOn.programs.fzf.changeDirWidget.command;
      dirType = lib.hasInfix "--type=d" homeOn.programs.fzf.changeDirWidget.command;
      sharedSearch = homeOn.programs.fzf.changeDirWidget.command == homeOn.programs.fzf.defaultCommand + " --type=d";
    };
    xclip = {
      on = onPkg "xclip";
      off = offPkg "xclip";
    };
    ark = {
      on = onPkg "ark";
      off = offPkg "ark";
    };
    discord = {
      on = onPkg "discord";
      off = offPkg "discord";
      permit = homePolicy homeOn "discord";
      denied = !(homePolicy homeOff "discord");
      unrelated = !(homePolicy homeOn "unrelated-proprietary");
    };
    obsidian = {
      on = onPkg "obsidian";
      off = offPkg "obsidian";
      permit = homePolicy homeOn "obsidian";
      denied = !(homePolicy homeOff "obsidian");
    };
    prism = {
      on = onPkg "prismlauncher";
      off = offPkg "prismlauncher";
      permit = homePolicy homeOn "prismlauncher";
      denied = !(homePolicy homeOff "prismlauncher");
    };
    nh = {
      on = onPkg "nh";
      off = offPkg "nh";
      path = homeOn.home.sessionVariables.NH_OS_FLAKE;
      absent = !(nhNoPath.home.sessionVariables ? NH_OS_FLAKE);
    };
    parsec = {
      launcher = onPkg "parsec-xwayland";
      off = offPkg "parsec-xwayland";
      desktop = homeOn.xdg.desktopEntries ? parsec-xwayland;
      disabledDesktop = !(homeOff.xdg.desktopEntries ? parsec-xwayland);
      activation = homeOn.home.activation ? parsecConfig;
      permit = homePolicy homeOn "parsec-bin";
      denied = !(homePolicy homeOff "parsec-bin");
    };
    performance = {
      governor = sysOn.powerManagement.cpuFreqGovernor;
      overrideGovernor = sysOverride.powerManagement.cpuFreqGovernor;
      zram = sysOn.zramSwap.enable;
      off = sysOff.zramSwap.enable;
      algorithm = sysOn.zramSwap.algorithm;
      overrideAlgorithm = sysOverride.zramSwap.algorithm;
    };
    iets = {
      on = has "iets" sysOn.environment.systemPackages;
      off = has "iets" sysOff.environment.systemPackages;
      nixSame = sysOn.nix.package.drvPath == sysOff.nix.package.drvPath;
    };
    sops = {
      keyFile = sysOn.sops.age.keyFile;
      ssh = sysOn.sops.age.sshKeyPaths;
      gnupg = sysOn.sops.gnupg.sshKeyPaths;
      noSecrets = sysOn.sops.secrets == {};
    };
    keyring = {
      on = sysOn.services.gnome.gnome-keyring.enable;
      off = sysOff.services.gnome.gnome-keyring.enable;
      gcrOff = sysGcrOff.services.gnome.gcr-ssh-agent.enable;
    };
    cuda = {
      on = has "llama-cpp" sysOn.environment.systemPackages;
      off = has "llama-cpp" sysOff.environment.systemPackages;
      permit = sysOn.nixpkgs.config.allowUnfreePredicate {
        pname = "cuda_cudart";
        version = "1";
      };
      denied =
        !(sysOff.nixpkgs.config.allowUnfreePredicate {
          pname = "cuda_cudart";
          version = "1";
        });
      unrelated =
        !(sysOn.nixpkgs.config.allowUnfreePredicate {
          pname = "unrelated-proprietary";
          version = "1";
        });
    };
  };
  # The optional service is deliberately not started. Assert native
  # path propagation on a renamed standalone user and absence when disabled.
  renamed = hm ["opencode-neko7-service"] {
    home.username = lib.mkForce "renamed";
    home.homeDirectory = lib.mkForce "/fixture/renamed";
    xdg.stateHome = "/fixture/state";
  };
  opencode = renamed.systemd.user.services.opencode-neko7-persistent.Service;
in {
  packagesCommon = {
    expr = observations.packagesCommon;
    expected = {
      bat = true;
      fd = true;
      off = true;
      standaloneXclip = true;
      xclip = false;
    };
  };
  fzf = {
    expr = observations.fzf;
    expected = {
      common = true;
      dirHidden = true;
      dirType = true;
      fileHidden = true;
      off = false;
      on = true;
      sharedSearch = true;
    };
  };
  xclip = {
    expr = observations.xclip;
    expected = {
      off = true;
      on = true;
    };
  };
  ark = {
    expr = observations.ark;
    expected = {
      off = true;
      on = true;
    };
  };
  discord = {
    expr = observations.discord;
    expected = {
      denied = true;
      off = true;
      on = true;
      permit = true;
      unrelated = true;
    };
  };
  obsidian = {
    expr = observations.obsidian;
    expected = {
      denied = true;
      off = true;
      on = true;
      permit = true;
    };
  };
  prism = {
    expr = observations.prism;
    expected = {
      denied = true;
      off = true;
      on = true;
      permit = true;
    };
  };
  nh = {
    expr = observations.nh;
    expected = {
      absent = true;
      off = true;
      on = true;
      path = "/fixture/repo";
    };
  };
  parsec = {
    expr = observations.parsec;
    expected = {
      activation = false;
      denied = true;
      desktop = true;
      disabledDesktop = true;
      launcher = true;
      off = true;
      permit = true;
    };
  };
  performance = {
    expr = observations.performance;
    expected = {
      algorithm = "lz4";
      governor = "performance";
      off = false;
      overrideAlgorithm = "zstd";
      overrideGovernor = "powersave";
      zram = true;
    };
  };
  iets = {
    expr = observations.iets;
    expected = {
      nixSame = true;
      off = false;
      on = true;
    };
  };
  sops = {
    expr = observations.sops;
    expected = {
      gnupg = [];
      keyFile = "/var/lib/sops-nix/key.txt";
      noSecrets = true;
      ssh = [];
    };
  };
  keyring = {
    expr = observations.keyring;
    expected = {
      gcrOff = false;
      off = false;
      on = true;
    };
  };
  cuda = {
    expr = observations.cuda;
    expected = {
      denied = true;
      off = false;
      on = true;
      permit = true;
      unrelated = true;
    };
  };
  opencodePaths = {
    expr = {
      inherit (opencode) WorkingDirectory EnvironmentFile;
      nativePath = lib.hasPrefix "PATH=/fixture/state/nix/profile/bin:/run/current-system/sw/bin:/fixture/renamed/.nix-profile/bin:" (builtins.head opencode.Environment);
      loopback = lib.hasSuffix " serve --hostname 127.0.0.1 --port 4096" (builtins.head opencode.ExecStart);
      disabled = !(homeOff.systemd.user.services ? opencode-neko7-persistent);
    };
    expected = {
      WorkingDirectory = "/fixture/renamed/dev/tenzyudotcom";
      EnvironmentFile = "/fixture/renamed/dev/opencode-mission-20261102/server.env";
      nativePath = true;
      loopback = true;
      disabled = true;
    };
  };
}

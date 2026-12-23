{
  flake,
  lib,
  ...
}: let
  neko5 = flake.nixosConfigurations.neko5;
  neko7 = flake.nixosConfigurations.neko7;
  enabled = neko7.config;
  gameFixture = features:
    (neko7.extendModules {
      modules = [{local.features = features;}];
    }).config;
  lockDir = "/run/nixfiles-game-locks";
  lockSettings = host: host.systemd.tmpfiles.settings.nixfiles-game-locks or {};
  isInstalled = name: packages: lib.any (pkg: lib.getName pkg == name) packages;
  gameState = host: {
    inherit (host.local) gameOperations;
    lockPaths = lib.attrNames (lockSettings host);
    gamePackage = isInstalled "game" host.environment.systemPackages;
    containerUnit = host.systemd.services ? "container@neko7-mc";
  };
  parsecState = host: let
    home = host.home-manager.users.tenzyu;
  in {
    enabled = home.local.features.parsec.enable;
    actor = home.home.username;
    activationUser = host.systemd.services.home-manager-tenzyu.serviceConfig.User;
    homeDirectory = home.home.homeDirectory;
    configAfter = home.home.activation ? parsecConfig;
    mappingAfter = home.home.activation ? parsecTouchpadGpmap;
    launcher = isInstalled "parsec-xwayland" home.home.packages;
    desktopEntry = home.xdg.desktopEntries ? parsec-xwayland;
    userUnit = home.systemd.user.services ? parsec;
  };
in {
  testGamescopeLaunchersDelegateToNativeWrapper = {
    expr = let
      host =
        (neko5.extendModules {
          modules = [
            {
              local.features.gamescope.enable = lib.mkForce true;
              local.features.jay.enable = lib.mkForce false;
              local.users.tenzyu.features.jay.enable = lib.mkForce false;
            }
          ];
        }).config;
      packages = host.home-manager.users.tenzyu.home.packages;
      launcher = name: lib.findFirst (p: lib.getName p == name) (throw "Missing launcher") packages;
      raw = builtins.unsafeDiscardStringContext "${host.programs.gamescope.package}/bin";
    in {
      rawGameScope = lib.hasInfix raw (launcher "game-scope").text;
      rawSteamGaming = lib.hasInfix raw (launcher "steam-gaming").text;
      nativeCapability = host.security.wrappers.gamescope.capabilities;
      nativeRt = lib.elem "--rt" host.programs.gamescope.args;
      duplicateRt = lib.elem "--rt" host.programs.steam.gamescopeSession.args || lib.hasInfix " --rt " (launcher "steam-gaming").text;
    };
    expected = {
      rawGameScope = false;
      rawSteamGaming = false;
      nativeCapability = "cap_sys_nice+pie";
      nativeRt = true;
      duplicateRt = false;
    };
  };
  testObservabilityFollowsNativeListenerPorts = {
    expr = let
      changed =
        (neko7.extendModules {
          modules = [
            {
              services.prometheus = {
                port = lib.mkForce 19090;
                exporters = {
                  node.port = lib.mkForce 19100;
                  blackbox.port = lib.mkForce 19115;
                  nvidia-gpu.port = lib.mkForce 19835;
                };
              };
              virtualisation.incus.preseed.config."core.metrics_address" = lib.mkForce "127.0.0.1:18444";
            }
          ];
        }).config;
      observe = host: let
        job = name:
          lib.findFirst (j: j.job_name == name)
          (throw "Missing scrape job: ${name}")
          host.services.prometheus.scrapeConfigs;
        targets = name: lib.concatMap (s: s.targets) (job name).static_configs;
      in {
        self = targets "prometheus";
        node = targets "host";
        gpu = targets "gpu";
        incus = targets "incus";
        relay =
          (lib.findFirst (r: (r.target_label or "") == "__address__")
            (throw "Missing blackbox relay")
            (job "preview-gateway").relabel_configs).replacement;
        datasource = (builtins.head host.services.grafana.provision.datasources.settings.datasources).url;
        whitelist = host.services.grafana.settings.security.data_source_proxy_whitelist;
        preview = targets "preview-gateway";
      };
    in {
      baseline = observe enabled;
      mutated = observe changed;
    };
    expected = {
      baseline = {
        self = ["127.0.0.1:9090"];
        node = ["127.0.0.1:9100"];
        gpu = ["127.0.0.1:9835"];
        incus = ["127.0.0.1:8444"];
        relay = "127.0.0.1:9115";
        datasource = "http://127.0.0.1:9090";
        whitelist = ["127.0.0.1:9090"];
        preview = ["127.0.0.1:18080"];
      };
      mutated = {
        self = ["127.0.0.1:19090"];
        node = ["127.0.0.1:19100"];
        gpu = ["127.0.0.1:19835"];
        incus = ["127.0.0.1:18444"];
        relay = "127.0.0.1:19115";
        datasource = "http://127.0.0.1:19090";
        whitelist = ["127.0.0.1:19090"];
        preview = ["127.0.0.1:18080"];
      };
    };
  };

  testSshFirewallFollowsNativeOptions = {
    expr = let
      changed =
        (neko7.extendModules {
          modules = [
            {
              services.openssh.ports = lib.mkForce [2222 2223];
              services.tailscale.interfaceName = lib.mkForce "tailnet-fixture";
            }
          ];
        }).config;
      ports = host: iface: lib.attrByPath ["networking" "firewall" "interfaces" iface "allowedTCPPorts"] [] host;
    in {
      default = lib.elem 22 (ports enabled "tailscale0");
      overridden = lib.intersectLists changed.services.openssh.ports (ports changed "tailnet-fixture");
      unrelatedPreserved =
        lib.subtractLists enabled.services.openssh.ports (ports enabled "tailscale0")
        == lib.subtractLists changed.services.openssh.ports (ports changed "tailnet-fixture");
      stalePort = lib.elem 22 (ports changed "tailscale0");
      globalOpen = changed.services.openssh.openFirewall;
      globalPorts = lib.any (port: lib.elem port changed.networking.firewall.allowedTCPPorts) changed.services.openssh.ports;
    };
    expected = {
      default = true;
      overridden = [2222 2223];
      unrelatedPreserved = true;
      stalePort = false;
      globalOpen = false;
      globalPorts = false;
    };
  };

  testWaybarHotplugFollowsEffectiveHomeFeature = {
    expr = let
      observe = hardware: seed: effective: let
        host =
          (neko5.extendModules {
            modules = [
              {
                local.features.neko5-hardware.enable = lib.mkForce hardware;
                local.users.tenzyu.features.waybar.enable = lib.mkForce seed;
                home-manager.users.tenzyu.local.features.waybar.enable = lib.mkForce effective;
              }
            ];
          }).config;
        home = host.home-manager.users.tenzyu;
      in {
        inherit (home.programs.waybar) enable;
        unstable = home.programs.waybar.package.drvPath == neko5.pkgs.unstable.waybar.drvPath;
      };
    in {
      effectiveEnabled = observe true false true;
      effectiveDisabled = observe true true false;
      otherHardware = observe false true true;
    };
    expected = {
      effectiveEnabled = {
        enable = true;
        unstable = true;
      };
      effectiveDisabled = {
        enable = false;
        unstable = false;
      };
      otherHardware = {
        enable = true;
        unstable = false;
      };
    };
  };

  testMinecraftNativeOperationIdentity = {
    expr = let
      policy = enabled.local.gameOperations.minecraft;
      guest = enabled.containers.${policy.containerName}.config;
      unit = guest.systemd.services.${lib.removeSuffix ".service" policy.guestUnit}.serviceConfig;
    in {
      inherit (enabled.local) gameOperations;
      rules = lockSettings enabled;
      container = enabled.systemd.services ? ${lib.removeSuffix ".service" policy.containerUnit};
      guestUid = guest.users.users.${unit.User}.uid;
      guestGid = guest.users.groups.${unit.Group}.gid;
      hostUid = enabled.users.users.${policy.archiveUser}.uid;
      hostGid = enabled.users.groups.${policy.archiveUser}.gid;
      guestHasLockSettings = lockSettings guest != {};
      guestMounts = builtins.attrNames enabled.containers.${policy.containerName}.bindMounts;
    };
    expected = {
      gameOperations = {
        ark = null;
        rust = null;
        minecraft = {
          lockPath = "${lockDir}/minecraft.lock";
          containerName = "neko7-mc";
          containerUnit = "container@neko7-mc.service";
          guestUnit = "minecraft-server-survival.service";
          archiveUser = "game-minecraft";
          archiveUid = 27009;
          archiveGid = 27009;
          sourceDir = "/srv/minecraft/survival";
          backupsDir = "/srv/minecraft/backups";
        };
      };
      rules = let
        entry = type: mode: {
          inherit type mode;
          user = "root";
          group = "wheel";
          age = "-";
          argument = "";
        };
      in {
        "${lockDir}".d = entry "d" "0750";
        "${lockDir}/minecraft.lock".f = entry "f" "0440";
      };
      container = true;
      guestUid = 27009;
      guestGid = 27009;
      hostUid = 27009;
      hostGid = 27009;
      guestHasLockSettings = false;
      guestMounts = ["/srv/minecraft" "/var/lib/game-containers/minecraft" "/var/lib/tailscale"];
    };
  };

  testGameLockIdentitySeparatesGames = {
    expr = let
      allGames = gameFixture {
        game-ark.enable = lib.mkForce true;
        game-rust.enable = lib.mkForce true;
      };
    in {
      allLockPaths = lib.attrNames (lockSettings allGames);
    };
    expected = {
      allLockPaths = [lockDir "${lockDir}/ark.lock" "${lockDir}/minecraft.lock" "${lockDir}/rust.lock"];
    };
  };

  testGamePolicyOnlyFollowsEffectiveFeatures = {
    expr = {
      toolsOnly = gameState (gameFixture {game-minecraft.enable = lib.mkForce false;});
      containerOnly = gameState (gameFixture {game-server-tools.enable = lib.mkForce false;});
    };
    expected = let
      disabled = {
        gameOperations = {
          ark = null;
          minecraft = null;
          rust = null;
        };
        lockPaths = [];
      };
    in {
      toolsOnly =
        disabled
        // {
          gamePackage = true;
          containerUnit = false;
        };
      containerOnly =
        disabled
        // {
          gamePackage = false;
          containerUnit = true;
        };
    };
  };

  testGamePolicyResistsOverrideAndRejectsArchiveWheelMembership = {
    expr = let
      extend = module: (neko7.extendModules {modules = [module];}).config;
      replaced = extend {local.gameOperations.minecraft.lockPath = lib.mkForce "/tmp/untrusted.lock";};
      wheelMember = extra:
        lib.any
        (entry: !entry.assertion && lib.hasPrefix "The minecraft archive account" entry.message)
        (extend extra).assertions;
    in {
      override = (builtins.tryEval replaced.local.gameOperations.minecraft.lockPath).success;
      explicitUserMembership = wheelMember {users.users.game-minecraft.extraGroups = ["wheel"];};
      wheelGroupMembership = wheelMember {users.groups.wheel.members = ["game-minecraft"];};
    };
    expected = {
      override = false;
      explicitUserMembership = true;
      wheelGroupMembership = true;
    };
  };

  # A home-only capability must not create a system feature that can
  # authorize its unfree package independently of the user's selection.
  testHomeOnlyPackageAdmission = {
    expr = let
      disabled =
        (neko5.extendModules {
          modules = [{local.users.tenzyu.features.discord.enable = lib.mkForce false;}];
        }).config;
      systemOnly =
        (neko5.extendModules {
          modules = [
            {
              local.users.tenzyu.features.discord.enable = lib.mkForce false;
              local.features.discord.enable = true;
            }
          ];
        }).config;
      observe = host: {
        enabled = host.home-manager.users.tenzyu.local.features.discord.enable;
        admitted = host.nixpkgs.config.allowUnfreePredicate {pname = "discord";};
        installed = isInstalled "discord" host.home-manager.users.tenzyu.home.packages;
      };
    in {
      registeredSystem = neko5.options.local.features ? discord;
      enabled = observe neko5.config;
      disabled = observe disabled;
      systemOnlyAccepted = (builtins.tryEval (builtins.deepSeq systemOnly.local.features true)).success;
    };
    expected = {
      registeredSystem = false;
      enabled = {
        enabled = true;
        admitted = true;
        installed = true;
      };
      disabled = {
        enabled = false;
        admitted = false;
        installed = false;
      };
      systemOnlyAccepted = false;
    };
  };

  testParsecLauncherFollowsEmbeddedHomeManagerSelection = {
    expr = let
      enabledHost =
        (neko5.extendModules {
          modules = [{local.users.tenzyu.features.parsec.enable = lib.mkForce true;}];
        }).config;
      disabled =
        (neko5.extendModules {
          modules = [
            {
              local.users.tenzyu.features.parsec.enable = lib.mkForce false;
              home-manager.users.tenzyu.local.features.parsec.enable = lib.mkDefault true;
            }
          ];
        }).config;
    in {
      enabled = parsecState enabledHost;
      disabled = parsecState disabled;
    };
    expected = let
      common = {
        actor = "tenzyu";
        activationUser = "tenzyu";
        homeDirectory = "/home/tenzyu";
        userUnit = false;
      };
    in {
      enabled =
        common
        // {
          enabled = true;
          configAfter = false;
          mappingAfter = false;
          launcher = true;
          desktopEntry = true;
        };
      disabled =
        common
        // {
          enabled = false;
          configAfter = false;
          mappingAfter = false;
          launcher = false;
          desktopEntry = false;
        };
    };
  };
}

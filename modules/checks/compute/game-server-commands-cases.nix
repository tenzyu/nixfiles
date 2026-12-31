{lib, ...}: {
  perSystem = {config, ...}: let
    computeFixture = config.hostFixtures.compute;
  in {
    frameworkSuites.native-policy = let
      enabled = computeFixture.host.config;
      gameFixture = features:
        (computeFixture.host.extendModules {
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
    in {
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
          extend = module: (computeFixture.host.extendModules {modules = [module];}).config;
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
    };
  };
}

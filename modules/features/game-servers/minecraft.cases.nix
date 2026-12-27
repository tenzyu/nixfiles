{lib, ...}: {
  perSystem = {computeFixture, ...}: {
    frameworkSuites.configurations = {
      testMinecraftCanonicalDataAndProtection = {
        expr = let
          host = computeFixture.host.config;
          guest = host.containers.neko7-mc.config;
        in {
          data = guest.services.minecraft-servers.dataDir;
          protectHome = guest.systemd.services.minecraft-server-survival.serviceConfig.ProtectHome;
        };
        expected = {
          data = "/srv/minecraft";
          protectHome = true;
        };
      };

      testGameServerCapabilitiesAreIndependentlySelected = {
        expr = let
          host = computeFixture.host.config;
        in {
          ark = host.local.features.game-ark.enable;
          rust = host.local.features.game-rust.enable;
          minecraft = host.local.features.game-minecraft.enable;
          tools = host.local.features.game-server-tools.enable;
          containerNames = lib.attrNames host.containers;
          minecraftAutoStart = host.containers.neko7-mc.autoStart;
          natEnabled = host.networking.nat.enable;
          externalInterface = host.networking.nat.externalInterface;
          minecraftVethPresent = lib.elem "ve-neko7-mc" host.networking.nat.internalInterfaces;
          disabledVethsAbsent = lib.all (name: !(lib.elem name host.networking.nat.internalInterfaces)) [
            "ve-neko7-ark"
            "ve-neko7-rust"
          ];
        };
        expected = {
          ark = false;
          rust = false;
          minecraft = true;
          tools = true;
          containerNames = ["neko7-mc"];
          minecraftAutoStart = true;
          natEnabled = true;
          externalInterface = "ens18";
          minecraftVethPresent = true;
          disabledVethsAbsent = true;
        };
      };
    };
  };
}

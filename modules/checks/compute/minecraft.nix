{
  config,
  inputs,
  lib,
  ...
}: let
  computeIdentity = config.local.compute.identity;
  computeNetwork = config.local.compute.network;
in {
  perSystem = {config, ...}: let
    computeFixture = config.hostFixtures.compute;
  in {
    frameworkSuites.configurations = {
      testMinecraftReleaseFollowsSelectedProducer = let
        host = toplevel: {
          config.containers.neko7-mc.config.system.build.toplevel = toplevel;
        };
        packages = computeProducer: let
          feature = import ../../features/game-servers/minecraft.nix {
            config.local.compute = {
              identity = computeIdentity;
              network = computeNetwork;
              host = computeProducer;
            };
            inherit inputs;
            self.nixosConfigurations = {
              neko7 = host "incumbent-guest";
              alternate = host "alternate-guest";
            };
          };
        in
          (feature.perSystem {
            inherit lib;
            system = "x86_64-linux";
          }).packages;
      in {
        expr = {
          incumbent = packages "neko7";
          alternate = packages "alternate";
        };
        expected = {
          incumbent.neko7-minecraft-system = "incumbent-guest";
          alternate.neko7-minecraft-system = "alternate-guest";
        };
      };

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

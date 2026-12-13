{self, lib, ...}: {
  perSystem = {system, ...}: lib.mkIf (system == "x86_64-linux") {
    packages.neko5-gamescope = (self.nixosConfigurations.neko5.extendModules {
      modules = [self.lib.neko5GamescopeModule];
    }).config.system.build.toplevel;
    packages.neko5-iwd = (self.nixosConfigurations.neko5.extendModules {
      modules = [self.lib.neko5IwdModule];
    }).config.system.build.toplevel;
    packages.neko5-jay-native = (self.nixosConfigurations.neko5.extendModules {
      modules = [self.lib.neko5JayNativeModule];
    }).config.system.build.toplevel;
    packages.neko5-no-gvfs = (self.nixosConfigurations.neko5.extendModules {
      modules = [self.lib.neko5NoGvfsModule];
    }).config.system.build.toplevel;
  };

  flake.lib.neko5GamescopeModule = {lib, ...}: {
    local.features.jay.enable = lib.mkForce false;
    local.users.tenzyu.features.jay.enable = lib.mkForce false;
    local.features.gamescope.enable = true;
    home-manager.users.tenzyu.local.osuLazer.disableIntelCcs = lib.mkForce false;
  };

  # Independent trial outputs; normal neko5 and Gamescope remain unchanged.
  flake.lib.neko5IwdModule = {lib, pkgs, ...}: {
    local.features.networkmanager.enable = lib.mkForce false;
    local.users.tenzyu.features.networkmanager-access.enable = lib.mkForce false;
    networking = {
      useDHCP = true;
      wireless.iwd = {
        enable = true;
        settings = {
          General.EnableNetworkConfiguration = true;
          Network = {
            EnableIPv6 = true;
            NameResolvingService = "resolvconf";
            RoutePriorityOffset = 300;
          };
        };
      };
      # iwd owns wireless IP configuration. dhcpcd is restricted to Ethernet.
      dhcpcd.allowInterfaces = ["en*" "eth*"];
      nameservers = self.nixosConfigurations.neko5.config.networking.nameservers;
    };
    home-manager.users.tenzyu = {
      home.packages = [pkgs.iwmenu];
      programs.zsh.shellAliases.wifi = lib.mkForce "iwctl";
      local.jay.applicationShortcuts.logo-n = [(lib.getExe pkgs.iwmenu) "-l" "rofi"];
    };
  };

  # Manual lock first; automatic native idle locking is opt-in after PAM acceptance.
  flake.lib.neko5JayNativeModule = {...}: {
    security.pam.services.swaylock = {};
    home-manager.users.tenzyu.local.jay.nativeControls = true;
  };

  flake.lib.neko5NoGvfsModule = {...}: {
    services.gvfs.enable = false;
  };
}

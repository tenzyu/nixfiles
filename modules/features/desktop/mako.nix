{
  lib,
  self,
  ...
}: {
  flake.modules.homeManager.mako = {
    config,
    lib,
    pkgs,
    ...
  }: let
    managedMako = pkgs.mako.overrideAttrs (old: {
      postInstall =
        (old.postInstall or "")
        + ''
          provider="$out/share/dbus-1/services/org.freedesktop.Notifications.service"
          mv "$out/share/dbus-1/services/fr.emersion.mako.service" "$provider"
          printf '%s\n' 'SystemdService=mako.service' >> "$provider"
        '';
    });
  in {
    config = lib.mkIf config.local.features.mako.enable {
      # HM services.mako ordinarily installs the package twice: once through
      # home.packages (user profile) and again through dbus.packages
      # (~/.local/share). Keep exactly one activatable service description.
      # package=null retains HM's Mako settings, but skips both installations.
      home.packages = [managedMako];
      services.mako = {
        enable = true;
        package = null;
        settings =
          {
            anchor = "top-right";
            layer = "top";
            font = "FiraCode Nerd Font 11";
            width = 360;
            height = 120;
            margin = "12";
            padding = "8";
            border-size = 1;
            border-radius = 8;
            max-icon-size = 32;
            icons = true;
            markup = true;
            default-timeout = 5000;
            ignore-timeout = false;

            background-color = "#1e1e2eee";
            text-color = "#cdd6f4ff";
            border-color = "#89b4faff";
            progress-color = "over #313244ff";

            "mode=hyprland-gamemode" = {
              invisible = 1;
            };
            "mode=hyprland-gaming-cli" = {
              invisible = 1;
            };

            "urgency=low" = {
              default-timeout = 3000;
            };

            "urgency=critical" = {
              default-timeout = 0;
              border-color = "#f38ba8ff";
            };
          }
          // lib.optionalAttrs config.local.features.jay.enable {
            "app-name=Jay" = {
              height = 360;
            };
          };
      };
    };
  };

  perSystem = {desktopFixture, ...}: let
    inherit (desktopFixture) host user;
  in {
    frameworkSuites.configurations = {
      testMakoOwnsSingleBusProvider = {
        expr = let
          home = desktopFixture.hm;
          makoPackages =
            builtins.filter
            (package: (package.pname or "") == "mako")
            home.home.packages;
        in {
          enabled = home.services.mako.enable;
          noDuplicateHmDbusInstallation =
            home.services.mako.package
            == null
            && lib.all
            (package: (package.pname or "") != "mako")
            home.dbus.packages;
          oneUserProfilePackage = builtins.length makoPackages == 1;
          gamemodeMode = home.services.mako.settings."mode=hyprland-gamemode".invisible == 1;
          gamingCliMode = home.services.mako.settings."mode=hyprland-gaming-cli".invisible == 1;
          otherHostsUnselected =
            lib.all
            (name:
              !(self.nixosConfigurations.${name}.config.home-manager.users.${user}.services.mako.enable or false))
            (lib.attrNames (removeAttrs self.nixosConfigurations [host.config.networking.hostName]));
        };
        expected = {
          enabled = true;
          noDuplicateHmDbusInstallation = true;
          oneUserProfilePackage = true;
          gamemodeMode = true;
          gamingCliMode = true;
          otherHostsUnselected = true;
        };
      };
    };
  };
}

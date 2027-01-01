{lib, ...}: {
  perSystem = {config, ...}: let
    desktopFixture = config.hostFixtures.desktop;
    homeWith = config.frameworkTesting.homeWith;
    inherit (desktopFixture) host user;
  in {
    frameworkSuites.configurations = {
      testWaybarDoesNotAdvertiseDisabledProviders = {
        expr = let
          profile =
            homeWith host user {local.features.waybar.enable = lib.mkForce true;};
          files = profile.xdg.configFile;
          barStyle = files."waybar/style.css".text;
          logoutStyle = files."wlogout/style.css".text;
          bar = builtins.head (builtins.fromJSON files."waybar/config".text);
        in {
          workspaces = bar.modules-left;
          hasWorkspaceConfig = bar ? "hyprland/workspaces";
          hasLock = lib.elem "custom/lock" bar.modules-right;
          hasPower = lib.elem "custom/power" bar.modules-right;
          backlight = bar.backlight.device;
          managesConfig = files."waybar/config".enable;
          importsPalette = lib.hasPrefix "@import " barStyle && lib.hasInfix "/mocha.css\";\n@define-color accent @mauve;" barStyle;
          separatePalette = files ? "waybar/catppuccin.css";
          logoutTheme = lib.hasInfix "/themes/mocha/mauve.css" logoutStyle;
          shutdownIcon = lib.hasInfix "/icons/wlogout/mocha/mauve/shutdown.svg" logoutStyle;
          managesStyle = files."waybar/style.css".enable;
        };
        expected = {
          workspaces = [];
          hasWorkspaceConfig = false;
          hasLock = false;
          hasPower = true;
          backlight = "intel_backlight";
          managesConfig = false;
          importsPalette = true;
          separatePalette = false;
          logoutTheme = true;
          shutdownIcon = true;
          managesStyle = false;
        };
      };
    };
  };
}

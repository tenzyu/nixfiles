{
  flake.modules.user.iwd = {
    config,
    helpers,
    lib,
    pkgs,
    ...
  }: let
    iwmenu = pkgs.writeShellScriptBin "iwmenu" ''
      export PATH=${config.local.rofi.package}/bin''${PATH:+:"$PATH"}
      exec ${lib.getExe pkgs.iwmenu} "$@"
    '';
  in {
    config = lib.mkIf (config.local.features.iwd.enable && helpers.featureEnabled "jay" config.local.features && helpers.featureEnabled "rofi" config.local.features) {
      home.packages = [iwmenu];
      local.jay.applicationShortcuts.logo-n = [(lib.getExe iwmenu) "-l" "rofi"];
    };
  };
}

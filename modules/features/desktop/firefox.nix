{
  flake.modules.homeManager.firefox = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.firefox.enable {
      # HM otherwise keeps the legacy directory with only an empty .keep file.
      # Retain the host directory if Firefox or Thunderbird requests real hosts.
      home.file.".mozilla/native-messaging-hosts".enable =
        lib.mkIf (
          config.programs.firefox.nativeMessagingHosts
          == []
          && config.mozilla.thunderbirdNativeMessagingHosts == []
        )
        false;

      xdg.mimeApps = {
        enable = lib.mkDefault true;
        defaultApplications = lib.genAttrs [
          "application/xhtml+xml"
          "text/html"
          "x-scheme-handler/http"
          "x-scheme-handler/https"
        ] (_: lib.mkDefault ["firefox.desktop"]);
      };

      programs.firefox = {
        enable = true;
        configPath = "${config.xdg.configHome}/mozilla/firefox";
        profiles.default = {
          extensions.force = true;
          settings = {
            "accessibility.force_disabled" = 1;
            "browser.pocket.enabled" = false;
            "browser.sessionstore.idleDelay" = 60000;
            "browser.sessionstore.interval" = 60000;
            "browser.tabs.unloadOnLowMemory" = true;
            "extensions.pocket.enabled" = false;
          };
        };
      };
    };
  };

  flake.modules.nixos._home-state = {
    config,
    helpers,
    ...
  }: {
    preservation.preserveAt.firefox = {
      persistentStoragePath = "/persist";
      users = helpers.mapUsersWithFeature "firefox" config (_: _: {
        directories = [".config/mozilla/firefox"];
      });
    };
  };
}

{self, ...}: {
  flake.modules.user.firefox = {
    config,
    helpers,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.local.firefox;
    directory = "mozilla/firefox";
    color = config.local.catppuccin.firefox.profiles.default;
    themed = helpers.subfeatureEnabled "catppuccin" ["firefox" "profiles" "default"] config;
    themes = builtins.fromJSON (builtins.readFile "${(self.lib.catppuccinSources pkgs).firefox}/themes.json");
    preferences =
      lib.optionalAttrs themed {"extensions.webextensions.ExtensionStorageIDB.enabled" = false;}
      // cfg.settings;
    prefs = pkgs.writeText "firefox-prefs.js" (lib.concatStrings (lib.mapAttrsToList (name: value: ''
        pref(${builtins.toJSON name}, ${builtins.toJSON value});
      '')
      preferences));
    theme = pkgs.writeText "firefox-color.json" (builtins.toJSON {
      firstRunDone = true;
      theme = themes.${color.flavor}.${color.accent};
    });
    firefoxColor = pkgs.fetchurl {
      url = "https://addons.mozilla.org/firefox/downloads/file/3643624/firefox_color-2.1.7.xpi";
      hash = "sha256-t/sHtniPcjPdYiPngOGJtMe5VsJcQEk8KNcCBJMkkpI=";
    };
    browser = cfg.package.override (old: {
      cfg = old.cfg or {};
      appDataDir = null;
      extraPrefsFiles = (old.extraPrefsFiles or []) ++ [prefs];
      extraPolicies = lib.recursiveUpdate (lib.optionalAttrs themed {
        ExtensionSettings."FirefoxColor@mozilla.com" = {
          installation_mode = "normal_installed";
          install_url = "file://${firefoxColor}";
        };
      }) ((old.extraPolicies or {}) // cfg.policies);
      nativeMessagingHosts = (old.nativeMessagingHosts or []) ++ cfg.nativeMessagingHosts;
    });
    launcher = pkgs.writeShellScript "firefox" ''
      exec ${pkgs.python3}/bin/python3 -I ${./_firefox/launch.py} \
        ${lib.getExe browser} ${lib.escapeShellArg (lib.optionalString themed (toString theme))} "$@"
    '';
    package = pkgs.symlinkJoin {
      inherit (browser) name meta;
      paths = [browser];
      postBuild = ''
        ln -sfn ${launcher} "$out/bin/firefox"
        desktop=share/applications/firefox.desktop
        rm "$out/$desktop"
        substitute "${browser}/$desktop" "$out/$desktop" \
          --replace-fail 'Exec=firefox ' "Exec=$out/bin/firefox "
      '';
    };
  in {
    options.local.firefox = {
      package = lib.mkPackageOption pkgs "firefox" {};
      configPath = lib.mkOption {
        type = lib.types.str;
        readOnly = true;
        default = "${config.xdg.configHome}/${directory}";
        description = "Legacy Firefox application data directory.";
      };
      policies = lib.mkOption {
        type = (pkgs.formats.json {}).type;
        default = {};
        description = "Firefox enterprise policies.";
      };
      settings = lib.mkOption {
        type = lib.types.attrsOf (lib.types.oneOf [lib.types.bool lib.types.int lib.types.str]);
        default = {};
        description = "Firefox preferences applied at startup.";
      };
      nativeMessagingHosts = lib.mkOption {
        type = lib.types.listOf lib.types.package;
        default = [];
        description = "Packages providing Firefox native messaging hosts.";
      };
    };

    config = lib.mkIf config.local.features.firefox.enable {
      home.packages = [package];

      xdg.mimeApps = {
        enable = lib.mkDefault true;
        defaultApplications = lib.genAttrs [
          "application/xhtml+xml"
          "text/html"
          "x-scheme-handler/http"
          "x-scheme-handler/https"
        ] (_: lib.mkDefault ["firefox.desktop"]);
      };

      local.firefox.settings = {
        "accessibility.force_disabled" = 1;
        "browser.pocket.enabled" = false;
        "browser.sessionstore.idleDelay" = 60000;
        "browser.sessionstore.interval" = 60000;
        "browser.tabs.unloadOnLowMemory" = true;
        "extensions.pocket.enabled" = false;
      };
    };
  };

  perSystem = {
    config,
    lib,
    pkgs,
    ...
  }: let
    inherit (config.frameworkTesting.adapterFixture) profileWith;
    selected = settings: let
      profile = profileWith {
        local.features.firefox.enable = true;
        local.features.catppuccin.enable = settings.themed;
        local.firefox = settings.options;
      };
    in
      assert !(profile.xdg.configFile ? "mozilla/firefox/profiles.ini");
        lib.findSingle (pkg: lib.getName pkg == "firefox") (throw "Missing Firefox") (throw "Duplicate Firefox") profile.home.packages;
    plain = selected {
      themed = false;
      options = {};
    };
    # Replace only the final browser process. Keep the real Nixpkgs policy,
    # native messaging and preference generation in the launch fixture.
    probe = pkgs.firefox.overrideAttrs (old: {
      buildCommand =
        old.buildCommand
        + ''
          rm "$out/bin/firefox"
          cp ${./_firefox/probe.sh} "$out/bin/firefox"
          chmod +x "$out/bin/firefox"
          patchShebangs "$out/bin/firefox"
        '';
    });
    custom = selected {
      themed = true;
      options = {
        package = probe;
        settings."fixture.string" = "a $HOME string";
        policies.DisableTelemetry = true;
        nativeMessagingHosts = [(pkgs.writeTextDir "lib/mozilla/native-messaging-hosts/fixture.json" "{}")];
      };
    };
  in {
    checks.firefox = pkgs.runCommand "firefox-configured" {nativeBuildInputs = [pkgs.jq pkgs.unzip];} ''
      export HOME="$TMPDIR/foreign home"
      mkdir -p "$HOME"
      unset XDG_CONFIG_HOME XDG_STATE_HOME
      grep -F 'pref("browser.sessionstore.interval", 60000);' ${plain}/lib/firefox/mozilla.cfg
      if grep -F 'extensions.webextensions.ExtensionStorageIDB.enabled' ${plain}/lib/firefox/mozilla.cfg; then exit 1; fi
      grep -F 'pref("fixture.string", "a $HOME string");' ${custom}/lib/firefox/mozilla.cfg
      grep -F 'pref("extensions.webextensions.ExtensionStorageIDB.enabled", false);' ${custom}/lib/firefox/mozilla.cfg
      grep -F '"DisableTelemetry"' ${custom}/lib/firefox/distribution/policies.json
      jq -e '.policies.ExtensionSettings."FirefoxColor@mozilla.com" == null' ${plain}/lib/firefox/distribution/policies.json
      url=$(jq -er '.policies.ExtensionSettings."FirefoxColor@mozilla.com" | select(.installation_mode == "normal_installed") | .install_url' ${custom}/lib/firefox/distribution/policies.json)
      unzip -p "''${url#file://}" manifest.json | jq -e '.applications.gecko.id == "FirefoxColor@mozilla.com" and (.permissions | index("theme") != null)'
      test -f ${custom}/lib/mozilla/native-messaging-hosts/fixture.json
      desktop=${custom}/share/applications/firefox.desktop
      test "$(grep -c '^Exec=' "$desktop")" -eq "$(grep -c '^Exec=${custom}/bin/firefox ' "$desktop")"
      grep -F 'Exec=${custom}/bin/firefox ' "$desktop"
      bash ${./_firefox/test.sh} ${custom}/bin/firefox
      touch "$out"
    '';
  };

  flake.modules.nixos._home-state = {
    config,
    helpers,
    ...
  }: {
    preservation.preserveAt.firefox = {
      persistentStoragePath = "/persist";
      users = helpers.mapUsersWithFeature "firefox" config (_: _: {
        directories = [".config/mozilla/firefox" ".local/state/nixfiles-firefox"];
      });
    };
  };
}

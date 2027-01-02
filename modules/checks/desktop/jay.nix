{
  perSystem = {
    config,
    lib,
    pkgs,
    system,
    ...
  }: let
    desktopFixture = config.hostFixtures.desktop;
    homeWith = config.frameworkTesting.homeWith;
    inherit (desktopFixture) host user hm package;
    actions = lib.fileset.toSource {
      root = ../../features/jay;
      fileset = lib.fileset.unions [../../features/jay/test-actions.py ../../features/jay/cclip-picker.sh ../../features/jay/jay-screenshot.sh ../../features/jay/jay-native-screenshot.sh ../../features/jay/rofi-actions.sh];
    };
    primary = host.config;
    capture = hm.local.features.cclip.enable or false;
    picker = capture && (hm.local.features.rofi.enable or false);
    launcher = home: home.local.jay.package;
    toml = home: builtins.unsafeDiscardStringContext (launcher home).configToml;
    parse = home: builtins.fromTOML (toml home);
    withHome = homeWith host user;
    idleHome = withHome {local.jay.idleLockMinutes = 10;};
  in {
    cacheInputs = lib.optionalAttrs (system == "x86_64-linux" && primary.local.features.jay.enable) {
      jay = primary.local.jay.package;
    };
    hostContractsByHost.neko5 = lib.optionalAttrs (system == "x86_64-linux") {
      jay-session = import ../../features/jay/_session.nix {
        inherit lib capture package;
        daily = parse hm;
        inherit (hm.local.jay) applicationShortcuts;
        prefix = hm.local.app2unit.scope.argv;
        idle = parse idleHome;
        unscoped = parse (withHome {local.features.app2unit.enable = lib.mkForce false;});
      };
    };
    patchedChecks = lib.optionalAttrs (system == "x86_64-linux") {
      application-scope-artifacts = pkgs.runCommand "application-scope-artifacts" {} ''
        ${lib.optionalString picker "test -x ${package "cclip-picker"}/bin/cclip-picker"}
        test -x ${package "jay-rofi-actions"}/bin/jay-rofi-actions
        test -x ${package "app2unit"}/bin/app2unit
        test -x ${package "app-cpu-weight"}/bin/app-cpu-weight
        bash ${../../features/jay/test-app-cpu-weight.sh} ${../../features/jay/app-cpu-weight.sh}
        touch "$out"
      '';
      jay-package = let
        engine = lib.getExe primary.local.jay.package;
        probe = pkgs.writeShellScriptBin "jay" ''
          printf '%s\0' "$@" "$HOME" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_SESSION_TYPE" "$NIXFILES_JAY_CONFIG_DIR"
        '';
        fixture =
          (host.extendModules {
            modules = [{local.jay.package = probe;}];
          }).config.local.profiles.${
            user
          }.local.jay.package;
      in
        pkgs.runCommand "jay-package" {nativeBuildInputs = [pkgs.python3];} ''
          ${engine} version
          python3 ${../../features/jay/test-launcher.py} \
            ${engine} ${lib.getExe (package "start-jay")} ${hm.local.jay.package.configDir} \
            ${lib.getExe fixture} ${fixture.configDir}
          touch "$out"
        '';
    };
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      jay-actions =
        pkgs.runCommand "jay-actions" {
          nativeBuildInputs = [pkgs.python3 pkgs.bash pkgs.coreutils pkgs.util-linux];
        } ''
          python3 ${actions}/test-actions.py
          touch "$out"
        '';

      jay-composition = let
        renderWith = definitions: toml (withHome {local.jay = definitions;});
        rejects = definitions: !(builtins.tryEval (builtins.deepSeq (renderWith definitions) true)).success;
        changed =
          (host.extendModules {
            modules = [
              ({pkgs, ...}: {
                local.jay.package = pkgs.jay.overrideAttrs (_: {name = "jay-selection-fixture";});
              })
            ];
          }).config;
        selected = changed.local.jay.package;
        changedHome = changed.local.profiles.${user};
        renamed =
          parse
          (host.extendModules {
            modules = [{networking.hostName = lib.mkForce "jay-identity-fixture";}];
          }).config.local.profiles.${
            user
          };
        outputIdentity =
          renamed.actions.share-output-create.name
          == "jay-identity-fixture-share"
          && renamed.actions.share-output-remove.name == renamed.actions.share-output-create.name
          && (lib.last renamed.outputs).match.connector == "VO-" + renamed.actions.share-output-create.name;
        withoutApps = withHome {
          local.features = lib.genAttrs ["alacritty" "rofi" "mako"] (_: {enable = lib.mkForce false;});
        };
        withoutTerminal = parse (withHome {local.features.alacritty.enable = lib.mkForce false;});
        remaining = (parse withoutApps).shortcuts;
        optionalApps =
          lib.all (key: !(remaining ? ${key})) ["logo-Return" "logo-r" "logo-space" "logo-v" "logo-n" "logo-shift-space"]
          && remaining.logo-shift-r == "reload-config-toml"
          && withoutTerminal.shortcuts.logo-shift-r == "reload-config-toml"
          && !(lib.elem "-terminal" withoutTerminal.shortcuts.logo-r.exec)
          && lib.length remaining.logo-semicolon + 1 == lib.length beforeKeys.logo-semicolon
          && !lib.any (p: lib.elem (lib.getName p) ["alacritty" "rofi" "mako" "jay-rofi-actions" "app-cpu-weight" "cclip-picker"])
          withoutApps.home.packages;
        perUser =
          (package "start-jay").drvPath == (launcher hm).drvPath
          && (launcher idleHome).drvPath != (launcher hm).drvPath
          && (launcher idleHome).configDir != (launcher hm).configDir
          && !(hm.xdg.configFile ? "jay/config.toml");
        beforeKeys = (parse hm).shortcuts;
        afterKeys = (parse changedHome).shortcuts;
        findPackage = name: ps:
          lib.findFirst (p: lib.getName p == name)
          (throw "Missing package in Jay authority fixture: ${name}")
          ps;
        differs = name: old: new: (findPackage name old).drvPath != (findPackage name new).drvPath;
        followsOwner =
          selected.drvPath
          != primary.local.jay.package.drvPath
          && lib.any (p: p.drvPath == selected.drvPath) changed.xdg.portal.extraPortals
          && lib.any (p: p.drvPath == selected.drvPath) changed.environment.systemPackages
          && differs "start-jay" hm.home.packages changedHome.home.packages
          && differs "jay-portal-dbus-activation" primary.services.dbus.packages changed.services.dbus.packages
          && differs "jay-rofi-actions" hm.home.packages changedHome.home.packages
          && (picker -> differs "cclip-picker" hm.home.packages changedHome.home.packages)
          && (beforeKeys ? logo-v) == picker
          && afterKeys.Print.exec.prog != beforeKeys.Print.exec.prog
          && afterKeys.logo-shift-s.exec.prog == beforeKeys.logo-shift-s.exec.prog;
      in
        assert lib.assertMsg (rejects {applicationShortcuts.logo-Return = ["fixture-extra-argv"];})
        "Two owners can concatenate application argv";
        assert lib.assertMsg (rejects {shortcuts.logo-h = "focus-right";})
        "An integration can replace a core shortcut";
        assert lib.assertMsg perUser "Jay did not install the profile's configured launcher";
        assert lib.assertMsg optionalApps "Disabled desktop applications still contribute packages or Jay shortcuts";
        assert lib.assertMsg followsOwner "Jay runtime consumers did not follow the selected package";
        assert lib.assertMsg outputIdentity "Jay virtual output identities did not follow the host";
          pkgs.runCommand "jay-composition" {} "touch $out";

      jay-config-schema = let
        python = pkgs.python3.withPackages (ps: [ps.jsonschema]);
        upstream = primary.local.jay.package.src;
        daily = "${(launcher hm).configDir}/config.toml";
        idle = "${(launcher idleHome).configDir}/config.toml";
      in
        pkgs.runCommand "jay-config-schema" {nativeBuildInputs = [python];} ''
          python3 ${../../features/jay/test-jay-schema.py} ${upstream}/toml-spec/spec/spec.generated.json ${daily} ${idle}
          touch "$out"
        '';
    };
  };
}

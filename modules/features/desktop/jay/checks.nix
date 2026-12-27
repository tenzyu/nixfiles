{self, ...}: {
  perSystem = {
    lib,
    pkgs,
    system,
    ...
  }: let
    hosts = self.nixosConfigurations;
    primary = hosts.neko5.config;
    hm = primary.home-manager.users.tenzyu;
    package = import ../../../../tests/desktop/selected-package.nix {
      inherit lib;
      home = hm;
    };
    toml = home: builtins.unsafeDiscardStringContext home.xdg.configFile."jay/config.toml".text;
    parse = home: builtins.fromTOML (toml home);
    withHome = settings:
      (hosts.neko5.extendModules {
        modules = [{home-manager.users.tenzyu = settings;}];
      }).config.home-manager.users.tenzyu;
    idleHome = withHome {local.jay.idleLockMinutes = 10;};
  in {
    cacheInputs = lib.optionalAttrs (system == "x86_64-linux" && primary.local.features.jay.enable) {
      jay = primary.local.jay.package;
    };
    hostContracts = lib.optionalAttrs (system == "x86_64-linux") {
      jay-session = import ./_session.nix {
        inherit lib;
        daily = parse hm;
        inherit (hm.local.jay) applicationShortcuts;
        prefix = hm.local.app2unit.scope.argv;
        idle = parse idleHome;
        unscoped = parse (withHome {local.features.app2unit.enable = lib.mkForce false;});
      };
    };
    patchedChecks = lib.optionalAttrs (system == "x86_64-linux") {
      clipboard-artifacts = pkgs.runCommand "clipboard-artifacts" {} ''
        test -x ${package "cclip-start"}/bin/cclip-start
        test -x ${package "cclip-picker"}/bin/cclip-picker
        touch "$out"
      '';
      application-scope-artifacts = pkgs.runCommand "application-scope-artifacts" {} ''
        test -x ${package "jay-rofi-actions"}/bin/jay-rofi-actions
        test -x ${package "app2unit"}/bin/app2unit
        test -x ${package "app-cpu-weight"}/bin/app-cpu-weight
        bash ${../../../../tests/desktop/app-cpu-weight.sh} ${../../../../scripts/desktop/app-cpu-weight.sh}
        touch "$out"
      '';
      jay-package = pkgs.runCommand "jay-package" {} ''
        test -x ${lib.getExe primary.local.jay.package}
        ${lib.getExe primary.local.jay.package} version
        touch "$out"
      '';
    };
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      clipboard =
        pkgs.runCommand "clipboard-integration" {
          nativeBuildInputs = [pkgs.python3 pkgs.bash pkgs.coreutils pkgs.util-linux];
        } ''
          mkdir desktop
          cp ${../../../../scripts/desktop/cclip-picker.sh} desktop/cclip-picker.sh
          cp ${../../../../scripts/desktop/cclip-start.sh} desktop/cclip-start.sh
          cp ${../../../../scripts/desktop/herdr-wl-copy.sh} desktop/herdr-wl-copy.sh
          cp ${../../../../scripts/desktop/jay-screenshot.sh} desktop/jay-screenshot.sh
          cp ${../../../../scripts/desktop/jay-native-screenshot.sh} desktop/jay-native-screenshot.sh
          cp ${../../../../scripts/desktop/rofi-actions.sh} desktop/rofi-actions.sh
          cp ${../../../../scripts/desktop/test-clipboard-integration.py} desktop/test-clipboard-integration.py
          chmod u+w desktop/test-clipboard-integration.py
          # Fixture subprocesses use /bin/bash; the sandbox does not provide it.
          substituteInPlace desktop/test-clipboard-integration.py --replace-fail /bin/bash ${pkgs.bash}/bin/bash
          python3 desktop/test-clipboard-integration.py
          touch "$out"
        '';

      # Negative fixtures demand the rendered TOML itself, not just an
      # assertion evaluated later when building a system.
      jay-composition = let
        renderWith = definitions: toml (withHome {local.jay = definitions;});
        rejects = definitions: !(builtins.tryEval (builtins.deepSeq (renderWith definitions) true)).success;
        changed =
          (hosts.neko5.extendModules {
            modules = [
              ({pkgs, ...}: {
                local.jay.package = pkgs.jay.overrideAttrs (_: {name = "jay-selection-fixture";});
              })
            ];
          }).config;
        selected = changed.local.jay.package;
        changedHome = changed.home-manager.users.tenzyu;
        renamed =
          parse
          (hosts.neko5.extendModules {
            modules = [{networking.hostName = lib.mkForce "jay-identity-fixture";}];
          }).config.home-manager.users.tenzyu;
        outputIdentity =
          renamed.actions.share-output-create.name
          == "jay-identity-fixture-share"
          && renamed.actions.share-output-remove.name == renamed.actions.share-output-create.name
          && (lib.last renamed.outputs).match.connector == "VO-" + renamed.actions.share-output-create.name;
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
          && differs "start-jay" primary.environment.systemPackages changed.environment.systemPackages
          && differs "jay-portal-dbus-activation" primary.services.dbus.packages changed.services.dbus.packages
          && lib.all (name: differs name hm.home.packages changedHome.home.packages) ["cclip-picker" "jay-rofi-actions"]
          && afterKeys.Print.exec.prog != beforeKeys.Print.exec.prog
          && afterKeys.logo-shift-s.exec.prog == beforeKeys.logo-shift-s.exec.prog;
      in
        assert lib.assertMsg (rejects {applicationShortcuts.logo-Return = ["fixture-extra-argv"];})
        "Two owners can concatenate application argv";
        assert lib.assertMsg (rejects {shortcuts.logo-h = "focus-right";})
        "An integration can replace a core shortcut";
        assert lib.assertMsg followsOwner "Jay runtime consumers did not follow the selected package";
        assert lib.assertMsg outputIdentity "Jay virtual output identities did not follow the host";
          pkgs.runCommand "jay-composition" {} "touch $out";

      jay-config-schema = let
        python = pkgs.python3.withPackages (ps: [ps.jsonschema]);
        upstream = primary.local.jay.package.src;
        # Schema validation reads argv as data; never realize application closures.
        # Actual Home Manager configuration retains every store reference.
        daily = pkgs.writeText "jay-neko5.toml" (toml hm);
        idle = pkgs.writeText "jay-idle-lock-fixture.toml" (toml idleHome);
      in
        pkgs.runCommand "jay-config-schema" {nativeBuildInputs = [python];} ''
          python3 ${../../../../scripts/desktop/test-jay-schema.py} ${upstream}/toml-spec/spec/spec.generated.json ${daily} ${idle}
          touch "$out"
        '';
    };
  };
}

{self, ...}: {
  perSystem = {
    config,
    lib,
    pkgs,
    system,
    ...
  }: let
    desktopFixture = config.hostFixtures.desktop;
    gamescopeFixture = config.hostFixtures.gamescope;
    inherit (desktopFixture) host hm user;
    mako = config.packages.mako;
    makoPackages = packages: lib.filter (p: lib.getName p == "mako") packages;
    gamescope = lib.head (makoPackages gamescopeFixture.local.profiles.${user}.home.packages);
  in {
    frameworkSuites.configurations.testMakoOwnsSingleBusProvider = {
      expr = {
        profile = map toString (makoPackages hm.home.packages);
        systemBus = map toString (makoPackages host.config.services.dbus.packages);
        sessionBus = toString hm.xdg.dataFile."dbus-1/services/org.freedesktop.Notifications.service".source;
        otherHostsUnselected =
          lib.all
          (other: makoPackages (other.config.local.profiles.${user}.home.packages or []) == [])
          (lib.attrValues (removeAttrs self.nixosConfigurations [host.config.networking.hostName]));
      };
      expected = {
        profile = [(toString mako)];
        systemBus = [];
        sessionBus = "${mako}/share/dbus-1/services/org.freedesktop.Notifications.service";
        otherHostsUnselected = true;
      };
    };

    checks = lib.optionalAttrs (system == "x86_64-linux") {
      notification-activation = pkgs.runCommand "notification-activation" {} ''
        service=${mako}/share/dbus-1/services/org.freedesktop.Notifications.service
        unit=${mako}/lib/systemd/user/mako.service
        test ! -e ${mako}/share/dbus-1/services/fr.emersion.mako.service
        grep -Fx 'Name=org.freedesktop.Notifications' "$service"
        test "$(grep -cFx 'SystemdService=mako.service' "$service")" = 1
        grep -Fx 'Exec=${lib.getExe mako}' "$service"
        grep -Fx 'Type=dbus' "$unit"
        grep -Fx 'BusName=org.freedesktop.Notifications' "$unit"
        grep -Fx 'ExecStart=${lib.getExe mako}' "$unit"
        grep -Fx 'ExecReload=${mako}/bin/makoctl reload' "$unit"
        test "$unit" -ef ${mako}/share/systemd/user/mako.service
        test -x ${mako}/bin/makoctl
        touch "$out"
      '';

      mako-config = pkgs.runCommand "mako-config" {} ''
        export HOME="$TMPDIR/home" DBUS_SESSION_BUS_ADDRESS="unix:path=$TMPDIR/absent"
        mkdir -p "$HOME/.config/mako"
        echo 'invalid-option=yes' > "$HOME/.config/mako/config"
        if ${lib.getExe pkgs.mako} 2>control; then exit 1; fi
        grep -F 'Failed to parse config' control
        if ${lib.getExe mako} 2>log; then exit 1; fi
        grep -F 'Failed to connect to user bus' log
        for file in ${mako}/mako-config.ini ${gamescope}/mako-config.ini; do
          grep -F 'catppuccin-mocha-mauve' "$file"
          for mode in hyprland-gamemode hyprland-gaming-cli; do
            grep -A1 -Fx "[mode=$mode]" "$file" | grep -Fx 'invisible=1'
          done
        done
        grep -A1 -Fx '[app-name=Jay]' ${mako}/mako-config.ini | grep -Fx 'height=360'
        if grep -Fx '[app-name=Jay]' ${gamescope}/mako-config.ini; then exit 1; fi
        touch "$out"
      '';
    };
  };
}

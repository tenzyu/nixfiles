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
      notification-activation = pkgs.runCommand "notification-activation" {nativeBuildInputs = [pkgs.python3];} ''
        python3 - <<'PY'
        import configparser
        import os
        from pathlib import Path
        import shlex
        import subprocess

        def read(path, section):
            config = configparser.ConfigParser(interpolation=None)
            config.optionxform = str
            config.read(path)
            return config[section]

        package = Path("${mako}")
        provider = Path("${hm.xdg.dataFile."dbus-1/services/org.freedesktop.Notifications.service".source}")
        service = read(provider, "D-BUS Service")
        assert service["Name"] == "org.freedesktop.Notifications"
        assert provider.name == service["Name"] + ".service"
        unit = package / "lib/systemd/user" / service["SystemdService"]
        assert unit.samefile(package / "share/systemd/user" / unit.name)
        activation = read(unit, "Service")
        assert activation["Type"] == "dbus" and activation["BusName"] == service["Name"]
        assert shlex.split(activation["ExecStart"]) == shlex.split(service["Exec"]) == ["${lib.getExe mako}"]
        ctl, action = shlex.split(activation["ExecReload"])
        assert Path(ctl).samefile(package / "bin/makoctl") and os.access(ctl, os.X_OK) and action == "reload"

        condition = shlex.split(activation["ExecCondition"])
        assert subprocess.run(condition, env={}).returncode != 0
        subprocess.run(condition, env={"WAYLAND_DISPLAY": "wayland-test"}, check=True)

        # Exercise the guard with the installed provider and an extra owner
        # publishing the same bus name under a different file name.
        guard = ["python3", "${../../features/dbus-activation-guard/_assets/check-dbus-activation.py}", package, package]
        subprocess.run(guard, check=True)
        duplicate = Path("extra/share/dbus-1/services")
        duplicate.mkdir(parents=True)
        (duplicate / "alias.service").symlink_to(provider)
        assert subprocess.run([*guard, "extra"]).returncode == 1
        PY
        touch "$out"
      '';

      mako-config = pkgs.runCommand "mako-config" {nativeBuildInputs = [pkgs.python3];} ''
        export HOME="$TMPDIR/home" DBUS_SESSION_BUS_ADDRESS="unix:path=$TMPDIR/bus"
        mkdir -p "$HOME/.config/mako"
        echo 'invalid-option=yes' > "$HOME/.config/mako/config"
        python3 - <<'PY'
        import configparser
        import json
        from pathlib import Path
        import select
        import socket
        import subprocess

        # Only a successful parse reaches the session bus. Close the
        # connection immediately so no real desktop session is needed.
        def reaches_bus(executable):
            with subprocess.Popen([executable], stdout=subprocess.PIPE) as child:
                try:
                    ready, _, _ = select.select([bus, child.stdout], [], [], 30)
                    assert ready, executable
                    if bus in ready:
                        bus.accept()[0].close()
                    assert child.wait(timeout=10) != 0
                    return bus in ready
                finally:
                    if child.poll() is None:
                        child.kill()

        def settings(path):
            config = configparser.ConfigParser(interpolation=None)
            config.read_string("[global]\n" + path.read_text())
            return config

        colors = json.loads(Path("${(self.lib.catppuccinSources pkgs).palette}/palette.json").read_text())
        with socket.socket(socket.AF_UNIX) as bus:
            bus.bind("bus")
            bus.listen()
            assert not reaches_bus("${lib.getExe pkgs.mako}")
            for package, jay in ((Path("${mako}"), True), (Path("${gamescope}"), False)):
                assert reaches_bus(package / "bin/mako")
                config = settings(package / "mako-config.ini")
                theme = settings(Path(config["global"]["include"]))
                assert theme["global"]["border-color"] == colors["mocha"]["colors"]["mauve"]["hex"]
                for mode in ("hyprland-gamemode", "hyprland-gaming-cli"):
                    assert config["mode=" + mode].getboolean("invisible")
                normal = config["global"].getint("height")
                height = config.getint("app-name=Jay", "height", fallback=normal)
                assert (height > normal) if jay else (height == normal)
        PY
        touch "$out"
      '';
    };
  };
}

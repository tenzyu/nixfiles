{self, ...}: {
  perSystem = {
    lib,
    pkgs,
    system,
    ...
  }: let
    package = import ../../../tests/desktop/selected-package.nix {
      inherit lib;
      home = self.nixosConfigurations.neko5.config.home-manager.users.tenzyu;
    };
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      notification-activation = pkgs.runCommand "notification-activation" {} ''
        service=${package "mako"}/share/dbus-1/services/org.freedesktop.Notifications.service
        test -f "$service"
        grep -Fx 'Name=org.freedesktop.Notifications' "$service"
        grep -Fx 'SystemdService=mako.service' "$service"
        grep -Fx 'Type=dbus' ${package "mako"}/lib/systemd/user/mako.service
        grep -Fx 'BusName=org.freedesktop.Notifications' ${package "mako"}/lib/systemd/user/mako.service
        touch "$out"
      '';
    };
  };
}

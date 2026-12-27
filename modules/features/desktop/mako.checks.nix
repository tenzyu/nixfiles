{
  perSystem = {
    desktopFixture,
    lib,
    pkgs,
    system,
    ...
  }: let
    inherit (desktopFixture) package;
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

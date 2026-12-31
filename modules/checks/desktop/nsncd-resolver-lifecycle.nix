{
  perSystem = {
    config,
    lib,
    pkgs,
    system,
    ...
  }: let
    desktopFixture = config.hostFixtures.desktop;
    inherit (desktopFixture) host;
    package = host.config.networking.resolvconf.package;
    resolver = enabled: let
      selected = host.config.local.features.nsncd-resolver-lifecycle.enable;
      candidate =
        if selected == enabled
        then host
        else
          host.extendModules {
            modules = [{local.features.nsncd-resolver-lifecycle.enable = lib.mkForce enabled;}];
          };
    in
      candidate.config.environment.etc."resolvconf.conf".text;
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      resolver-lifecycle = pkgs.runCommand "resolver-lifecycle" {} ''
        # Run openresolv's dispatcher and libc subscriber against private
        # state. Only redirect filesystem roots and the systemctl endpoint.
        mkdir -p libexec/resolvconf
        for script in sbin/.resolvconf-wrapped libexec/resolvconf/libc; do
          substitute "${package}/$script" "$(basename "$script")" \
            --replace-fail /etc "$TMPDIR/etc" \
            --replace-fail /run/resolvconf "$TMPDIR/run" \
            --replace-fail "${package}/libexec" "$TMPDIR/libexec"
        done
        mv libc libexec/resolvconf/
        cat > systemctl <<'EOF'
        #!${pkgs.runtimeShell}
        printf '%s\n' "$@" >> "$TMPDIR/restarts"
        EOF
        chmod +x systemctl
        mkdir etc
        update() {
          substitute "$1" etc/resolvconf.conf \
            --replace-quiet /run/current-system/systemd/bin/systemctl "$TMPDIR/systemctl"
          echo "nameserver $2" | bash .resolvconf-wrapped -a test0
          grep -Fx "nameserver $2" etc/resolv.conf
        }
        update ${pkgs.writeText "stock.conf" (resolver false)} 192.0.2.1
        grep -Fx nscd.service restarts
        rm restarts
        update ${pkgs.writeText "selected.conf" (resolver true)} 192.0.2.2
        test ! -e restarts
        touch "$out"
      '';
    };
  };
}

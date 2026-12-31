{config, ...}: let
  codex-lb = config.local.compute.network.endpoints.codex-lb;
in {
  perSystem = {
    config,
    lib,
    pkgs,
    system,
    ...
  }: let
    computeFixture = config.hostFixtures.compute;
    inherit (computeFixture) host user;
    withoutCodex = host.extendModules {
      modules = [
        {
          local.profiles.${user}.local.features = {
            codex.enable = lib.mkForce false;
            codex-headroom.enable = lib.mkForce false;
          };
        }
      ];
    };
    service = withoutCodex.config.local.profiles.${user}.systemd.user.services.headroom.Service;
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      headroom =
        pkgs.runCommand "check-headroom" {
          nativeBuildInputs = [(pkgs.python3.withPackages (p: [p.websockets]))];
        } ''
          export HOME="$TMPDIR" XDG_CONFIG_HOME="$TMPDIR/config" XDG_DATA_HOME="$TMPDIR/data"
          export XDG_CACHE_HOME="$TMPDIR/cache" XDG_STATE_HOME="$TMPDIR/state" XDG_RUNTIME_DIR="$TMPDIR"
          export SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt ${lib.escapeShellArgs service.Environment}
          timeout 90 python3 ${../../features/headroom/_headroom/test-proxy.py} ${lib.escapeShellArg codex-lb.url} ${lib.escapeShellArg service.ExecStart} ${lib.escapeShellArg service.ExecStartPost}
          touch "$out"
        '';
    };
  };
}

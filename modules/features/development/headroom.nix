{config, ...}: let
  computeNetwork = config.local.compute.network;
  inherit (computeNetwork.endpoints) headroom codex-lb;
in {
  flake.modules.user.headroom = {
    config,
    lib,
    pkgs,
    ...
  }: let
    inherit (import ./_headroom/runtime.nix {inherit lib pkgs;}) package probe readyFile runtimeDirectory;
    cli = lib.getExe package;
  in {
    config = lib.mkIf config.local.features.headroom.enable {
      home.packages = [package];
      systemd.user.services.headroom = {
        Unit.Description = "Headroom proxy for the tenzyu Codex provider";
        Service = {
          Environment = [
            "HEADROOM_OFFLINE=1"
            "HEADROOM_PROTECT_RECENT=4"
            "HEADROOM_DISABLE_KOMPRESS=1"
            "HEADROOM_SKIP_UPSTREAM_CHECK=1"
          ];
          ExecStart = "${cli} proxy --host ${headroom.address} --port ${toString headroom.port} --openai-api-url ${codex-lb.url} --stateless --no-cache --no-rate-limit --no-subscription-tracking";
          RuntimeDirectory = runtimeDirectory;
          UMask = "0077";
          ExecStartPost = "${probe} --retry 30 --retry-connrefused --retry-delay 1 -o %t/${readyFile} ${headroom.url}/readyz";
          Restart = "on-failure";
          RestartSec = 5;
        };
        Install.WantedBy = ["default.target"];
      };
    };
  };

  perSystem = {
    computeFixture,
    lib,
    pkgs,
    system,
    ...
  }: let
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
          timeout 90 python3 ${./_headroom/test-proxy.py} ${lib.escapeShellArg codex-lb.url} ${lib.escapeShellArg service.ExecStart} ${lib.escapeShellArg service.ExecStartPost}
          touch "$out"
        '';
    };
  };
}

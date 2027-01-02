{config, ...}: let
  computeNetwork = config.local.compute.network;
  inherit (computeNetwork.endpoints) codex-lb;
  route.upstream = "${codex-lb.url}/backend-api/codex";
in {
  perSystem = {
    config,
    pkgs,
    lib,
    system,
    ...
  }: let
    computeFixture = config.hostFixtures.compute;
    inherit (computeFixture) host user;
    current = host.config.local.profiles.${user};
    withProfile = local:
      (host.extendModules {
        modules = [
          {local.profiles.${user}.local = local;}
        ];
      }).config.local.profiles.${
        user
      };
    withFeatures = features:
      withProfile {features = lib.mapAttrs (_: enable: {enable = lib.mkForce enable;}) features;};
    optedOut = withProfile {ai.clients.codex.useHeadroom = false;};
    wrongFamily = withProfile {
      headroom.instances.default.apiFamily = lib.mkForce "anthropic";
      ai.clients.codex.useHeadroom = true;
    };
    alternateOnly = withProfile {
      features.headroom.enable = lib.mkForce false;
      ai.clients.codex.useHeadroom = true;
      headroom.instances.alt = {
        port = 8789;
        upstreamUrl = codex-lb.url;
      };
    };
    home =
      if current.local.features.codex.enable && current.local.features.codex-headroom.enable && current.systemd.user.services ? headroom
      then current
      else
        withFeatures {
          codex = true;
          codex-headroom = true;
          headroom = true;
        };
    withoutAdapter = withFeatures {
      codex = true;
      codex-headroom = false;
      headroom = true;
    };
    withoutService = withFeatures {
      codex = true;
      codex-headroom = true;
      headroom = false;
    };
    advertisesRecovery = sample: let
      codexHome = import ../../features/codex/_home.nix lib sample;
      guide = sample.home.file."${codexHome.relative}/AGENTS.md".text or "";
    in
      lib.hasInfix "headroom_retrieve" guide;
    recoveryDisabled = sample:
      sample.local.ai.clients.codex.proxy == null
      && !(advertisesRecovery sample)
      && builtins.elem sample.local.codex.package sample.home.packages;
    service = home.systemd.user.services.headroom.Service;
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      codex-headroom =
        assert advertisesRecovery home;
        assert optedOut.systemd.user.services ? headroom && recoveryDisabled optedOut;
        assert wrongFamily.local.ai.proxies.default.apiFamily == "anthropic" && recoveryDisabled wrongFamily;
        assert alternateOnly.systemd.user.services ? headroom-alt && recoveryDisabled alternateOnly;
        assert withoutAdapter.systemd.user.services ? headroom && recoveryDisabled withoutAdapter;
        assert !(withoutService.systemd.user.services ? headroom) && recoveryDisabled withoutService;
          pkgs.runCommand "check-codex-headroom" {
            nativeBuildInputs = [
              home.local.codex.package
              (pkgs.python3.withPackages (p: [p.mcp p.websockets]))
            ];
          } ''
            export SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt
            export HOME="$TMPDIR" XDG_CONFIG_HOME="$TMPDIR/config" XDG_DATA_HOME="$TMPDIR/data"
            export XDG_CACHE_HOME="$TMPDIR/cache" XDG_STATE_HOME="$TMPDIR/state" XDG_RUNTIME_DIR="$TMPDIR"
            export ${lib.escapeShellArgs service.Environment}
            export OPTED_OUT_CODEX=${optedOut.local.codex.package}/bin/codex
            timeout 180 python3 ${../../features/codex/integrations/test-headroom.py} ${../../features/headroom/_headroom/test-proxy.py} ${lib.escapeShellArg route.upstream} ${lib.escapeShellArg service.ExecStart} ${lib.escapeShellArg service.ExecStartPost}
            touch "$out"
          '';
    };
  };
}

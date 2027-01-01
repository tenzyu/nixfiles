{
  config,
  inputs,
  ...
}: let
  computeIdentity = config.local.compute.identity;
  unit = "t3code-${computeIdentity.deploymentPrefix}";
in {
  perSystem = {
    system,
    config,
    lib,
    ...
  }: let
    computeFixture = config.hostFixtures.compute;
    pkgs = inputs.nixpkgs.legacyPackages.${system};
    inherit (computeFixture) host user;
    home = host.config.local.profiles.${user};
    capabilitiesFor = home: home.local.ai.capabilities;
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      t3-antigravity = let
        service = home.systemd.user.services.headroom.Service;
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
        standalone = withFeatures {
          antigravity = false;
          codex = false;
          codex-headroom = false;
        };
        disabled = withFeatures {headroom = false;};
        noHarness = withFeatures {agent-harness = false;};
        alternateOnly = withProfile {
          ai.clients.antigravity.useHeadroom = true;
          features.headroom.enable = lib.mkForce false;
          headroom.instances.alt = {
            port = 8789;
            upstreamUrl = home.local.ai.proxies.default.upstreamUrl;
          };
        };
        optedOut = withProfile {
          ai.clients.antigravity = {
            useHeadroom = false;
            useRtk = false;
          };
        };
        shifted = withProfile {headroom.instances.default.port = lib.mkForce 8793;};
        ordersHeadroom = home: lib.elem "headroom.service" home.systemd.user.services.${unit}.Unit.After;
      in
        assert (capabilitiesFor standalone).headroom && ordersHeadroom standalone;
        assert (capabilitiesFor alternateOnly).headroom && !(ordersHeadroom alternateOnly);
        assert (capabilitiesFor optedOut).headroom;
        assert !(capabilitiesFor disabled).headroom && !(ordersHeadroom disabled);
          pkgs.runCommand "check-t3-antigravity" {
            harnessRelease = import ../../features/agent-harness/_fixture.nix pkgs;
            nativeBuildInputs = [pkgs.python3];
            runtime = config.packages.neko7-t3-runtime;
            standaloneAntigravity = standalone.local.antigravity.package;
            noHarnessAntigravity = noHarness.local.antigravity.package;
            shiftedAntigravity = shifted.local.antigravity.package;
            alternateOnlyAntigravity = alternateOnly.local.antigravity.package;
            optedOutAntigravity = optedOut.local.antigravity.package;
            disabledAntigravity = disabled.local.antigravity.package;
            inherit (service) ExecStart ExecStartPost;
          } ''
            export PATH="$runtime/bin:$PATH"
            export HOME="$TMPDIR" XDG_RUNTIME_DIR="$TMPDIR" XDG_CACHE_HOME="$TMPDIR/cache"
            mkdir -p "$HOME/.local/state/agent-harness"
            ln -s "$harnessRelease" "$HOME/.local/state/agent-harness/selected"
            export SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt ${lib.escapeShellArgs service.Environment}
            export XDG_CONFIG_HOME="$TMPDIR/config" XDG_DATA_HOME="$TMPDIR/data" XDG_STATE_HOME="$TMPDIR/state"
            mkdir -p "$XDG_CONFIG_HOME/git"
            ln -s ${home.xdg.configFile."git/config".source} "$XDG_CONFIG_HOME/git/config"
            test "$(git config core.hooksPath)" = "${config.packages.git-hooks-dispatcher}/hooks"
            timeout 150 python3 ${../../features/antigravity/test-antigravity.py} ${../../features/agent-harness/checks.py}
            touch "$out"
          '';
    };
  };
}

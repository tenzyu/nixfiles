{
  config,
  inputs,
  ...
}: let
  computeNetwork = config.local.compute.network;
  computeIdentity = config.local.compute.identity;
  unit = "t3code-${computeIdentity.deploymentPrefix}";
in {
  perSystem = {
    system,
    config,
    computeFixture,
    lib,
    ...
  }: let
    pkgs = inputs.nixpkgs.legacyPackages.${system};
    inherit (computeFixture) host user;
    home = host.config.local.profiles.${user};
    capabilitiesFor = home: {
      cce = home.local.features.code-context-engine.enable;
      graphify = home.local.features.graphify.enable;
      rtk = home.local.features.rtk.enable;
      headroom = home.systemd.user.services ? headroom;
    };
    antigravityFor = home:
      import ../../features/development/t3code/_antigravity.nix {
        inherit pkgs lib;
        capabilities = capabilitiesFor home;
        agents = inputs.llm-agents.packages.${system};
        inherit (computeNetwork.endpoints) headroom;
      };
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      t3-antigravity = let
        service = home.systemd.user.services.headroom.Service;
        withFeatures = features:
          (host.extendModules {
            modules = [
              {local.profiles.${user}.local.features = lib.mapAttrs (_: enable: {enable = lib.mkForce enable;}) features;}
            ];
          }).config.local.profiles.${
            user
          };
        standalone = withFeatures {
          codex = false;
          codex-headroom = false;
        };
        disabled = withFeatures {headroom = false;};
        ordersHeadroom = home: lib.elem "headroom.service" home.systemd.user.services.${unit}.Unit.After;
      in
        assert (capabilitiesFor standalone).headroom && ordersHeadroom standalone;
        assert !(capabilitiesFor disabled).headroom && !(ordersHeadroom disabled);
          pkgs.runCommand "check-t3-antigravity" {
            nativeBuildInputs = [pkgs.python3];
            runtime = config.packages.neko7-t3-runtime;
            standaloneAntigravity = antigravityFor standalone;
            disabledAntigravity = antigravityFor disabled;
            inherit (service) ExecStart ExecStartPost;
          } ''
            export PATH="$runtime/bin:$PATH"
            export HOME="$TMPDIR" XDG_RUNTIME_DIR="$TMPDIR" XDG_CACHE_HOME="$TMPDIR/cache"
            export SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt ${lib.escapeShellArgs service.Environment}
            export XDG_CONFIG_HOME="$TMPDIR/config" XDG_DATA_HOME="$TMPDIR/data" XDG_STATE_HOME="$TMPDIR/state"
            mkdir -p "$XDG_CONFIG_HOME/git"
            ln -s ${home.xdg.configFile."git/config".source} "$XDG_CONFIG_HOME/git/config"
            test "$(git config core.hooksPath)" = "${config.packages.git-hooks-dispatcher}/hooks"
            timeout 150 python3 ${../../features/development/t3code/test-antigravity.py} ${../../features/development/agent-policy/checks.py}
            touch "$out"
          '';
    };
  };
}

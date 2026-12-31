{
  config,
  inputs,
  ...
}: let
  computeNetwork = config.local.compute.network;
  computeIdentity = config.local.compute.identity;
  unit = "t3code-${computeIdentity.deploymentPrefix}";
  endpoint = computeNetwork.endpoints.t3code;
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
      import ./_antigravity.nix {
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
            timeout 150 python3 ${./test-antigravity.py} ${../agent-policy/checks.py}
            touch "$out"
          '';
    };

    packages = lib.optionalAttrs (system == "x86_64-linux") {
      neko7-t3-runtime = let
        antigravity = antigravityFor home;
        t3code = pkgs.t3code.override {
          enableCodex = false;
          enableOpencode = false;
        };
      in
        pkgs.buildEnv {
          name = "neko7-t3-runtime";
          paths = [t3code antigravity pkgs.git pkgs.gh config.packages.direnv pkgs.coreutils pkgs.bash];
          pathsToLink = ["/bin"];
          passthru.info = {
            inherit (t3code) version;
            inherit (endpoint) port url;
          };
        };
    };
  };

  flake.modules.user.t3code-neko7 = {
    config,
    lib,
    ...
  }: let
    profile = config.local.t3code.profile;
  in {
    options.local.t3code.profile = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "${config.xdg.stateHome}/nix/profiles/t3-runtime";
      description = "Native T3 profile used by the service and host activation check.";
    };

    config = lib.mkIf config.local.features.t3code-neko7.enable {
      home.sessionPath = ["${profile}/bin"];

      # A separate unit avoids overwriting T3's own t3code.service or the
      # existing, manually managed OpenCode service on neko7.
      systemd.user.services.${unit} = {
        Unit = {
          Description = "T3 Code control plane (${computeIdentity.deploymentPrefix})";
          After = ["network-online.target"] ++ lib.optional (config.systemd.user.services ? headroom) "headroom.service";
        };
        Service = {
          Type = "simple";
          WorkingDirectory = config.home.homeDirectory;
          ExecStart = "${profile}/bin/t3 serve";
          Environment = [
            "T3CODE_HOST=${endpoint.address}"
            "T3CODE_PORT=${toString endpoint.port}"
            "T3CODE_TELEMETRY_ENABLED=false"
            # Provider discovery happens in the non-interactive systemd
            # environment, not the user's interactive shell.
            "PATH=${profile}/bin:/run/current-system/sw/bin:/etc/profiles/per-user/${config.home.username}/bin"
          ];
          UMask = "0077";
          Restart = "on-failure";
          RestartSec = 5;
        };
        Install.WantedBy = ["default.target"];
      };
    };
  };
}

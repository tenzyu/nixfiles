{
  inputs,
  computeNetwork,
  computeIdentity,
  ...
}: let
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
    capabilities = {
      cce = true;
      graphify = true;
      rtk = true;
      headroom = true;
    };
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      t3-antigravity = let
        home = computeFixture.host.config.home-manager.users.${computeFixture.user};
        service = home.systemd.user.services.headroom.Service;
        features = home.local.features;
        homeCapabilities = {
          cce = features.code-context-engine.enable;
          graphify = features.graphify.enable;
          rtk = features.rtk.enable;
          headroom = features.codex-headroom.enable;
        };
      in
        assert capabilities == homeCapabilities;
          pkgs.runCommand "check-t3-antigravity" {
            nativeBuildInputs = [pkgs.python3];
            runtime = config.packages.neko7-t3-runtime;
            inherit (service) ExecStart ExecStartPost;
          } ''
            export PATH="$runtime/bin:$PATH"
            export HOME="$TMPDIR" XDG_RUNTIME_DIR="$TMPDIR" XDG_CACHE_HOME="$TMPDIR/cache"
            export SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt ${lib.escapeShellArgs service.Environment}
            export XDG_CONFIG_HOME="$TMPDIR/config"
            mkdir -p "$XDG_CONFIG_HOME/git"
            ln -s ${home.xdg.configFile."git/config".source} "$XDG_CONFIG_HOME/git/config"
            test "$(git config core.hooksPath)" = "${config.packages.git-hooks-dispatcher}/hooks"
            timeout 150 python3 ${./test-antigravity.py} ${../development/agent-policy/checks.py}
            touch "$out"
          '';
    };

    packages = lib.optionalAttrs (system == "x86_64-linux") {
      neko7-t3-runtime = let
        antigravity = import ./_antigravity.nix {
          inherit pkgs lib capabilities;
          agents = inputs.llm-agents.packages.${system};
          inherit (computeNetwork.endpoints) headroom;
        };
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

  flake.modules.homeManager.t3code-neko7 = {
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

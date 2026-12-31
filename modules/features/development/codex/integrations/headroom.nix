{config, ...}: let
  computeNetwork = config.local.compute.network;
  inherit (computeNetwork.endpoints) headroom codex-lb;
  route = {
    provider = "tenzyu";
    upstream = "${codex-lb.url}/backend-api/codex";
    endpoint = "${headroom.url}/v1";
  };
in {
  flake.modules.user.codex-headroom = {
    config,
    lib,
    pkgs,
    ...
  }: let
    inherit (import ../../_headroom/runtime.nix {inherit lib pkgs;}) package probe readyFile;
    cli = lib.getExe package;
    codex = pkgs.llm-agents.codex;
    recovery = lib.concatStringsSep "," [
      ''command="${cli}"''
      ''args=["mcp","serve","--proxy-url","${headroom.url}"]''
      ''env={HEADROOM_OFFLINE="1",HEADROOM_STATELESS="1"}''
      ''enabled_tools=["headroom_retrieve"]''
      "startup_timeout_sec=30"
    ];
    # Headroom routes ChatGPT account headers and OAuth JWTs outside --openai-api-url.
    launcher = pkgs.writeShellScript "codex" ''
      settings="''${CODEX_HOME:-$HOME/.codex}/config.toml"
      if [[ -n "$XDG_RUNTIME_DIR" && -f "$settings" && -f "$XDG_RUNTIME_DIR/${readyFile}" ]] &&
        ${lib.getExe pkgs.jaq} --from toml -e '
          .mcp_servers.headroom == null and (.model_providers.${route.provider} |
            .base_url == "${route.upstream}" and .requires_openai_auth == false and
            .http_headers == null and .env_http_headers == null and
            (.experimental_bearer_token | type == "string" and length > 0 and (contains(".") | not)))
        ' "$settings" >/dev/null 2>&1 &&
        ${probe} -o /dev/null ${headroom.url}/readyz; then
        set -- -c 'model_providers.${route.provider}.base_url="${route.endpoint}"' \
          -c 'mcp_servers.headroom={${recovery}}' "$@"
      fi
      exec ${codex}/bin/codex "$@"
    '';
  in {
    config = lib.mkIf (config.local.features.codex.enable && config.local.features.codex-headroom.enable && config.systemd.user.services ? headroom) {
      local.codex.package = pkgs.symlinkJoin {
        name = codex.name;
        paths = [codex];
        postBuild = "ln -sfn ${launcher} $out/bin/codex";
      };
    };
  };

  perSystem = {
    computeFixture,
    pkgs,
    lib,
    system,
    ...
  }: let
    inherit (computeFixture) host user;
    current = host.config.local.profiles.${user};
    withFeatures = features:
      (host.extendModules {
        modules = [
          {local.profiles.${user}.local.features = lib.mapAttrs (_: enable: {enable = lib.mkForce enable;}) features;}
        ];
      }).config.local.profiles.${
        user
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
    usesPlainCodex = sample: let
      codexHome = import ../_home.nix lib sample;
      guide = sample.home.file."${codexHome.relative}/AGENTS.md".text or "";
    in
      sample.local.codex.package.outPath
      == host.pkgs.llm-agents.codex.outPath
      && !(lib.hasInfix "headroom_retrieve" guide);
    service = home.systemd.user.services.headroom.Service;
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      codex-headroom =
        assert withoutAdapter.systemd.user.services ? headroom && usesPlainCodex withoutAdapter;
        assert !(withoutService.systemd.user.services ? headroom) && usesPlainCodex withoutService;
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
            timeout 180 python3 ${./test-headroom.py} ${../../_headroom/test-proxy.py} ${lib.escapeShellArg route.upstream} ${lib.escapeShellArg service.ExecStart} ${lib.escapeShellArg service.ExecStartPost}
            touch "$out"
          '';
    };
  };
}

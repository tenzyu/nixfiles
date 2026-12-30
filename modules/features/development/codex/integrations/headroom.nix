{computeNetwork, ...}: let
  inherit (computeNetwork.endpoints) headroom codex-lb;
  providers.tenzyu = {
    upstream = "${codex-lb.url}/backend-api/codex";
    target = codex-lb.url;
    endpoint = "${headroom.url}/v1";
  };
  provider = "tenzyu";
  route = providers.${provider};
in {
  flake.modules.homeManager.codex-headroom = {
    config,
    lib,
    pkgs,
    ...
  }: let
    # 0.46.0 in nixos-unstable fails pythonMetadataCheck (headroom-ai).
    # Drop once Responses honors protect_recent for tool output slots.
    base = pkgs.stable.headroom;
    # Reuse the pinned native extension and dependencies for this Python-only fix.
    package = pkgs.symlinkJoin {
      inherit (base) name meta;
      paths = [base];
      nativeBuildInputs = [pkgs.patch];
      postBuild = ''
        site=${pkgs.stable.python3.sitePackages}
        handler=headroom/proxy/handlers/openai.py
        cp --remove-destination "${base}/$site/$handler" "$out/$site/$handler"
        patch -d "$out/$site" -p1 < ${./headroom-responses.patch}
        rm "$out/bin/headroom"
        substitute ${lib.getExe base} "$out/bin/headroom" \
          --replace-fail "${base}/$site" "$out/$site"
        chmod +x "$out/bin/headroom"
      '';
    };
    cli = lib.getExe package;
    codex = pkgs.llm-agents.codex;
    probe = "${lib.getExe pkgs.curl} -q -fs --noproxy '*' --max-time 2";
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
      if [[ -n "$XDG_RUNTIME_DIR" && -f "$settings" && -f "$XDG_RUNTIME_DIR/headroom/ready" ]] &&
        ${lib.getExe pkgs.jaq} --from toml -e '
          .mcp_servers.headroom == null and (.model_providers.${provider} |
            .base_url == "${route.upstream}" and .requires_openai_auth == false and
            .http_headers == null and .env_http_headers == null and
            (.experimental_bearer_token | type == "string" and length > 0 and (contains(".") | not)))
        ' "$settings" >/dev/null 2>&1 &&
        ${probe} -o /dev/null ${headroom.url}/readyz; then
        set -- -c 'model_providers.${provider}.base_url="${route.endpoint}"' \
          -c 'mcp_servers.headroom={${recovery}}' "$@"
      fi
      exec ${codex}/bin/codex "$@"
    '';
  in {
    config = lib.mkIf (config.local.features.codex.enable && config.local.features.codex-headroom.enable) {
      programs.codex.package = pkgs.symlinkJoin {
        name = codex.name;
        paths = [codex];
        postBuild = "ln -sfn ${launcher} $out/bin/codex";
      };
      home.packages = [package];
      systemd.user.services.headroom = {
        Unit = {
          Description = "Headroom proxy for the ${provider} Codex provider";
        };
        Service = {
          Environment = [
            "HEADROOM_OFFLINE=1"
            "HEADROOM_PROTECT_RECENT=4"
            "HEADROOM_DISABLE_KOMPRESS=1"
            "HEADROOM_SKIP_UPSTREAM_CHECK=1"
          ];
          ExecStart = "${cli} proxy --host ${headroom.address} --port ${toString headroom.port} --openai-api-url ${route.target} --stateless --no-cache --no-rate-limit --no-subscription-tracking";
          RuntimeDirectory = "headroom";
          UMask = "0077";
          ExecStartPost = "${probe} --retry 30 --retry-connrefused --retry-delay 1 -o %t/headroom/ready ${headroom.url}/readyz";
          Restart = "on-failure";
          RestartSec = 5;
        };
        Install.WantedBy = ["default.target"];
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
    current = computeFixture.host.config.home-manager.users.${computeFixture.user};
    host = computeFixture.host.extendModules {
      modules = [
        {
          home-manager.users.${computeFixture.user}.local.features = {
            codex.enable = lib.mkForce true;
            codex-headroom.enable = lib.mkForce true;
          };
        }
      ];
    };
    home =
      if current.local.features.codex.enable && current.local.features.codex-headroom.enable
      then current
      else host.config.home-manager.users.${computeFixture.user};
    service = home.systemd.user.services.headroom.Service;
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      codex-headroom =
        pkgs.runCommand "check-codex-headroom" {
          nativeBuildInputs = [
            home.programs.codex.package
            (pkgs.python3.withPackages (p: [p.mcp p.websockets]))
          ];
        } ''
          export SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt
          export HOME="$TMPDIR" XDG_RUNTIME_DIR="$TMPDIR" ${lib.escapeShellArgs service.Environment}
          timeout 180 python3 ${./test-headroom.py} '${route.upstream}' ${lib.escapeShellArg service.ExecStart} ${lib.escapeShellArg service.ExecStartPost}
          touch "$out"
        '';
    };
  };
}

{
  flake.modules.user.codex-headroom = {
    config,
    lib,
    pkgs,
    ...
  }: let
    ai = config.local.ai;
    context = import ../../agent-harness/_guide.nix lib ai ai.clients.codex;
    proxy = ai.proxies.default;
    route = {
      provider = "tenzyu";
      upstream = "${proxy.upstreamUrl}/backend-api/codex";
      endpoint = "${proxy.url}/v1";
    };
    cli = lib.getExe proxy.package;
    codex = pkgs.llm-agents.codex;
    recovery = [
      ''command="${cli}"''
      ''args=["mcp","serve","--proxy-url","${proxy.url}"]''
      ''env={HEADROOM_OFFLINE="1",HEADROOM_STATELESS="1"}''
      ''enabled_tools=["headroom_retrieve"]''
      "startup_timeout_sec=30"
    ];
    # Headroom routes ChatGPT account headers and OAuth JWTs outside --openai-api-url.
    launcher = pkgs.writeShellScript "codex" ''
      settings="''${CODEX_HOME:-$HOME/.codex}/config.toml"
      active=false
      if [[ -n "$XDG_RUNTIME_DIR" && -f "$settings" && -f "$XDG_RUNTIME_DIR/${proxy.readyFile}" ]] &&
        ${lib.getExe pkgs.jaq} --from toml -e '
          .mcp_servers.headroom == null and (.model_providers.${route.provider} |
            .base_url == "${route.upstream}" and .requires_openai_auth == false and
            .http_headers == null and .env_http_headers == null and
            (.experimental_bearer_token | type == "string" and length > 0 and (contains(".") | not)))
        ' "$settings" >/dev/null 2>&1 &&
        ${proxy.probe} -o /dev/null ${proxy.url}/readyz; then
        active=true
      fi

      flags=0
      config_value=false
      mcp_override=
      for arg; do
        [[ "$arg" == -- ]] && break
        ((flags += 1))
        if "$config_value"; then
          config_value=false
        else
          case "$arg" in
            -c|--config) config_value=true; continue ;;
            -c=*|--config=*) arg="''${arg#*=}" ;;
            *) continue ;;
          esac
        fi
        if [[ "$arg" =~ ^mcp_servers[[:blank:]]*= ]]; then
          mcp_override="$arg"
        fi
      done

      # A whole-table CLI override discards the earlier transport. Add its leaves
      # after the caller's flags, including for disabled servers cached by T3.
      if [[ -n "$mcp_override" ]] && printf '%s\n' "$mcp_override" |
        ${lib.getExe pkgs.jaq} --from toml -e --argjson active "$active" '
          .mcp_servers.headroom | type == "object" and
          .command == null and .url == null and ($active or .enabled == false)
        ' >/dev/null 2>&1; then
        set -- "''${@:1:flags}" \
          ${lib.concatMapStringsSep " " (leaf: "-c ${lib.escapeShellArg "mcp_servers.headroom.${leaf}"}") recovery} \
          "''${@:flags+1}"
      elif "$active"; then
        set -- -c 'mcp_servers.headroom={${lib.concatStringsSep "," recovery}}' "$@"
      fi
      if "$active"; then
        set -- -c 'model_providers.${route.provider}.base_url="${route.endpoint}"' "$@"
      fi
      exec ${codex}/bin/codex "$@"
    '';
  in {
    config = lib.mkIf (config.local.features.codex.enable && context.headroom) {
      local.codex.package = pkgs.symlinkJoin {
        name = codex.name;
        paths = [codex];
        postBuild = "ln -sfn ${launcher} $out/bin/codex";
      };
    };
  };
}

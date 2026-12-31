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
    inherit (import ../../headroom/_headroom/runtime.nix {inherit lib pkgs;}) package probe readyFile;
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
}

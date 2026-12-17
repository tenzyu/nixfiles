{
  config,
  pkgs,
  route,
  label,
  requiresService ? [],
}: let
  port = toString route.port;
  proxy = route.target;
  requisite = ["tailscaled.service"] ++ requiresService;
in {
  description = "Restore the ${label} tailnet HTTPS route";
  inherit requisite;
  after = requisite;
  path = [config.services.tailscale.package pkgs.jq];
  serviceConfig.Type = "oneshot";
  script = ''
    set -euo pipefail
    host=$(tailscale status --json | jq -er '.Self.DNSName | select(type == "string" and length > 1) | rtrimstr(".")')
    state=$(tailscale serve status --json)
    route=$(jq -er --arg port '${port}' --arg hp "$host:${port}" --arg proxy '${proxy}' -f ${./serve.jq} <<< "$state")
    case "$route" in
      present) echo "${label} HTTPS route already matches" ;;
      absent) exec tailscale serve --bg --https=${port} ${proxy} ;;
      *) echo "${label} HTTPS port ${port} is occupied by different Serve state" >&2; exit 1 ;;
    esac
  '';
}

# Operate the compute platform dashboard and preview gateway

## Dashboard and observability

Use authenticated Tailnet SSH. Never use Funnel.

```sh
ssh -N -o ExitOnForwardFailure=yes \
	-L 13000:127.0.0.1:13000 \
	-L 9090:127.0.0.1:9090 \
	-L 8443:127.0.0.1:8443 \
	-L 18080:127.0.0.1:18080 \
	-L 3773:127.0.0.1:3773 neko7
```

Open http://localhost:13000/d/neko7-platform/ for read-only Grafana.
There is no default admin or public listener. All local users can read
telemetry. Keep unauthenticated listeners off LAN and Tailnet. Never proxy
Grafana or Prometheus publicly.
Prometheus scrapes every 30 seconds and retains 7 days targeting 2 GB,
plus write-ahead log and head block. Only local read-only Incus HTTPS
metrics skip client authentication and accept a self-signed certificate.
Never extend that exception remotely. Management requires certificates.
GPU data needs NVIDIA hardware and drivers. For user units, logs and routes
use `journalctl --user`, `journalctl -u UNIT`, `incus monitor` and Caddy's API.
Historical per-process GPU data remains separate.

## Generic preview gateway

For a dedicated browser origin, use authorized SSH forwarding
`ssh -N -L 18081:GUEST_IP:APP_PORT neko7` and open http://localhost:18081/.
For client-side SOCKS use `ssh -N -D 127.0.0.1:1080 neko7`.

Reserve Caddy for short, supervised HTTP sessions with operator approval.
For less-trusted audiences use SSH. IP alone cannot identify ephemeral guests.
The gateway starts without routes on loopback TCP 18080. Its cgroup limits
targets to local and Incus lab addresses. Loopback access cannot authorize
upstreams. Keep the admin socket with root or the service account. Never
give agents route control or use this proxy for production authentication.
Verify instance identity and port. Substitute its IP and a unique name.

```sh
sudo incus list --project lab
sudo curl -fsS --unix-socket /run/neko7-preview/admin.sock http://localhost/config/apps/http/servers/preview/routes
jq -n --arg dial '10.77.41.42:8080' '{
  "@id":"example-preview",
  match:[{path:["/p/example/*"]}],
  handle:[{handler:"rewrite",strip_path_prefix:"/p/example"},
          {handler:"reverse_proxy",upstreams:[{dial:$dial}]}]
}' | sudo curl -fsS --unix-socket /run/neko7-preview/admin.sock \
  -X PUT -H 'Content-Type: application/json' --data-binary @- \
  http://localhost/config/apps/http/servers/preview/routes/0
curl -fsS http://127.0.0.1:18080/p/example/
```

Use one operator writer. For concurrent edits use `ETag` and `If-Match`.
Prefix stripping can break root-relative assets, cookies, absolute WebSocket
paths and redirects without app base-path support. Paths share one origin.
Never mix mutually untrusted credentialed previews. Isolate profiles or
origins. Prefer SSH forwarding for arbitrary apps.
Without explicit approval use SSH only. Check `tailscale serve status --json`
and Tailnet ACL before pointing an approved unused Serve HTTPS port
(example 8446) at http://127.0.0.1:18080. Preserve existing routes. Never enable Funnel.

Remove the route before destroying the instance or reusing its address.
```sh
sudo curl -fsS --unix-socket /run/neko7-preview/admin.sock -X DELETE http://localhost/id/example-preview
```
If identity becomes uncertain, stop sharing immediately. After uncertain
lifecycle events restart the gateway before sharing again. Restart clears
all routes. Unmatched requests return HTTP 404. Check Caddy directly.
There is no automatic publication, TTL, separate registry or cross-origin guarantee.

## Personal data workloads (independent Incus VM artifacts)

Syncthing and Immich have separate pinned build-only outputs and standalone
service tests. Immich shares nixos-unstable and keeps PostgreSQL 17.
List with `just compute images`. Build with `just realise neko7-syncthing-image`
and `just realise neko7-immich-image`. Until exact-image lifecycle and hardware
checks pass, defer real-data imports and launches, identity enrollment, VM
updates, backups and restores. No live migration or publication is approved.

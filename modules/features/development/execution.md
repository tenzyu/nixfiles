# Execution capability contract

| Need | Native execution interface | Live discovery |
| --- | --- | --- |
| finite job in current authority | systemd-run --user --wait --collect | systemctl --user status; systemd-cgtop |
| reproducible shell/build | nix develop; nix build | nix flake show; nix config show |
| interactive isolated Linux container | incus launch IMAGE lab:NAME --ephemeral | incus remote list; incus list lab:; incus image list lab: |
| distinct kernel / machine | Not admitted by this configuration. Use repository-owned NixOS tests. | nix flake show |
| guest login / file exchange | incus exec lab:NAME -- COMMAND; incus file push | incus info lab:NAME |
| reproducible multi-machine topology | repository-owned NixOS test | nix flake show; nix build -L .#checks.x86_64-linux.NAME |
| OCI application | existing rootless docker | docker info; docker context ls |
| HTTP preview | SSH local forward; operator-approved private Caddy route | incus list lab:; ss -ltn (local) |
| host resource pressure | /proc/pressure/{cpu,memory,io}; free; df | systemd-cgtop |
| operator telemetry | loopback Grafana on 13000, Prometheus 9090 | ssh local forwarding; no public listener |

Check permissions with the current identity. Obtain explicit approval before you use `sudo`, request admin certificates, alter Tailnet routes, start public tunnels, modify real data, or deploy permanent services. Incus deletes an ephemeral instance when it stops. Export required results first. The operator must authorize preview endpoint publication separately from VM creation. Shared lab credentials are not per-agent isolation. Do not assume GPU or physical-device access.

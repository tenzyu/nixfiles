# Service layout and account helpers

[Service layout](../../lib/service-layout.nix) · [Path and identity tests](../../tests/framework/shared.nix)

Use `mkStaticServiceAccount` to declare identical host and container UID/GID values. NixOS containers have to agree on ownership for writable
bind mounts. **Do not enable private-user remapping without a separate
UID mapping test.**

- Symlinks and mount boundaries affect paths at runtime.
  Validate using `realpath`, `findmnt`, UID/GID, and permissions *before*
  copying data or switching services.
- Two services must not share a data root unless an explicit agreement defines how they share it.
- Never change a running service's UID or ownership recursively during
  activation.

Run `nix build -L --no-link .#checks.x86_64-linux.framework` and the repository's focused host evaluation
workflow. See upstream
[NixOS module system](https://nixos.org/manual/nixos/stable/#sec-writing-modules)
and [systemd.exec](https://www.freedesktop.org/software/systemd/man/latest/systemd.exec.html).

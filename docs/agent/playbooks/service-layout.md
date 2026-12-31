# Map service accounts across bind mounts

1. Use [mkStaticServiceAccount](../../../public/lib/service-layout.nix) for matching host and container UIDs and GIDs on writable mounts. Test UID mapping separately before enabling private users.
2. Before copying data or switching services, check `realpath`, `findmnt`, numeric ownership and permissions. Share a data root only under an explicit agreement. Never change a running service's UID or recursively change ownership during activation.
3. Run `just check framework` for [path and identity tests](../../../modules/checks/_framework/shared.nix). [Inspect the target host](inspect.md).

See the [NixOS module system](https://nixos.org/manual/nixos/stable/#sec-writing-modules) and [systemd.exec](https://www.freedesktop.org/software/systemd/man/latest/systemd.exec.html).

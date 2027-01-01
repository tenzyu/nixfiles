# Instance operations for admitted containers

Nix manages releases. Incus manages instances and mutable state. After the operator approves and activates the neko7 configuration, run these commands:

```sh
just
just compute images
just compute status
```

For an ephemeral container, enroll a restricted client first. Check [project limits](compute-host.md) with the operator. Allocation limits do not reserve resources or cap storage. The operator default project remains trusted.

```sh
just lab images debian/13
just lab launch experiment
just lab list
just lab exec experiment sh
```

Export results before running `just lab stop experiment`. Stopping deletes the container.

Syncthing and Immich are **build-only**. Use a sandboxed builder with `kvm`. A qcow2 check cannot establish safe VM launch, persistence, backup, updates, restore or retirement. Keep real data out. See [platform operations](compute-platform-operations.md) and [workload releases](workload-releases.md).

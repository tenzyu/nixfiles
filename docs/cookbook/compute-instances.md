# Instance operations for admitted containers

Nix manages releases. Incus manages instances and mutable state. After the operator approves and activates the neko7 configuration, run these commands:

```sh
just
just images
just status
just instances
```

For an ephemeral container, enroll a restricted client first. Check [project limits](compute-host.md) with the operator. Allocation limits do not reserve resources or cap storage. The operator default project remains trusted.

```sh
just lab experiment
```

Export results before running `just lab-stop experiment`. Stopping deletes the container.

Syncthing and Immich image/system outputs are **build-only candidates**. The pinned Incus repart builder is executed through the native Nixpkgs KVM build environment: a builder needs the `kvm` system feature, and the Nix sandbox remains enabled. The package checks the actual qcow2 structure before publishing the image link. The guest system derivations and metadata are independent of the build environment. Standalone service tests and image builds are not exact-image lifecycle proof. VM launch, persistent creation, backup, update, restore, and retirement procedures require further evidence. No real-data operation is admitted here. See [compute platform](compute-host.md), [platform operations](compute-platform-operations.md) and [workload releases](workload-releases.md).

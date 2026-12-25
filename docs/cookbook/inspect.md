# Read-only inspection

Run these commands from the checkout in the active direnv shell:

```sh
just revision
just inspect
just hosts
just value neko7 system.build.toplevel.drvPath
just origins neko5 services.openssh.enable
just features
```

Read effective values from `config`. Find the locations of surviving definitions in `options.<path>.definitionsWithLocations`. Native priority merging does not expose discarded definitions as current provenance. `nix repl` and nixd provide interactive exploration.

See the [focused validation commands](ci-validation.md). No command here activates a host or moves data. `nixos-rebuild test` activates units and is not an inspection command. Stop on evaluation, build or permission failure.

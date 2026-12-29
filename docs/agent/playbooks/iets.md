# iets: alternative Nix evaluation client

Compare derivation identities before switching evaluators. The `iets` client uses its own pinned inputs.
See [upstream divergences](https://github.com/numtide/iets/blob/v0.4.1/docs/reference/divergences.md).

## Usage

From a local checkout with a complete lock:

```sh
iets version
iets eval --readonly-mode --raw --workers 4 .#nixosConfigurations.neko5.config.system.build.toplevel.drvPath
iets eval --readonly-mode --json --timings .#nixosConfigurations.neko5.config.system.stateVersion
just value neko5 system.build.toplevel.drvPath
```

First use may fetch or hash inputs. Compare repeated warm runs separately from `--no-cache`. Check derivation parity before comparing timings.

On NixOS, run `iets build --builder daemon .#checks.x86_64-linux.host-policy` and `just check iets-smoke`. On neko7 MCP use only `iets eval --readonly-mode`. Never attach the host daemon or disable sandboxing. Use `just update` and the [operator commands](../../human/cookbook/operator-interface.md) for updates and activation.

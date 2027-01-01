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

## Check evaluation on neko7

Use `just eval-checks` for individual check paths and `just check` to build the aggregate.
For the local agent-harness Git input, `nix flake prefetch --json --inputs-from . flake:agent-harness` fetches the pinned revision into the Nix store. Both iets runs use that path and the locked content hash through a temporary `--reference-lock-file`. The checkout keeps its Git lock.
Recheck parity against native Nix when changing the pin.

At `081ae774`, Nix 2.35.6 and iets 0.4.1 agreed on all three system paths,
66 packages and 87 checks, including deferred checks and validation. With
locked inputs cached, offline evaluation, IFD disabled and 13/15 GiB
soft/hard limits with swap disabled, native checks took 166.116 s
(9.03 GiB peak RSS). Serial framework, remaining and validation evaluations
took 92.115 s cold (10.54 GiB peak) and 0.213 s on tracing-cache hits.
Unsplit checks exceeded the soft limit with both one and four workers and
were stopped after 170 s.

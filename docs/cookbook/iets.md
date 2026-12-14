# iets: alternative Nix evaluation client

The opt-in `iets` feature installs the pinned upstream client on neko5,
neko6 and neko7. Its upstream nixpkgs and Crane inputs remain independent
for the existing signed Numtide binary cache. The MCP runtime exposes
the same binary in its isolated store.

The client does not replace `nix.package`, the daemon, direnv, nh,
remote-builder scheduling or CI validation. The reference evaluator is
Nix 2.36.0, so check actual derivation identity before relying on parity.
See [upstream divergences](https://github.com/numtide/iets/blob/v0.4.1/docs/reference/divergences.md).

## Usage

From a local checkout with a complete lock:

```sh
iets version
iets eval --readonly-mode --raw --workers 4 .#nixosConfigurations.neko5.config.system.build.toplevel.drvPath
iets eval --readonly-mode --json --timings .#nixosConfigurations.neko5.config.system.stateVersion
nix eval --raw .#nixosConfigurations.neko5.config.system.build.toplevel.drvPath
```

The first evaluation may fetch or hash inputs. A locked flake and matching
store paths allow reuse. Use `--no-cache` to test cold evaluator work,
and compare repeated warm runs separately. A timing win is not proof of
derivation parity.

On a normal NixOS host, `iets build --builder daemon .#checks.x86_64-linux.host-policy`
uses the existing daemon. On neko7 MCP, there is no daemon in the
hermetic root: use `neko7-exec submit -- iets eval --readonly-mode ...`
for evaluation, and `neko7-build submit` for actual builds.
Never disable the existing sandbox or connect the host daemon to MCP
for this client. Use `just update` for flake updates and the [operator interface](operator-interface.md) for system activation.

The native smoke check is `nix build --no-link .#checks.x86_64-linux.iets-smoke`.

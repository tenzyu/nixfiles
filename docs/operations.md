# Change, inspect and verify


## Change a host's explicit feature selection

1. **Read the current host selection.** Open `modules/00-hosts/<host>/configuration.nix`. Check whether the system or the named user selects the feature. Preserve the existing typed host and user feature interface.
2. **Trace native effects.** Find the registered implementation under `modules/50-features/`. Check conditional contributions under `modules/60-integrations/`. Check the locked nixpkgs/Home Manager option before adding helper code.
3. **Change the file responsible for the setting.** Host files select features. Feature files implement settings. Integrations define cross-feature rules. No global `allowUnfree` shortcut, opaque bundles or competing module merge DSL.
4. **Check before requesting activation.** Use the [inspection commands](#read-only-inspection), the affected framework tests and the [native CI checks](#validation). Compare the evaluated native options and `.drv` changes. Record failing and skipped gates separately.
5. **Request approval for operational effects.** Explicitly identify restarts, data movement, credentials, public access and rollback preconditions. Obtain approval before you run `nixos-rebuild test` or `nixos-rebuild switch`. A generation rollback does not restore mutable data.

The precise projection semantics are in [Architecture](architecture.md#architecture); permanent non-goals and acceptance constraints in [Decisions](architecture.md#configuration-decisions).

## Read-only inspection

Run these commands from the checkout in the active direnv shell:

```sh
git rev-parse HEAD
nix flake show
nix eval .#nixosConfigurations --apply builtins.attrNames --json
nix eval --raw .#nixosConfigurations.neko7.config.system.build.toplevel.drvPath
nix eval --json .#nixosConfigurations.neko5.options.services.openssh.enable.definitionsWithLocations --apply 'map (d: d.file)'
rg -n 'flake.modules.(nixos|homeManager).ssh' modules
```

Read effective values from `config`. Find the locations of surviving definitions in `options.<path>.definitionsWithLocations`. Native priority merging does not expose discarded definitions as current provenance. `nix repl` and nixd provide interactive exploration. The historical feature-trace CLI is archived.

```sh
nix build -L --no-link .#checks.x86_64-linux.validation
```

See the [focused validation commands](#validation). No command here activates a host or moves data. `nixos-rebuild test` activates units and is not an inspection command. Stop on evaluation, build or permission failure.

## Native operator interface

To open the operator menu or run a recipe, use these commands in the nixfiles checkout:

~~~sh
nix run .#operator
nix run .#operator -- --list
nix run .#operator -- features
nix run .#operator -- store-summary
~~~

The operator uses upstream `just` to run recipes and `fzf` to select entries. The menu is not a
daemon, state database, service orchestrator or second configuration system.
The existing nixpkgs input pins both tools. The operator needs no new input or runtime language. Direct native commands remain available.

### Feature navigation

Select any evaluated system or Home Manager feature across configured hosts,
users and standalone configurations. Rows show effective state, not live
activation. To read the evaluated feature data as JSON, run:

~~~sh
nix eval --json .#operator.features
nix eval --json .#operator.origins.nixos.neko5.system.jay
nix eval --json .#operator.origins.nixos.neko5.home.tenzyu.jay
~~~

The selection menu distinguishes:

- **Selection:** actual files defining a concrete host/user seed (including
  direct embedded Home Manager feature overrides).
- **Registration:** actual files registering the feature, including conditional
  integrations; a registration is not proof that its effects are active.
- **Effective:** repository-owned files from native surviving option
  definitions. Synthetic/default and upstream locations are reported but are
  not opened as editable files.

The evaluator forces only the native definition locations for the selected scope. Embedded Home Manager
metadata is read through an evaluation-only module extension, not a change to
the deployed configuration. File-level source locations are native module
metadata; rg offers line candidates in those files, not a fabricated exact
AST location. If no matching line exists, the editor opens the actual file
at line 1. Cancel safely at any selector. The selector uses the vi-compatible editor from `NIXFILES_EDITOR`, `VISUAL`, or `EDITOR`, or falls back to `nvim`. It runs a single executable without shell evaluation.
The feature browser never edits store or external paths. Use nix-inspect for full
native value exploration and nixd for language-server navigation.

### Nix store

Store summary, native roots, and dead-path browsing are read-only.
The store-clean recipe shows the native dead-path snapshot, requires a local
terminal and exact GC confirmation, verifies current/booted/profile
agreement before and after the preview, and calls only local-daemon native
GC through sudo. It never retires generations, removes GC roots, or invents
a reclaimed-space estimate. Nix rechecks actual liveness. Opening the menu or running CI does not perform GC. See [store maintenance](#nix-store-maintenance).

### Other native ports

| Recipe | Delegated operation |
| --- | --- |
| inspect | nix-inspect from the pinned nixpkgs |
| generations | nix-env native generation inventory |
| generation-diff | nvd closure comparison |
| closure-why | native requisites + fzf + nix why-depends |
| failed-services / failed-user-services / journal | systemctl / journalctl |
| images / instances | existing root justfile compute recipes |

No new remote execution, restart, activation, or deployment command is
introduced. Incus inventory retains the existing explicit privilege boundary.

### Design boundaries

Feature inventory and source identity are the Nixfiles supporting subdomain
(tools/operator/feature-inventory.nix); GC admission is the local operator
policy (tools/operator/store-policy.sh). UI adapters under tools/operator
compose native commands without duplicating their algorithms. There is no
compatibility wrapper for the retired Framework CLI. Add a recipe instead
of a new parser when a native command already covers a use case. Prefer a
packaged upstream UI when it satisfies the same safety contract.
NH's ordinary cleanup also manages generations/roots; this interface
does not delegate generation deletion to it.

Validation:
~~~sh
nix build -L --no-link .#checks.x86_64-linux.operator-interface
~~~
The check evaluates real feature source metadata and both NixOS/HM scopes,
builds the shell entry points, verifies just recipes and tests GC admission
without performing GC. Interactive editor/TUI and actual daemon behavior
remain operator acceptance, not implied by a successful derivation.

## Nix store maintenance

Nix owns store reachability and garbage collection. The `nix` feature enables native automatic GC with `--delete-older-than 7d`. This retires generations older than the configured age under Nix's own retention rules before collecting unreachable store paths. The operator's manual GC command does not prune generations.

Run these read-only inventory commands:

```sh
readlink -f /run/current-system /run/booted-system /nix/var/nix/profiles/system
nix-store --gc --print-roots
nix-store --gc --print-dead
nix path-info -Sh /run/current-system
df -h /nix/store
```

Nix determines which store paths are live. Do not infer available disk space from closure size. Do not delete live paths, remove arbitrary GC roots, or use `--ignore-liveness`. Run `nix run .#operator -- store-clean` for explicit manual GC. It requires an interactive terminal, checks that the current, booted and system profile generations agree, displays native dead paths, requires typing `GC`, and rechecks the generation before calling the daemon through sudo. Nix re-evaluates reachability at execution. This command retains existing roots and generations; it does not disable the independent automatic GC policy. Do not use blanket `nix-collect-garbage -d` as routine maintenance.

Review each build result symlink in its project. Obtain separate approval before deletion. Do not manually prune generations while system references disagree. See [native Nix GC manual](https://releases.nixos.org/nix/nix-2.36.0/manual/package-management/garbage-collection.html) and the [historical cleanup implementation](https://github.com/tenzyu/nixfiles/blob/50c01ab9271400d149c93593fa4c3e9cba47332f/docs/archive/README.md).

## Validation

Local operators and GitHub Actions build the same `checks.x86_64-linux` derivations.

Use a local checkout on neko7 for focused checks: `neko7-build submit .#checks.x86_64-linux.<name>`. Retrieve its status and logs before accepting the result. Keep the queued checkout unchanged. Use implementation PRs for review; do not publish verification-only refs. When integration is authorized, run aggregate CI on the actual `develop` tree. See [MCP](remote-development.md#neko7-remote-mcp) for job recovery.

| Evidence | Native command |
| --- | --- |
| Typed adapter and pure Nix functions | `nix build -L --no-link .#checks.x86_64-linux.framework` |
| Host evaluation, trust, desktop policy | `nix build -L --no-link .#checks.x86_64-linux.host-policy` |
| Built desktop packages, clipboard, T3 Serve | `nix build -L --no-link .#checks.x86_64-linux.desktop-packages .#checks.x86_64-linux.clipboard .#checks.x86_64-linux.t3-serve` |
| Local Markdown links | `nix build -L --no-link .#checks.x86_64-linux.docs` |
| Aggregate validation (all focused checks) | `nix build -L --keep-going --no-link --option allow-import-from-derivation false .#checks.x86_64-linux.validation` |
| Home migration recovery (disposable machine) | `nix build -L --no-link .#checks.x86_64-linux.home-migration` |
| Compute integration | See [compute host](compute.md#operate-the-personal-compute-platform) and `checks.x86_64-linux` |

Nix derivation dependencies and substitution replace source-diff-based test selection. Use the same checks at different admission boundaries:

| Boundary | Evidence due |
| --- | --- |
| Local change | Relevant native check on neko7; no verification-only remote ref |
| PR to develop (or another feature branch) | Aggregate validation |
| Push to develop | Aggregate validation, stateful Home Manager/MCP VM checks, compute integration |
| PR to main or push to main | Same integration evidence on that candidate |
| On demand | Dispatch either workflow on the selected ref; use the relevant native check locally for earlier feedback |

A PR that changes a privilege boundary, state migration, workload lifecycle or VM behavior needs relevant integration evidence before merge; run that check on the local candidate or dispatch the workflow. A skipped or absent job is deferred evidence, not a pass. A dispatch on a feature branch checks its head, not the PR merge commit. Verify the actual integrated tree on develop before promoting or activating it.

Each workflow cancels superseded runs for the same event and ref; a manual audit does not cancel a push or PR run. No source-path selector is needed. Never interpret a substituted check as a fresh hardware measurement. NixOS machine tests use native `runNixOSTest`; `nix flake check` runs all declared checks when requested. Evaluation does not build, boot or activate a system.

When you set `cache_strict=true` in GitHub Actions, the workflow runs the signed SplitCast cache copy audit. The audit verifies the pinned outputs and closure in an isolated store. It does not test the live neko7 daemon. The source-owned substituter and signing key are scoped to the enabled consumer role. No external cache availability probe is an ordinary PR gate; `checks.x86_64-linux.splitcast-cache-cli` checks syntax, help and rejection of invalid arguments offline.

Add regression tests for local behavior or privilege contracts not covered upstream.

### Catppuccin source updates

The Firefox, Starship and palette assets are snapshots of the locked upstream
package outputs. Evaluation reads these source files instead of realizing theme
derivations. Other Catppuccin sources retain their upstream identities.

After updating the Catppuccin input or its internal nixpkgs input, run
`bash scripts/desktop/refresh-catppuccin-assets.sh` on x86_64-linux and review
and stage `assets/catppuccin/` together with `flake.lock`. The module rejects
a snapshot whose source hashes do not match the lock. The refresh may compile
Whiskers once; normal evaluation does not run the refresh. The ordinary
validation gate forbids import from derivation, not normal build dependencies.

## Evidence

| Claim | Required proof |
| --- | --- |
| Declared | Commit, file, option, condition |
| Evaluated | Target and successful evaluation |
| Built | Derivation, output and build receipt |
| Tested | Revision, environment, expected and actual result |
| Observed | Host, running generation, timestamp, unit or functional result |
| Accepted | Required outcomes, regression checks and recovery evidence |

A build does not prove activation. A fixture does not prove physical hardware behavior. A past observation does not establish current state. Approval is independent of all evidence classes.

Keep failed runs and contradictory observations at immutable links. Mark untested behavior as unknown. See [agent instructions](../AGENTS.md).

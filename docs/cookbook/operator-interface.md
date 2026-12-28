# Nixfiles commands

Run `just` in the checkout to list commands. Use `just --choose` to select a recipe with fzf. Run recipes with required arguments directly.

~~~sh
just features
just store-summary
just plan
just build
~~~

Each build keeps a private GC root through verification and activation.
The checkout’s `result` points to the last published output. Another build
can replace it, so use the exact path printed by your build. Keep a separate
GC root for work that must outlive subsequent builds.

Switch, boot and generation pruning share the host’s system profile lock
across checkouts. A conflict stops the operation before it changes the
profile. Direct NH and Nix commands outside these adapters do not take this lock.

## Live build observation

The native stderr journal is the exact source of diagnostic and HTTP transfer
evidence. ROM receives a bounded presentation projection: consecutive
cumulative Nix progress snapshots may replace earlier unsent snapshots for the
same activity ID. Structural events, diagnostics, phase changes, unknown
records and the last snapshot before each ordering barrier are not conflated.
A frozen or crashed renderer cannot stall native store operations; its
projection is retired for that phase only, with the cause reported and the raw
journal retained. A subsequent phase starts a fresh monitor.

The optional remote telemetry publisher owns no terminal output. ROM reads
its replaceable, phase-scoped status file; a missing or stale snapshot does
not retire the DAG. The import phase does not inherit the remote footer.
Interactive profiles include per-phase projection state, retirement reason,
received/conflated event counts and peak pending bytes. The profiler does
not interpret renderer retirement as native failure.
One ROM owns the terminal frame at a time; formatted live log rows end at column zero under either ONLCR
setting. ROM adds CR only when the TTY does not perform LF translation,
without changing shared terminal modes.

## Switch profiling

Interactive builds and switches print elapsed seconds per executed phase.
`auth` separates remote and import sudo prompts from the work. `root` includes
the optional builder retention request. NH prompts count toward activation.

Use `just switch --profile` (iets) or `just switch nix --profile`.
The actual switch runs once, using the same route, activation and terminal
presentation as an ordinary switch. A timing summary is printed to stderr
and a versioned JSON report is stored under
`${XDG_STATE_HOME:-$HOME/.local/state}/nixfiles/operator/profile-*/profile.json`.
Each invocation owns a private directory; failures and interruptions retain
a partial report with the original exit status. No persistent sampler or
extra build is started.

The remote route measures evaluation, remote realisation, closure import,
GC root registration, and activation. The local route combines evaluation
and realisation in the native build phase. Skipped remote/import phases
are reported explicitly. The existing native command boundaries provide
nested step durations; sudo prompt wait on the remote/import route is a
subset of its phase, not an additive duration. NH activation includes any
elevation wait and is not decomposed into systemd units. Unattributed
time includes startup, monitor bootstrap, gaps and shutdown of the
execution adapter. Time is measured from Linux boot uptime (10 ms
resolution), not wall-clock calendar time. CPU busy/iowait and PSI some-stall deltas are aggregate
local host counters; they do not attribute usage to Nix or to the remote
builder. The largest time bucket is a latency candidate, not proof
of a resource bottleneck. Existing interactive remote telemetry still
reports remote host and observed Nix HTTP rates separately; when available,
its existing observations are also included in the JSON. Non-interactive
execution does not start the interactive remote telemetry sidecar.

## Lock updates

Use `just update` or `just update nixpkgs home-manager`. The recipe reuses
the authenticated GitHub CLI token for this invocation, preserves explicit
GitHub access-token configuration and does not write credentials or
activate. If login is missing, run `gh auth login --hostname github.com`.
Do not dump process environments or Nix configuration during an update.

## Feature navigation

Select any evaluated system or Home Manager feature across configured hosts,
users and standalone configurations. Rows show effective state, not live
activation. To read the evaluated feature data as JSON, run:

~~~sh
just feature-data
just feature-data origins.nixos.neko5.system.jay
just feature-data origins.nixos.neko5.home.tenzyu.jay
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

## Nix store

Store summary, native roots, and dead-path browsing are read-only.
Use `just store-clean` for dead paths only. Use `just store-clean all` to
also expire the caller's iets caches, retire old profile generations and
deduplicate the store. Both require interactive confirmation and check
current, booted and profile agreement twice. Review the rollback implications
in [store maintenance](nix-store-clean.md).

## Discover available operations

The [justfile](../../justfile) lists argument defaults. Run `just validation-plan` to see which checks run by default and which require an explicit request.

The `remote-realise` recipe uses the existing restricted SSH-NG builder
to realise a derivation DAG remotely and import its runtime closure.
It never activates a generation. See [whole-DAG realisation](nix-remote-realisation.md).
Incus inventory retains the existing explicit privilege boundary.

## Design boundaries

[Operator tools](../../tools/operator/) own the feature inventory, GC policy,
CLI adapters and their checks. Nix resolves definitions and package inputs.
Scripts handle interaction and runtime failures. Add a recipe instead
of a new parser when a native command already covers a use case. Prefer a
packaged upstream UI when it satisfies the same safety contract.
Only the explicit all mode delegates generation pruning to NH. Project roots remain under operator control.

Run the checks for the behavior you changed.

| Command | Coverage |
| --- | --- |
| `just check inspection` | NixOS and Home Manager feature origins, browser selection, graph, impact, diff and retirement |
| `just check operator-recipes` | Recipe discovery, lifecycle commands and update arguments |
| `just check kernel-recipes` | Kernel commands and invalid target handling |
| `just check workload-images` | Image names from the workload plan |
| `just check store-gc` | Generation agreement, terminal confirmation and cleanup commands with a temporary profile and command doubles |
| `just check operator-substitution` | SSH-NG loopback, signature rejection, parallel transfers and native log replay through ROM |
| `just check operator-interface` | Concurrent builds, activation and GC lock contention, remote realization and ROM terminal output |

The checks use disposable fixtures. Live editor interaction, daemon operations
and activation need separate verification.

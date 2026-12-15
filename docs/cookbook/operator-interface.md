# Native operator interface

To open the operator menu or run a recipe, use these commands in the nixfiles checkout:

~~~sh
nix run .#operator
nix run .#operator -- --list
nix run .#operator -- features
nix run .#operator -- store-summary
~~~

The operator uses upstream `just` to run recipes and `fzf` to select entries. The menu is not a
daemon, state database, service orchestrator or second configuration system.
The existing nixpkgs input pins both tools. The menu itself needs no new evaluator or state database. System lifecycle presentation delegates native activities to ROM through a bounded, optional projection of the native journal. The renderer never owns the native producer's stderr pipe or its exit status. Direct native commands remain available.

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

## Nix store

Store summary, native roots, and dead-path browsing are read-only.
The store-clean recipe shows the native dead-path snapshot, requires a local
terminal and exact GC confirmation, verifies current/booted/profile
agreement before and after the preview, and calls only local-daemon native
GC through sudo. It never retires generations, removes GC roots, or invents
a reclaimed-space estimate. Nix rechecks actual liveness. Opening the menu or running CI does not perform GC. See [store maintenance](nix-store-clean.md).

## Discover available operations

Use `nix run .#operator -- --list` for the current native operation catalog. Recipe names, descriptions and argument defaults come from the actual [operator justfile](../../tools/operator/justfile), not an independent table. The `validation-plan` recipe exposes the actual focused/deferred Nix check membership.

The `remote-realise` recipe uses the existing restricted SSH-NG builder
to realise a derivation DAG remotely and import its runtime closure.
It never activates a generation. See [whole-DAG realisation](nix-remote-realisation.md).
Incus inventory retains the existing explicit privilege boundary.

## Design boundaries

Feature inventory and source identity are the Nixfiles supporting subdomain
(lib/operator/feature-inventory.nix); GC admission is the local operator
policy (lib/operator/store-policy.sh). UI adapters under tools/operator
compose native commands without duplicating their algorithms. Add a recipe instead
of a new parser when a native command already covers a use case. Prefer a
packaged upstream UI when it satisfies the same safety contract.
NH's ordinary cleanup also manages generations/roots; this interface
does not delegate generation deletion to it.

Validation:
~~~sh
nix build -L --no-link .#checks.x86_64-linux.operator-interface
~~~
The check evaluates real feature source metadata and both NixOS/HM scopes,
builds the shell entry points, verifies just recipes, tests exclusive result ownership across both realization entrypoints and tests GC admission without performing GC. Interactive editor/TUI and actual daemon behavior
remain operator acceptance, not implied by a successful derivation.

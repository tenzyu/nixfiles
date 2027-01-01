# Nixfiles commands

Start in the checkout. Run `just` for tasks, `just t3` for a group, and
`just help` for the full tree. Use `just --list t3` for scriptable help or
`just --dump --dump-format json` for machine-readable signatures.
Use `just help t3 update` or `just --dry-run t3 update` to inspect the command without running it.
Run one operation per invocation. Agents can enforce this with `just --one`.

| Task | Start here |
| --- | --- |
| Host, boot or lock changes | `just plan`, `just build`, `just update INPUT` |
| Independent software generations | [T3, Minecraft and SplitCast](workload-releases.md) · [Harness](t3code-neko7.md#harness-releases) |
| Guests and services | `just status`, `just lab`, `just minecraft`, `just mcp` |
| Store, desktop and signed cache | `just store`, `just desktop`, `just cache` |
| Definitions and verification | `just impact FEATURE`, `just validation-plan`, `just check NAME` |

Use the linked recovery procedures for interrupted jobs and uncertain state.
Get separate authorization before live changes. Keep a second session for
operations that can disconnect you.

## Command migration

Replace the first hyphen with a space, e.g. `just t3 info`, `just cache plan`
and `just store clean all`. Use `just store generations`, `just store diff`,
`just store closure`, `just store why`, `just cache test` and
`just failed-services user`. The operator inventory is part of `just status`.
Use `just lab launch NAME` and `just lab stop NAME` for ephemeral guests.
Use `just desktop bindings`, `just desktop jay`, `just desktop portal` and
`just desktop wakeups` for shortcuts, Jay activity, method headers and wakeups.

## Inspect a checkout

~~~sh
just features
just store summary
just plan
just build
~~~

Use the printed path. Later builds can replace `result`, the latest published
output. The private GC root lasts through verification and activation.
Keep a separate root for longer use.

Switch, boot and generation pruning lock the host profile across checkouts.
Conflicts leave it unchanged. Direct NH and Nix bypass the lock.

## Live build observation

For exact diagnostics and HTTP evidence, read the [native stderr journal](nix-remote-realisation.md#remote-host-telemetry).
If ROM stalls or crashes, the adapter reports why, retains the journal and
restarts monitoring next phase. Display loss alone cannot block or fail builds.

Interactive profiles show each phase's display state, retirement reason,
received and conflated counts and peak pending bytes. ROM can combine
consecutive pending cumulative snapshots per activity, preserving the last
before each ordering barrier and all other events.

ROM preserves terminal modes. Missing or stale telemetry leaves the graph
intact. Import clears the remote footer.

## Switch profiling

After approval, run `just switch --profile` (iets) or `just switch nix --profile`.
Each profiles one normal switch without extra builds or persistent sampling.
For [local inputs](nix-remote-realisation.md#system-operations), add `--impure`
to either command, for example `just switch --impure --profile`.

Find timings on stderr and in private versioned JSON at
`${XDG_STATE_HOME:-$HOME/.local/state}/nixfiles/operator/profile-*/profile.json`.
Failures and interruptions preserve partial reports and exit status.

Interactive builds and switches show seconds per executed phase.

- Remote profiles separate evaluation, realisation, closure import, GC root
  registration and activation. Local builds combine evaluation and realisation.
  Reports flag skipped remote and import phases.
- Native timings nest within phases. Count remote and import sudo waits
  (`auth`) once. `root` includes optional retention. Activation includes NH
  prompts and elevation without systemd unit timings.
- Linux uptime resolves 10 ms. Unattributed time includes startup, monitor
  setup, gaps and shutdown. Investigate the longest phase first.
- CPU busy, iowait and PSI some-stall deltas cover the whole local host.
  They cannot isolate Nix or builder use. Only interactive runs sample
  telemetry. JSON separates remote host and Nix HTTP rates when available.

## Lock updates

Run `just update` or `just update nixpkgs wrappers`. If signed out, run
`gh auth login --hostname github.com`. Updates reuse CLI authentication once,
respect explicit GitHub tokens and neither write credentials nor activate.
Never dump environments or Nix configuration during updates.

## Feature navigation

Evaluated features cover NixOS hosts and their native user profiles. Rows cannot confirm activation. For JSON run

~~~sh
just feature-data
just feature-data origins.nixos.neko5.system.jay
just feature-data origins.nixos.neko5.home.tenzyu.jay
~~~

Choose which files to open. Cancel at any selector.

- **Selection** shows host and user declarations, including native profile overrides.
- **Registration** includes inactive conditional integrations.
- **Effective** opens surviving native definitions in repository files.
  Synthetic, default and upstream locations appear only as references.

Native metadata identifies files. rg estimates lines, defaulting to line 1.

Store and external paths stay closed. Set one vi-compatible executable via
`NIXFILES_EDITOR`, `VISUAL` or `EDITOR` in that order (default `nvim`).
No shell evaluates it. Use nix-inspect for full values and nixd for navigation.

## Native user profiles

NixOS installs each account’s packages under `/etc/profiles/per-user`.
The system unit `nixfiles-profile-<user>.service` waits for the account’s
mounts, then applies its configuration links as that user. Logind waits for
the same unit before starting the user manager, including for lingering
accounts on neko7.

On the first approved switch, links from a previous Home Manager generation
can be replaced at matching targets. If that generation’s files are still in
the store, obsolete links that still match it are retired too. A conflict
fails the service and reports the path in its journal. Preserve the entry,
inspect its ownership, and move it aside only after deciding which copy to
keep. Restart the profile service after resolving the conflict. If the user
manager cannot start, resolve the conflict from an existing administrator
session or the host’s recovery environment.

For an approved rollback to a Home Manager generation, retain that system
generation and its store closure. The native profile records its links in
`~/.local/state/nixfiles-profile/current.json`. On neko5 this journal survives
the root reset alongside preserved application directories. Before switching back, move
aside any links reported as collisions whose destinations still match that
record. Keep local files and application state in place. The earlier
generation recreates its own links. Use the [neko5 recovery procedure](neko5-recovery.md)
for storage and boot rollback.

## Nix store

Summary, roots and dead-path browsing are read-only. Review
[rollback implications](nix-store-clean.md). Both modes require interactive
confirmation and twice check that current, booted and profile generations agree.

- `just store clean` removes only dead paths.
- `just store clean all` also expires your iets caches, prunes old generations
  through NH and deduplicates the store. You control project roots in both modes.

## Discover available operations

Check the [justfile](../../../justfile) for defaults and `just validation-plan`
for default and opt-in checks. Incus inventory requires explicit privileges.
`remote-realise` builds the [whole DAG](nix-remote-realisation.md) on the
restricted SSH-NG builder and imports the runtime closure without activation.

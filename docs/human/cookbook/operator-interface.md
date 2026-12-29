# Nixfiles commands

In the checkout, list recipes with `just` or select via fzf with `just --choose`.
Run recipes requiring arguments directly.

~~~sh
just features
just store-summary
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

Run `just update` or `just update nixpkgs home-manager`. If signed out, run
`gh auth login --hostname github.com`. Updates reuse CLI authentication once,
respect explicit GitHub tokens and neither write credentials nor activate.
Never dump environments or Nix configuration during updates.

## Feature navigation

Evaluated system and Home Manager features cover hosts, users and standalone
configurations. Rows cannot confirm activation. For JSON run

~~~sh
just feature-data
just feature-data origins.nixos.neko5.system.jay
just feature-data origins.nixos.neko5.home.tenzyu.jay
~~~

Choose which files to open. Cancel at any selector.

- **Selection** shows host and user declarations, including embedded Home Manager overrides.
- **Registration** includes inactive conditional integrations.
- **Effective** opens surviving native definitions in repository files.
  Synthetic, default and upstream locations appear only as references.

Native metadata identifies files. rg estimates lines, defaulting to line 1.

Store and external paths stay closed. Set one vi-compatible executable via
`NIXFILES_EDITOR`, `VISUAL` or `EDITOR` in that order (default `nvim`).
No shell evaluates it. Use nix-inspect for full values and nixd for navigation.

## Nix store

Summary, roots and dead-path browsing are read-only. Review
[rollback implications](nix-store-clean.md). Both modes require interactive
confirmation and twice check that current, booted and profile generations agree.

- `just store-clean` removes only dead paths.
- `just store-clean all` also expires your iets caches, prunes old generations
  through NH and deduplicates the store. You control project roots in both modes.

## Discover available operations

Check the [justfile](../../../justfile) for defaults and `just validation-plan`
for default and opt-in checks. Incus inventory requires explicit privileges.
`remote-realise` builds the [whole DAG](nix-remote-realisation.md) on the
restricted SSH-NG builder and imports the runtime closure without activation.

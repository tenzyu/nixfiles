# Nix store maintenance

Automatic GC can retire old generations. The default manual GC leaves generations intact. Inspect the [Nix policy](../../modules/50-features/nix/nix.nix) before relying on a rollback window.

On neko5, boot clears `/tmp`, including temporary NH result links. Move files
you want to keep elsewhere before rebooting. GC can reclaim outputs after
their last root disappears.

On neko5, immediate store deduplication is disabled in favor of the native
scheduled optimiser (idle CPU and I/O priority). The GC and optimiser timers
do not catch up missed calendar runs after boot; a powered-off laptop can miss
a run. Use `systemctl list-timers nix-gc.timer nix-optimise.timer` to inspect
their schedule and the explicit maintenance procedure below when needed.
Other hosts retain the common Nix feature policy.

Run these read-only inventory commands:

```sh
just store-summary
just store-roots
just store-dead
```

## Choose the scope

Both commands require a terminal. The current, booted and system profile
targets must agree before preview and again after confirmation. Nix computes
reachability at collection time. The initial dead-path count excludes anything
still pinned by a profile or cache. Closure sizes cannot predict free space.

- `just store-clean` requires `GC` and runs local daemon GC through sudo.
  It leaves generations and cache roots intact.
- `just store-clean all` requires `GC ALL`. Review the NH profile plan and
  the caller's iets cache dry run first. NH can ask for sudo during preview.
  After confirmation, `iets cache gc --ttl 0` expires the caller's evaluator
  caches, including implicit build and shell roots. NH cleans old generations
  across profiles, retaining the newest and the selected generation, runs GC,
  then deduplicates files. This loses rollback options and can require fresh
  downloads and evaluation. Avoid concurrent builds or switches. A failure
  after the first removal cannot roll it back. Inspect again before retrying.

NH's general root and direnv cleanup are disabled. Explicit project links,
running processes and other users' caches can still keep packages live.
To trace a specific output, run `nix-store --query --roots /nix/store/…`
and use `nix why-depends ROOT OUTPUT` on the reported store targets.
On neko5, `build-gc-root = false` lets GC reclaim unlinked iets builds.
Use `--out-link result` for outputs you need to keep, as the local system
recipe does. Shell roots and the other hosts retain their defaults.

Do not delete live paths, remove arbitrary GC roots, use `--ignore-liveness`
or run blanket `nix-collect-garbage -d` as routine maintenance.

Review each build result symlink in its project. Obtain separate approval before deletion. Do not manually prune generations while system references disagree. See [native Nix GC manual](https://releases.nixos.org/nix/nix-2.36.0/manual/package-management/garbage-collection.html).

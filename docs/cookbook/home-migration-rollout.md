# Native HOME settings and recovery

Normal switches use native Home Manager collision checks and the existing
`hm-backup` policy. The custom pre-switch admission, activation guard and
migration runner are retired. Native XDG paths are unchanged by retirement.
No automatic movement, reconciliation or deletion of application data is performed.

Before the first activation of the retirement change, verify the actual
application paths against the evaluated configuration, check for unfinished
migration journals, and preserve any ambiguous copies. Do not activate if a
migration is in progress or if the application uses an unexpected route.
Home Manager's collision checks do not guarantee the safety of arbitrary
application data. Do not force links or overwrite backups to bypass a conflict.

For existing recovery records, keep the relevant old generation available
until recovery is complete. The [historical migration runner and runbook](https://github.com/tenzyu/nixfiles/tree/277b71cb1e208a1dc910a4580a5ea657dddd4f33/assets/home-layout) and
[pre-retirement rollout instructions](https://github.com/tenzyu/nixfiles/blob/277b71cb1e208a1dc910a4580a5ea657dddd4f33/docs/cookbook/home-migration-rollout.md)
are retained in Git. Use the matching historical generation and supervised
offline procedure for an unfinished migration, not an automatic new switch.
Preserve journals and data; a NixOS generation rollback does not undo moves.

For a new, necessary one-time move, use the application's native export/import
or a supervised no-overwrite move after backup, writer exclusion, and verification.
See [ADR-0003](../adr/0003-home-layout-reuse-first.md).

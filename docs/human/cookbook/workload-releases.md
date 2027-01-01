# Independent workload releases

The host owns the stable unit, credentials, network and device prerequisites. Native Nix profiles own application release pointers. Review [workload ownership](../../agent/memory/compute-host-design.md#independent-workload-releases).

| Workload | Artifact | Profile |
| --- | --- | --- |
| Minecraft | neko7-minecraft-system | /nix/var/nix/profiles/per-container/neko7-mc/system |
| T3 | neko7-t3-runtime | $XDG_STATE_HOME/nix/profiles/t3-runtime |
| SplitCast | neko7-splitcast-runtime | $XDG_STATE_HOME/nix/profiles/splitcast-production |

User profiles default to `~/.local/state/nix/profiles`. Before first activation, run `just t3 seed` and `just splitcast seed` as tenzyu on neko7. Each refuses an existing selection and leaves the service alone. Provision the initial root container profile as described below. Verify the target, state, identity and authorization. Never create a second writer or enroll another identity.

## Advance a release

Only the operator advances profiles. An Incus lab grant does not authorize host updates. Build the reviewed revision first. Keep the host declaration stable. Profile generations root outputs and allow software rollback. Never change a running writer's profile.

### Minecraft

In a separate approved session, [back up and verify Minecraft](minecraft-backup/README.md)
before changing the container. Exclude raw container operations. Check
`just minecraft diagnose` and `just minecraft generations`. For the first
installation, run `just minecraft seed` with approval before host activation.
It refuses an existing profile or active container.

Run `just minecraft deploy --backup-verified` after checking the archive. It
builds before locking and holds the root-owned lifecycle lock through stop,
profile selection, restart and guest inspection. Abort on contention, an
unresolved job guard or incomplete stop. Follow [lock-held recovery](minecraft-backup/README.md#diagnose-and-recover)
after any uncertain job. Keep the guard until the manager confirms the outcome.

Check guest version, Tailscale and player login. To revert after reviewing save compatibility, run `just minecraft rollback --backup-verified` and verify again. Save migrations can be irreversible. Restoring a verified backup requires explicit approval.

### T3

Use a separate SSH session as tenzyu on neko7. Use `--one` to reject a second recipe on the same line. Review `just revision`,
`just t3 info` and `just t3 generations`. Use `just realise neko7-t3-runtime` for a
build-only review. Back up mutable state before schema changes. After release
approval run `just --one t3 update`. It builds the locked runtime before stopping the
user unit, verifies a complete stop, selects the new generation and starts T3.
An identical store path skips the restart.

Check `just t3 status` and a provider turn. For failed acceptance, inspect
`just t3 generations` before `just --one t3 rollback`. Rollback selects the previous
generation, skipping deleted generations. A failed selection leaves T3 stopped.
Inspect the journal and profile before retrying. Use `just --one t3 stop` and
`just --one t3 start` around approved database recovery. Software rollback cannot
downgrade the database.

`just lock update nixpkgs` refreshes the pin in `flake.lock`. After review and
approval, `just switch` activates the host unit and prerequisites. Use
`just --one t3 update` to advance the existing T3 user profile. [Harness releases](t3code-neko7.md#harness-releases)
select hooks and the command catalog independently.

### SplitCast

As tenzyu on neko7, inspect `just splitcast generations` and run
`just splitcast update` for an approved revision. The command builds before
stopping the unit, changes the profile and reloads the user manager.
Keep the upstream migration gate. GPU and media tests and manual activation
require separate approval. After approval run `just splitcast start`. Use
`just splitcast stop` to stop production without changing generations. To revert,
run `just splitcast rollback` and inspect the profile again. Update and rollback
both leave production stopped.

## Verify the release

Verify the live service and its mutable state after an approved release. See [compute operations](compute-host.md) and [validation](../../agent/playbooks/ci-validation.md).

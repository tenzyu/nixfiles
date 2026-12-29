# Independent workload releases

The host owns the stable unit, credentials, network and device prerequisites. Native Nix profiles own application release pointers. Review [workload ownership](../../agent/memory/compute-host-design.md#independent-workload-releases).

| Workload | Artifact | Profile |
| --- | --- | --- |
| Minecraft | neko7-minecraft-system | /nix/var/nix/profiles/per-container/neko7-mc/system |
| T3 | neko7-t3-runtime | $XDG_STATE_HOME/nix/profiles/t3-runtime |
| SplitCast | neko7-splitcast-runtime | $XDG_STATE_HOME/nix/profiles/splitcast-production |

User profiles default to `~/.local/state/nix/profiles`. Before first activation, provision reviewed artifacts as the owning account with `nix-env --profile PATH --set OUTPUT`. Verify the target, state, identity and authorization. Never create a second writer or enroll another identity.

## Advance a release

Only the operator advances profiles. An Incus lab grant does not authorize host updates. Build the reviewed revision first. Keep the host declaration stable. Profile generations root outputs and allow software rollback. Never change a running writer's profile.

### Minecraft

In a separate approved session, [back up and verify Minecraft](minecraft-backup/README.md) before changing the container. Exclude other game and raw container operations. Build before locking.

```sh
candidate=$(just realise neko7-minecraft-system)
```

Require a clean `game diagnose minecraft`. Hold the root-owned lock throughout stop, update and restart. Abort on contention, unresolved guard or incomplete stop. Never clear an uncertain guard. Reconcile interrupted jobs with the manager before retrying.

```sh
sudo bash -euo pipefail -s -- "$candidate" <<'SH'
candidate=$1
profile=/nix/var/nix/profiles/per-container/neko7-mc/system
lock=/run/nixfiles-game-locks/minecraft.lock
test -x "$candidate/init"
test -f "$lock" && test ! -L "$lock"
exec 9<"$lock"
flock -n -x 9
test ! -e "$lock.job" && test ! -L "$lock.job"
systemctl stop container@neko7-mc.service
test "$(systemctl show -p ActiveState --value container@neko7-mc.service)" = inactive
test "$(systemctl show -p MainPID --value container@neko7-mc.service)" = 0
nix-env --profile "$profile" --set "$candidate"
systemctl start container@neko7-mc.service
nixos-container run neko7-mc -- readlink -e /run/current-system
SH
```

Check guest version, Tailscale and player login. On failure, reacquire the lock with the same guard and job checks, stop the machine, run `sudo nix-env --profile "$profile" --rollback`, restart and verify. Save migrations can be irreversible. Restoring a verified backup requires explicit approval.

### T3

Use an independent SSH session. Stop on any failed command. On failed acceptance, stop the unit, run `nix-env --profile "$profile" --rollback` and restart that unit. Schema changes may require application backup and recovery. Software rollback cannot downgrade the database.

```sh
candidate=$(just realise neko7-t3-runtime)
profile="${XDG_STATE_HOME:-$HOME/.local/state}/nix/profiles/t3-runtime"
systemctl --user stop t3code-neko7.service
nix-env --profile "$profile" --set "$candidate"
systemctl --user start t3code-neko7.service
```

### SplitCast

Stop any active unit, build and advance the pinned profile, then run `systemctl --user daemon-reload`. Keep the upstream migration gate. GPU and media tests and manual activation require separate approval. To revert, run `nix-env --profile "$profile" --rollback` and reload the user manager.

## Verify the release

Verify the live service and its mutable state after an approved release. See [compute operations](compute-host.md) and [validation](../../agent/playbooks/ci-validation.md).

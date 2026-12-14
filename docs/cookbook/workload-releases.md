# Independent workload releases

The host owns the stable unit, credentials, network and device prerequisites. Native Nix profiles own application release pointers. Review [workload ownership](compute-host-design.md#independent-workload-releases). Build the current develop artifact before changing its profile.

| Workload | Artifact | Profile |
| --- | --- | --- |
| Minecraft | neko7-minecraft-system | /nix/var/nix/profiles/per-container/neko7-mc/system |
| T3 | neko7-t3-runtime | $XDG_STATE_HOME/nix/profiles/t3-runtime |
| SplitCast | neko7-splitcast-runtime | $XDG_STATE_HOME/nix/profiles/splitcast-production |

The user profile directory defaults to ~/.local/state/nix/profiles. Provision required profile paths from the reviewed artifacts with native nix-env --profile PATH --set OUTPUT, under the appropriate account, before host activation. For an existing workload, use the release procedure below; do not advance an active writer's profile in place. Verify the profile target, persistent state, service identity and authorization before activation. Do not create a second writer or enroll another identity.

## Advance a release

Build the artifact from a reviewed revision before changing its profile. Native Nix profile generations provide a GC root and rollback. For an application version update, leave the host declaration unchanged.

Minecraft: coordinate the exclusive existing lifecycle lock and job guard throughout the stop/profile/start transaction. Take and verify a backup first; do not overlap with any game operator or raw container operation. Use the root-owned lock directory and do not clear an unconfirmed native job guard. Stop the entire container, confirm inactive, set the profile, start it and inspect the guest version, Tailscale connectivity and player login. Example commands below build before acquiring the existing lifecycle lock. Run the mutation block in a separate, approved operator session; a lock conflict, unresolved guard, failed stop or non-inactive machine aborts it. If interrupted during a native job, reconcile the manager state before retrying. Do not bypass the existing game operator's backup procedure:

```sh
candidate=$(nix build --no-link --print-out-paths .#neko7-minecraft-system)
# Only after a verified backup and a clean game diagnose result.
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

On failed acceptance, reacquire the same exclusive lifecycle lock (including guard and job-state checks), stop the machine, use `sudo nix-env --profile "$profile" --rollback`, restart and verify. Software rollback does not revert world data. A newer Minecraft version may migrate saves irreversibly. Restore an independently verified backup only with explicit approval.

T3: use an independent SSH session, stop the same user unit, advance its profile, then start that same unit. Roll back the profile and restart if the new server fails acceptance. A newer T3 database schema may require its own application backup/recovery; no automatic state downgrade.

```sh
candidate=$(nix build --no-link --print-out-paths .#neko7-t3-runtime)
profile="${XDG_STATE_HOME:-$HOME/.local/state}/nix/profiles/t3-runtime"
systemctl --user stop t3code-neko7.service
nix-env --profile "$profile" --set "$candidate"
systemctl --user start t3code-neko7.service
```

SplitCast: stop any active unit first, build the pinned profile, advance it, and run `systemctl --user daemon-reload`. This profile deliberately preserves the upstream migration gate and manual activation; do not start it merely because a build passed. Roll back using `nix-env --profile "$profile" --rollback` and daemon-reload. GPU/media parity and any future activation require separate authorization.

Native profile updates are performed by the operator, not automatically by arbitrary Coding Agents. The agent's dynamic Incus lab capability remains restricted. No custom lifecycle API is introduced.

Verify the live service and its mutable state after an approved release. See [compute operations](compute-host.md) and [validation](ci-validation.md).

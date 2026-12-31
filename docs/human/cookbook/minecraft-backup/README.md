# Back up Minecraft and recover failed operations

Use `game backup minecraft`. Before you run a backup, confirm that the container is running and the guest unit is readable. If the
unit is cleanly inactive, it stays inactive. If the unit is running, the
operator preflights the archive as the game UID and then stops the guest
unit. The operator verifies the stopped unit's job, status, cgroup and exit
record before starting the writer. If the container is inactive, the backup command cannot verify that guest writers have stopped. It refuses without starting the container.

Managed foreground operations share a nonblocking exclusive flock on the root-owned tmpfiles inode. Authorization precedes locking. Only the waiter holds the lock during guest admin commands. The guest receives no lock descriptor. The backup writer checks its inherited descriptor after `setpriv` drops to the game UID/GID without supplementary groups. Use declarative deployment for updates.

Only root or the game UID may own the backups directory and its canonical ancestors. Block group and other writes. Preserve `.safety.lock`. Publication syncs the verified private stage, links without replacement and syncs the directory. A same-second name collision fails. Check mode 0600, the `survival/` tree and regular `world/level.dat` data. Restore declarative settings through Nix.

The backup command prints the archive path before preflight or any service stop. Save that output to identify the archive after an interruption.
Only confirmed publication allows a previously running unit to resume.
If archive creation fails or publication remains uncertain, the backup command leaves the guest unit stopped. A failed resume is reported independently
of archive publication. Inspect the named archive and any retained stage
after an unknown outcome. Keep existing finals and the lock inode.

A [systemd job can outlive its client](#why-keep-the-guard). Before dispatch the operator creates the root-only `minecraft.lock.job` directory beside the lock on this boot's `/run` tmpfs. The waiter ignores terminal interrupts. A hard kill or lost reply may leave only the guard. It blocks mutations until success is confirmed. Even a rejected request can leave it. Record the reported manager, verb and unit on failure.

The managed scope covers foreground invocations. Direct host or guest
control, timers, guest background jobs, and processes acting as root or
the game UID can bypass it. Establish absence of such writers before
treating the archive as an offline-consistent snapshot. The game UID still
has ordinary access to its older archives.

## Diagnose and recover

Run `game diagnose minecraft` from the host. It prints the guard's path and
metadata, the host container and guest service unit properties, and both
managers' current job queues. It works while the lifecycle lock is held and
while admission is blocked. An unavailable query makes the command exit
69 and still report what it could read. The command leaves the guard,
services and archives untouched. Keep its output and the previous command's
output when escalating an unknown outcome.

Only an authorized host operator can clear the guard. Before recovery, coordinate with other operators to prevent operations that bypass the lifecycle lock.
On `neko7`, open a root Bash shell and acquire the existing inode read-only.
Keep the shell open until you finish inspection and clear the guard.

```bash
sudo bash --noprofile --norc
lock_dir=/run/nixfiles-game-locks
lock=$lock_dir/minecraft.lock
guard=$lock.job
[[ $(realpath -e -- "$lock_dir") == "$lock_dir" &&
	 $(stat -fLc '%T' -- "$lock_dir") == tmpfs ]] || exit 1
for dir in / /run "$lock_dir"; do
	metadata=$(stat -Lc '%u:%a' -- "$dir") || exit 1
	[[ ${metadata%:*} == 0 ]] && (( (8#${metadata#*:} & 022) == 0 )) || exit 1
done
[[ $(stat -Lc '%U:%G:%a' -- "$lock_dir") == root:wheel:750 &&
	 -f $lock && ! -L $lock &&
	 $(stat -Lc '%U:%G:%a:%h' -- "$lock") == root:wheel:440:1 ]] || exit 1
exec 9<"$lock" || exit 1
[[ $lock -ef /proc/self/fd/9 ]] && flock -xn 9 || exit 1
[[ -d $guard && ! -L $guard && $(stat -c '%u:%a' -- "$guard") == 0:700 ]] || exit 1
/run/current-system/sw/bin/game diagnose minecraft
```

- Correlate the prior operation with the guard timestamp, queued job IDs and
  host and guest unit journals. Inspect related jobs and any unit transition
  that could still take effect. For example, use `journalctl -b -u
  container@neko7-mc.service` on the host and `nixos-container run neko7-mc --
  /run/current-system/sw/bin/journalctl -b -u minecraft-server-survival.service`
  for the existing guest. These commands need no service start.
- Keep the guard if a relevant request or its effects can still run, the
  manager is unreachable, or the evidence is ambiguous. If the container
  is down, establish from host evidence that the old guest manager and its
  processes exited and that the host request has settled. A failed guest query alone does not prove that the old manager and its processes exited or that the host request settled. A missing client PID, a single
  `Job=0` or an empty job listing does not settle an earlier request. Do
  not cancel jobs or change service state just to make the checks pass.
- Once you have established that the previous requests and transitions have
  settled, run `rmdir -- "$guard"` in the same root shell, then `exit` to
  release the flock. `rmdir` refuses a nonempty guard. Leave the lifecycle
  inode in place. This only reopens admission. Archive verification and any
  decision to start the game are separate. If a failed or interrupted
  backup left the guest stopped, leave it stopped pending that decision.
  Preserve existing finals and any retained stage while checking publication.

For an unconfirmed archive, use the path printed as `Archive target` by
`game backup minecraft`. Treat it as the candidate to inspect.
Inspect the final and any retained stage under the archive account with
`gzip -t -- "$candidate"` and `tar -tzf "$candidate"`. Look for the
expected `survival/world/level.dat`. A readable archive helps recover data.
It does not prove that publication or the directory flush completed.
Leave the result unconfirmed until it has been reconciled separately.

## Why keep the guard

See [why the Minecraft job guard is required](../../../../modules/features/game-servers/_commands/minecraft-backup/operator.sh).

## Verification

Follow the [Minecraft backup verification procedure](../../../agent/playbooks/minecraft-backup.md) before you claim acceptance.

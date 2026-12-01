# Game servers


## Individual game server features on neko7

The host now chooses `game-ark = false`, `game-rust = false`, `game-minecraft = true`, and `game-server-tools = true` independently under `local.features`. The neko7 configuration declares only the Minecraft container. Its data root is `/srv/minecraft`. The declarations retain `configurations.nixos.neko7.module` and `local.features.<name>.enable`.

- The selected game module owns the storage layout (world data at `/srv/minecraft`, service HOME under `/var/lib/game-containers/minecraft`). The 2026-11-18 [cutover record](https://github.com/tenzyu/nixfiles/blob/050bd373eaa20e65134b33d79888d77c784a9371/docs/cookbook/game-server-srv-migration.md) reports a completed copy, player login, and generation 68 boot entry; it does not prove current uptime.
- `game-server-tools` only installs the `game` CLI, independent of server deployment. The CLI reports disabled games without querying systemd. Operations on a disabled game fail with exit code 64, even if a stale container remains on disk.
- The host defines `networking.nat.externalInterface = "ens18"`; each selected game module contributes its own veth entry to `networking.nat.internalInterfaces`.
- ARK and Rust remain available as optional feature modules but are not instantiated for neko7; no `neko7-ark` or `neko7-rust` container, game service, or associated veth NAT interface should appear in the evaluated configuration.
- Per-container user IDs, IPs, file paths, port lists, `autoStart`, Tailscale identity and the Minecraft `services.minecraft-servers` integration are preserved for each feature when selected. Disabling ARK/Rust does **not** remove any existing host data directories or old container state from disk.
- `game-ark` and `game-rust` each declare their Steam unfree policy instead of relying on the shared bundle flag.
- Before you enable a previously disabled game, inventory its earlier data paths. Do not run the historical first-cutover copy on a populated `/srv/minecraft`.
- Source-only evaluation does not prove that an existing container restarts safely or that backups and game updates are transactional. Those operations still require separate validation.

The selected Minecraft workload is now built as `.#neko7-minecraft-system` and deployed via the native per-container Nix profile. The machine name, data, identities and backup commands remain unchanged. Seed the incumbent before switching. See [existing workload migration](compute.md#migrate-existing-neko7-workloads).

### Backups and recovery

If a Minecraft operation has an unconfirmed outcome, run `game diagnose minecraft`. The command shows the admission guard, host and guest unit properties, and current jobs in each manager. Follow the lock-held recovery procedure before clearing a guard. Inspect archive publication separately before deciding whether to resume a stopped server. [Minecraft backup and recovery runbook](#diagnose-and-recover)

ARK and Rust remain disabled on neko7. Their guest units use `SIGINT` for shutdown. A successful systemd stop alone does not establish that each game flushed a restorable save. ARK archives `ShooterGame/Saved`. Rust's guest updater archives the configured identity under `server/`, while the host backup covers the `server/` subtree. Both guest updaters run their own backup and retention before SteamCMD. Reusing the Minecraft admission and publication code would require fixtures for each game's clean stop, archive contents and restore, plus coordination with the independent updater and retention paths. [ARK unit and updater](../modules/50-features/game-servers/ark.nix), [Rust unit and updater](../modules/50-features/game-servers/rust.nix), [host backup path](../modules/50-features/game-servers/operator/game.sh)

### Review

Run `nix build -L --no-link .#checks.x86_64-linux.framework` and evaluate `nixosConfigurations.neko7.config.system.build.toplevel.drvPath`. Confirm that the game-server feature tests report only `neko7-mc`, its veth interface, and `system.stateVersion = "26.05"`; verify ARK/Rust and their veth entries are absent. Before a host switch, independently diff the evaluated container names, UID/GID, bind mounts, network identity, persistent roots, and systemd service names against the active generation. Do not wipe or re-create game-state directories. A rollback is the prior NixOS generation; it does not reverse any out-of-band SteamCMD game update.

## Service layout and account helpers

`modules/50-features/game-servers/container-model/service-layout.lib.nix` defines pure Nix data contracts. It does not
invent a second option-merging framework and does not wrap `lib.mkIf`,
`lib.mkMerge` or native service modules.

`mkGameDirectories` derives the game directory layout from a service HOME.
It accepts an independent `gameDir` for `/srv` migrations. It validates name components and absolute paths before
rendering tmpfiles and bind mount sources. It does **not** inspect the
runtime filesystem or claim that a directory has been provisioned.

Use `mkStaticServiceAccount` to declare identical host and container UID/GID values. NixOS containers have to agree on ownership for writable
bind mounts. **Do not enable private-user remapping without a separate
UID mapping test.**

Internal modules access the API through a normal Nix import. Public
`flake.lib.helpers`, host `configuration.nix`, and native NixOS
options stay unchanged.

### Edge cases

- The helpers reject relative roots, traversal, `/nix/store`, and game keys that are not single path components.
- Symlinks and mount boundaries affect paths at runtime.
  Validate using `realpath`, `findmnt`, UID/GID, and permissions *before*
  copying data or switching services.
- Two services must not share a data root unless an explicit agreement defines how they share it.
- Never change a running service's UID or ownership recursively during
  activation.

Run `nix build -L --no-link .#checks.x86_64-linux.framework` and the repository's focused host evaluation
workflow. See upstream
[NixOS module system](https://nixos.org/manual/nixos/stable/#sec-writing-modules)
and [systemd.exec](https://www.freedesktop.org/software/systemd/man/latest/systemd.exec.html).

## Back up Minecraft and recover failed operations

Use the installed `game backup minecraft` command. It uses the existing
NixOS operator authorization and fixed `local.gameOperations.minecraft`
policy. Before you run a backup, confirm that the container is running and the guest unit is readable. If the
unit is cleanly inactive, it stays inactive. If the unit is running, the
operator preflights the archive as the game UID and then stops the guest
unit. The operator verifies the stopped unit's job, status, cgroup and exit
record before starting the writer. If the container is inactive, the backup command cannot verify that guest writers have stopped. It refuses without starting the container.

The host takes a nonblocking exclusive flock on the root-owned tmpfiles
inode and keeps it through managed start, stop, restart, send, console,
exec, and backup. Update still directs the operator to declarative
deployment. The operator checks authorization before opening the lock. The fixed
`setpriv` invocation then drops to the configured game UID/GID and clears
supplementary groups. The writer verifies the inherited descriptor before
preflight. Guest admin payloads receive no lock descriptor. Their foreground
waiter retains it while they run.

The archive scope is the unchanged game-owned backups directory. Its
canonical ancestry must belong to root or the game UID and disallow writes
by other users and groups. The writer bootstraps its own `.safety.lock`
under that UID and uses the Shell core to create a private stage, sync the
verified archive, link the final leaf without replacement, and sync the
directory. The timestamp format is unchanged. An occupied same-second
name is a conflict. Each new archive has mode 0600 and contains the
`survival/` tree and regular `world/level.dat` data. Restore declarative
settings through Nix.

The backup command prints the archive path before preflight or any service stop. Save that output to identify the archive after an interruption.
Only confirmed publication allows a previously running unit to resume.
If archive creation fails or publication remains uncertain, the backup command leaves the guest unit stopped. A failed resume is reported independently
of archive publication. Inspect the named archive and any retained stage
after an unknown outcome. Keep existing finals and the lock inode.

A native systemd job may outlive every client during hard interruption or
loss of the manager connection. The root-only `minecraft.lock.job`
directory beside the host lock lives on the current boot's `/run` tmpfs.
The operator creates it before dispatch. If the waiter cannot confirm success,
the guard blocks later managed mutations. The waiter
ignores terminal interruption signals and retains the flock while the
native command runs. A hard kill or a lost reply can still leave just the
guard. A nonzero native command reports the manager, verb and unit, and
retains the guard even if the manager may have rejected the request.

The managed scope covers foreground invocations. Direct host or guest
control, timers, guest background jobs, and processes acting as root or
the game UID can bypass it. Establish absence of such writers before
treating the archive as an offline-consistent snapshot. The game UID still
has ordinary access to its older archives.

### Diagnose and recover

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

### Why keep the guard

See [why the Minecraft job guard is required](#why-the-minecraft-job-guard-is-required).

### Verification

Follow the [Minecraft backup verification procedure](#verify-minecraft-backups) before you claim acceptance.

## Why the Minecraft job guard is required

The pinned Nixpkgs packages systemd 260.5. In that release the manager
enqueues a job and then replies with its object path. The synchronous
client subscribes before dispatch and waits for the corresponding
`JobRemoved`. Disconnect closes the client's bus and may fail its wait.
Service jobs are outside the job GC used for units like devices, even if
the bus tracker loses its last client. `ListJobs` is a snapshot of the
current queue. [Nixpkgs package](https://github.com/NixOS/nixpkgs/blob/f68407657ad294471eb4b2e65d193df26edf729f/pkgs/os-specific/linux/systemd/default.nix#L202-L211),
[manager enqueue and reply](https://github.com/systemd/systemd/blob/v260.5/src/core/dbus-unit.c#L1985-L2010),
[systemctl dispatch and wait](https://github.com/systemd/systemd/blob/v260.5/src/systemctl/systemctl-start-unit.c#L388-L430),
[disconnect handling](https://github.com/systemd/systemd/blob/v260.5/src/shared/bus-wait-for-jobs.c#L48-L78),
[job GC eligibility](https://github.com/systemd/systemd/blob/v260.5/src/core/job.c#L1465-L1476),
[manager job API](https://github.com/systemd/systemd/blob/v260.5/man/org.freedesktop.systemd1.xml#L1288-L1294),
[current job queue](https://github.com/systemd/systemd/blob/v260.5/man/org.freedesktop.systemd1.xml#L1425-L1439).

`--no-block` returns at admission. `--job-mode=fail` applies to conflicting
queued work and provides no exclusion during archive creation. Canceling a
job can leave a unit transition in progress. Freezing stops scheduling the
unit's processes, so it does not produce a clean application stop and is
automatically undone before a unit job executes. A unit path condition
is tested at start and `RefuseManualStart=` still allows activation by
dependencies. A transient coordinator would still need to exclude concurrent managed operations
and coordinate the host and guest managers. The
fixed flock and the same-boot guard retain those admission semantics with
the existing native lifecycle owners. [systemctl options](https://github.com/systemd/systemd/blob/v260.5/man/systemctl.xml#L2215-L2249),
[blocking semantics](https://github.com/systemd/systemd/blob/v260.5/man/systemctl.xml#L2424-L2433),
[cancellation](https://github.com/systemd/systemd/blob/v260.5/man/org.freedesktop.systemd1.xml#L1638-L1649),
[freeze](https://github.com/systemd/systemd/blob/v260.5/man/systemctl.xml#L651-L663),
[manual start policy](https://github.com/systemd/systemd/blob/v260.5/man/systemd.unit.xml#L1011-L1025),
[path conditions](https://github.com/systemd/systemd/blob/v260.5/man/systemd.unit.xml#L1744-L1754),
[transient units](https://github.com/systemd/systemd/blob/v260.5/man/systemd-run.xml#L69-L81),
[pinned container transport](https://github.com/NixOS/nixpkgs/blob/f68407657ad294471eb4b2e65d193df26edf729f/pkgs/by-name/ni/nixos-container/nixos-container.pl#L383-L389),
[nsenter child exit handling](https://github.com/util-linux/util-linux/blob/v2.42.4/sys-utils/nsenter.c#L563-L579).

See the [diagnosis and recovery procedure](#diagnose-and-recover).

## Verify Minecraft backups

`nix build -L --no-link .#checks.x86_64-linux.game-backup-minecraft` runs the
packaged operator and writer with inert lifecycle and privilege-transition
mocks. It injects I/O faults and restores the archive into an isolated
directory. The same packaged fixture can use the real `setpriv` by
building `(import ./tests/minecraft-backup/fixture.nix { inherit pkgs; root = fixturePath;
mockIdentity = false; }).runner` and running it in a private user and
mount namespace with UID/GID 0 and 27009 mapped and a fresh tmpfs at
`fixturePath`. It still uses inert managers.

Real host acceptance is **NOT RUN**. Obtain separate approval for a dated test of the native `sudo` wrapper, tmpfiles inode, installed guest manager's clean-stop properties, destination's local persistent filesystem, and absence of bypass writers. An unexpected unit state
or missing privilege or filesystem capability is a refusal. The fixtures
establish descriptor retention and syscall ordering, with no power-loss
claim.

See the [backup and recovery procedure](#back-up-minecraft-and-recover-failed-operations).

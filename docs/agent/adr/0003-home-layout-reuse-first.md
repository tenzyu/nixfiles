# Native HOME settings and recoverable state

Native user profiles own links. Applications own data. XDG changes neither move files nor stop writers.

Before relocation, back up, exclude writers and test restoration. Use native export/import or a supervised no-overwrite move. Never force links or overwrite backups to bypass collisions. Generation rollback cannot restore user data or databases. Preserve ambiguous copies until independently reconciled.

Verify effective user profile settings and actual application reads, writes and relaunch. See [agent instructions](../../../AGENTS.md) and [validation](../playbooks/ci-validation.md).

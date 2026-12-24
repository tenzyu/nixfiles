# Native HOME settings and recoverable state

Home Manager manages links. Applications own mutable data. Changing an XDG path neither moves files nor stops existing writers.

When a real data relocation is necessary, use application-native export/import or a supervised no-overwrite move after backup, writer exclusion and a restore test. Never force Home Manager links or overwrite a backup to bypass a collision. A generation rollback does not restore user data or databases. Preserve ambiguous copies until independently reconciled.

Verify the effective Home Manager configuration and actual application read/write/relaunch behavior. See [agent instructions](../../AGENTS.md) and [validation](../cookbook/ci-validation.md).

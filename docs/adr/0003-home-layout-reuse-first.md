# Native HOME settings and recoverable state

Applications own their mutable data; Home Manager owns declarative configuration and managed links. The HOME feature selects native XDG destinations and application options. There is no global physical-HOME enforcement, automatic move, journal/admission runner or second authority daemon.

| Responsibility | Owner |
| --- | --- |
| System configuration and generation | NixOS and systemd |
| User settings and link collisions | Home Manager |
| Mutable app data, databases, credentials | Application and operator |
| Conventional data, state, cache and config paths | Native app settings and XDG |
| Read-only clutter discovery | xdg-ninja on demand |

Use native application options and scoped service policies. Do not invent a global routing DSL or interpose every process for directory aesthetics. A declared path does not relocate existing files or establish writer exclusion.

When a real data relocation is necessary, use application-native export/import or a supervised no-overwrite move after backup, writer exclusion and a restore test. Never force Home Manager links or overwrite a backup to bypass a collision. A generation rollback does not restore user data or databases. Preserve ambiguous copies until independently reconciled.

Verify the effective Home Manager configuration and actual application read/write/relaunch behavior. See [agent instructions](../../AGENTS.md) and [validation](../cookbook/ci-validation.md).

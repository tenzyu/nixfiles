# Outstanding acceptance

| Work | Completion condition |
| --- | --- |
| HOME migration | Verify the incumbent application route, protected writes and recovery on the affected host. Retirement is separate work. [Runbook](assets/home-layout/README.md). |
| Parsec | Verify decoder, display and controller behavior on neko5. [Runbook](assets/parsec-activation/README.md). |
| Minecraft backup | Verify native stop, archive validation, restore, and uncertain manager-job recovery in an approved environment. [Runbook](docs/games.md#back-up-minecraft-and-recover-failed-operations). |
| OpenCode | Verify version, offline database backup, single writer, and restore before enabling the candidate service. [Runbook](docs/remote-development.md#neko7-の-opencode-user-service-を移行する). |
| SplitCast consumer | Verify deployed binary and upstream acceptance independently. [Runbook](docs/splitcast.md#splitcast-consumer). |
| neko5 desktop | Preserve Direct Scanout, audio policy and normal interaction; verify physical lifecycle and pacing. [Runbook](docs/desktop.md#operate-and-verify-the-neko5-desktop-and-gamescope). |
| neko7 compute | [PR #87](https://github.com/tenzyu/nixfiles/pull/87): native KVM and restricted guest lifecycle. Immich acceptance is deferred until first use. |
| neko7 MCP | Verify merged configuration after approved activation, including structured logs, reconnect and durable jobs. [Runbook](docs/remote-development.md#neko7-remote-mcp). |
| Catppuccin cache | Confirm whether the prior cache diagnosis remains applicable; compare derivation hashes and substitution before changing inputs. |
| osu! physical latency | Compare matched physical measurements against the native Direct Scanout baseline, not compositor telemetry alone. |
| Editor integration | Verify nixd completion and native option provenance in the actual editor. |

Close items using evidence appropriate to the outcome. Historical details remain in the [previous roadmap](https://github.com/tenzyu/nixfiles/blob/12f85998d7e3a579702536ffcf441bd750f34060/ROADMAP.md).

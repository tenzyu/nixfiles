# Coding Agent playbooks

Start with [repository rules](../../AGENTS.md). Pick the workflow for the change.
Use the [operator cookbook](../human/README.md) for live procedures.

## Change and verify

- [Trace a setting or retire a feature](playbooks/inspect.md) · [Change a host](playbooks/change-host.md) · [Compare evaluators](playbooks/iets.md)
- [Add or run checks](playbooks/ci-validation.md) · [Test operator commands](playbooks/ci-validation.md#check-operator-commands) · [Drive the CLI](../../.agents/skills/verify-nixfiles/SKILL.md)
- [Maintain packages](playbooks/local-packages.md) · [Update SplitCast](playbooks/splitcast-consumer.md)
- [Test T3 integrations](playbooks/t3code-neko7.md) · [Verify MCP](playbooks/neko7-mcp.md)
- [Check desktop changes](playbooks/neko5-desktop.md) · [Benchmark the kernel](playbooks/neko5-kernel.md)
- [Map service accounts](playbooks/service-layout.md) · [Check Minecraft backups](playbooks/minecraft-backup.md) · [Verify QEMU](playbooks/change-host.md#verify-the-neko7-qemu-guest)

## Look up constraints

- [ADRs](adr/) · [Ownership](adr/0005-configuration-ownership.md) · [Selection](adr/0001-canonical-feature-semantics.md) · [HOME](adr/0003-home-layout-reuse-first.md) · [Boot](adr/0004-neko5-system-state.md)
- [Memory](memory/) · [Operational limits](memory/decisions.md) · [Evidence](memory/evidence.md) · [Architecture](memory/architecture.md)
- [Agent tools](adr/0006-agent-context.md) · [OpenCode direnv](memory/opencode-direnv-design.md)
- [Jay](memory/jay-book-native-design.md) · [Desktop compatibility](memory/neko5-capability-paths.md) · [Service lifecycle](memory/neko5-service-lifecycle.md)
- [Compute identity migration](memory/roadmap-host-agnostic.md) · [Compute and ingress](memory/compute-host-design.md) · [Minecraft job guard](memory/minecraft-job-guard.md)

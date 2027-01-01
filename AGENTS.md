# Working on nixfiles

Start with the [task playbook](docs/agent/README.md), [ownership decision](docs/agent/adr/0005-configuration-ownership.md), and [operational constraints](docs/agent/memory/decisions.md) before changing persistent state or access.

- Verify in an isolated local checkout on neko7. Record the revision, command, result and [missing checks](docs/agent/playbooks/ci-validation.md). Exercise interactive initialization against read-only managed links and declare required consent in Nix.
- Check affected guides and their history from creation; update current procedures in place and preserve recovery instructions.
- Never publish verification refs. Run integration checks on the reviewed tree. Obtain explicit approval before activation, reboot, live data or secret changes, service publication, merges or shared history rewrites.
- Inspect live cross-layer contracts with `just contracts` and package-layer compliance with `just check architecture` (enforced via [layers.toml](layers.toml)).

## Change boundaries

Preserve explicit host choices, disabled alternatives and native priorities. [Trace callers](docs/agent/playbooks/inspect.md#change-or-retire-a-feature) and migrate them before removing an interface. For optional peers use `helpers.featureEnabled "name" config.local.features`; for Coding Agent tools/providers publish to or read from `config.local.ai.*`.

Choose the language that owns the decision: Nix resolves declarations and build targets; scripts handle runtime events and failures. Export shared values once and test through both consumers.

## Review changes

| Rule | Enforcement |
| --- | --- |
| [Choose the diff scope](docs/agent/playbooks/inspect.md). For commits, verify the target is checked out and keep HEAD literal in `diff-blast BASE..HEAD` (e.g. `diff-blast HEAD~1..HEAD`). | `just check package-diff-blast` tests CLI diagnostics. `just check framework.suites.agent-harness` checks examples in the shared guide and reviewer. |

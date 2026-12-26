# Working on nixfiles

Start with [README](README.md), the relevant [runbook](docs/README.md), the [ownership decision](docs/adr/0005-configuration-ownership.md), the native module and its consumers. Read [operational constraints](docs/memory/decisions.md) before changing persistent state or access.

- Preserve explicit selections, disabled alternatives and native priorities. Require only proven dependencies. Keep shared behavior with its feature or integration and host choices with the host. Retire an internal API only after migrating its consumers.
- Run an approved repository command directly. Investigate internals when blocked.
- Verify in an isolated local checkout on neko7. Record the revision, command, result and [missing checks](docs/cookbook/ci-validation.md). For hooks, record execution or audit evidence. Exercise interactive initialization against read-only managed links and declare required consent in Nix.
- Check affected guides and their history from creation. Update current procedures in place and preserve recovery instructions.
- Never publish verification refs. Run integration checks on the reviewed tree. Obtain explicit approval before activation, reboot, live data or secret changes, service publication, merges or shared history rewrites.

## Shared decisions

Choose the language that owns the decision. Nix resolves declarations and build targets. Scripts handle runtime events and failures. When both need a value, export it once and test a change through both consumers.

| Rule | Verification |
| --- | --- |
| Derive the image menu and CI matrix from [workload declarations](modules/workloads/releases.nix). | `just images` and [verify-nixfiles](.agents/skills/verify-nixfiles/SKILL.md) compare the menu with the matrix. |
| Keep cache build requests and expected outputs together. | [Cache producer](modules/checks/cache-producer.nix) and its [failure tests](scripts/ci/test-produce-kernel.sh). |
| Make commands discoverable and reject invalid choices before they start work. | `nix build --no-link .#checks.x86_64-linux.instance-recipes` |

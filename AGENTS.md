# Working on nixfiles

Use the current develop tree as the sole configuration and documentation contract. Do not maintain compatibility with superseded repository revisions. Start at [README.md](README.md) for host and source locations, then open the relevant [documentation](docs/README.md). Read the native module and its consumers before editing.

- Preserve explicit feature selections, native option priorities and existing behavior. Put shared rules in their owning feature or integration.
- Target architecture: host `configuration.nix` consumes only the `local.*` API. Define native NixOS/Home Manager options in the responsible feature, integration or materializer; migrate existing boundary violations rather than introducing new ones.
- Keep reusable feature components and explicit disabled selections, including alternative desktop configurations. A disabled feature or a single caller is not evidence of dead code. Simplify internals; retire an internal API only after its callers have migrated and its reuse contract is no longer needed.
- Verify in an isolated local checkout on neko7. Do not publish verification-only branches or PRs. Open implementation PRs for review when useful. When integration is authorized, collect the reviewed changes on `develop` and run CI on the integrated tree instead of publishing synthetic validation refs.
- Use [validation](docs/cookbook/ci-validation.md) to choose checks. Record the revision, command, result and missing gates.
- When code changes, locate every affected Markdown guide, including references by feature, command, option and path. Use Git history from each document's creation through HEAD to identify drift. Rewrite the current contract in place; delete superseded migration guides, redirects, aliases and historical indexes rather than adding another correction. Preserve reusable disabled features, current safety/restore procedures and real validation boundaries. Git history owns past revisions; do not maintain parallel historical instructions. Link source instead of duplicating inventories.
- Never activate or reboot hosts, change live data or secrets, publish services, merge without approval, or rewrite shared history without explicit approval.

[Configuration decisions](docs/memory/decisions.md) records durable constraints.

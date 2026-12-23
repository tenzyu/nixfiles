# Working on nixfiles

Use the current develop tree as the sole configuration and documentation contract. Do not maintain compatibility with superseded repository revisions. Start at [README.md](README.md) for host and source locations, then open the relevant [documentation](docs/README.md). Read the native module and its consumers before editing.

- Preserve explicit feature selections, native option priorities and necessary behavior. Put shared rules in their owning feature or integration. Before retaining or adding an abstraction, identify its consumers and guarantee; prefer the smallest design that preserves or strengthens that guarantee. Reuse native deferred modules, named composition and the operator where they prevent invalid states or improve provenance. Required dependency inference is allowed; optional preferences must not become mandatory dependencies. Do not optimize line count at the expense of safety, locality or traceability.
- Host declarations select reusable features through `local.*` and define host-specific settings through native options. Shared behavior belongs to the responsible feature or integration; managed-user account and home definitions belong in their native deferred modules. Do not introduce a shadow option to enforce a namespace convention. Change the adapter itself if a smaller design provides the same guarantees; do not replicate native option state solely to satisfy the local namespace.
- Keep reusable feature components and explicit disabled selections, including alternative desktop configurations. A disabled feature or a single caller is not evidence of dead code. Simplify internals; retire an internal API only after its callers have migrated and its reuse contract is no longer needed.
- Verify in an isolated local checkout on neko7. Do not publish verification-only branches or PRs. Open implementation PRs for review when useful. When integration is authorized, collect the reviewed changes on `develop` and run CI on the integrated tree instead of publishing synthetic validation refs.
- When the operator approves a named repository command, run that command directly. Investigate its internals only when a concrete blocker requires it.
- Use [validation](docs/cookbook/ci-validation.md) to choose checks. On neko7, use the `neko7-build` worker for focused checks when available; if it is unavailable, record the missing gate. Record the revision, command, result and missing gates.
- A configured or listed hook is not an execution. Record the runtime action or audit receipt.
- A Nix-managed config that an interactive command may rewrite must declare the required consent or initialization state in Nix. Test interactive initialization against the read-only link.
- When code changes, locate every affected Markdown guide, including references by feature, command, option and path. Use Git history from each document's creation through HEAD to identify drift. Rewrite the current contract in place; delete superseded migration guides, redirects, aliases and historical indexes rather than adding another correction. Preserve reusable disabled features, current safety/restore procedures and real validation boundaries. Git history owns past revisions; do not maintain parallel historical instructions. Link source instead of duplicating inventories.
- Never activate or reboot hosts, change live data or secrets, publish services, merge without approval, or rewrite shared history without explicit approval.

## Rule enforcement

| Rule | Enforced by |
| --- | --- |
| Nix formatting | `checks.x86_64-linux.formatting` |
| Feature selection, native option priority and cross-feature ownership | `tests/framework/{features,configurations,integrations,native-policy}.nix`, `checks.x86_64-linux.host-policy` |
| Package policy and registered feature names | `tests/framework/policies.nix`, `modules/10-foundations/feature-policy.nix` |
| Network listener and endpoint authority | `checks.x86_64-linux.network-authority` |
| Validation selection and deferred gates | `docs/cookbook/ci-validation.md`, `nix run .#operator -- validation-plan`, `checks.x86_64-linux.validation`; worker use remains operator review |
| Hook execution evidence | `checks.x86_64-linux.codex-rtk` |
| Interactive init against Nix-managed config | `checks.x86_64-linux.rtk-rewrites` for RTK; add a feature test for new tools |
| Markdown links | `checks.x86_64-linux.docs`; content drift remains review |
| Approval before activation, live data changes, publishing or merging | operator approval; no automated check |
| Running an operator-approved named command directly | operator review; no automated check |

[Configuration decisions](docs/memory/decisions.md) records durable constraints.

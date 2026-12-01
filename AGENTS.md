# Working on nixfiles

Start at [README.md](README.md) for host and source locations, then open the relevant [documentation](docs/README.md). Read the native module and its consumers before editing.

- Preserve explicit feature selections, native option priorities and existing behavior. Put shared rules in their owning feature or integration.
- The [configuration adapter](modules/10-foundations/configuration-adapter/configurations.nix) only projects typed seeds and registered native modules. It must not know individual domains. No direct domain imports or feature-specific branches there. Register modules through the existing tree and registry instead.
- Do not create catch-all private directories. Name support code by its domain. Use `.lib.nix` or `.package.nix` for non-module Nix expressions under `modules/`. Keep tests in `tests/`.
- Put non-obvious design rationale beside the relevant code using `WHY:`: name the constraint and the failure it prevents. Keep documentation for interfaces and operations; remove contradictory or duplicated architecture instructions.
- Target architecture: host `configuration.nix` consumes only the `local.*` API. Define native NixOS/Home Manager options in the responsible feature, integration or materializer; migrate existing boundary violations rather than introducing new ones.
- Keep reusable feature components and explicit disabled selections, including alternative desktop configurations. A disabled feature or a single caller is not evidence of dead code. Simplify internals; retire an internal API only after its callers have migrated and its reuse contract is no longer needed.
- Verify in an isolated local checkout on neko7. Do not publish verification-only branches or PRs. Open implementation PRs for review when useful. When integration is authorized, collect the reviewed changes on `develop` and run CI on the integrated tree instead of publishing synthetic validation refs.
- Use [validation](docs/operations.md#validation) to choose checks. Record the revision, command, result and missing gates.
- Update the owning document when its contract changes. Link source for settings and immutable commits or CI runs for dated observations. Do not duplicate configuration inventories or paste work logs into guides.
- Never activate or reboot hosts, change live data or secrets, publish services, merge without approval, or rewrite shared history without explicit approval.

[Configuration decisions](docs/architecture.md#configuration-decisions) records durable constraints.

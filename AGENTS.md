# Working on nixfiles

Start with [README.md](README.md) and the relevant [domain guide](docs/README.md). Read the owning native module and its consumers. Current code owns configuration values; these rules own change boundaries. Historical revisions, PRs and dated reports are evidence, not current instructions.

## Architecture

- `00-hosts/`: host identity, placement and explicit selections. Host `configuration.nix` targets the public `local.*` API; migrate existing native-option exceptions rather than add new ones.
- `10-foundations/`: shared policy and pure value operations. `configuration-adapter/` only translates typed seeds into native NixOS/Home Manager configurations. It must not import or branch on individual features, integrations, hosts, workloads or operational code.
- `40-workloads/`: independent workload artifacts and lifecycle. `50-features/`: native feature implementations. `60-integrations/`: behavior that depends on multiple capabilities.
- Registration modules are discovered by import-tree and contribute to the native `flake.modules` registry. Do not explicitly import another registration file to connect domains. Import pure value functions or package definitions only when a caller needs their value.
- No catch-all private directories. Use ownership names for support code, `.lib.nix` and `.package.nix` for non-registration Nix expressions under `modules/`, and `tests/` for fixtures/checks.
- Preserve typed selection, explicit false, native priorities, optional reusable features and standalone Home Manager. `namedPipeline`, `namedDisjoint` and `overrideExisting` guard ordinary value composition; they do not replace the native Module System. [Evaluation contract](docs/architecture.md).
- Encode observable invariants as regression tests, including error diagnostics and rejected inputs. Use `WHY:` only for decisions the tests cannot express. Do not duplicate architecture rules across guides; update the owning rule or source comment and remove conflicting text in the same change.

## Verification and approval

- Verify in an isolated neko7 checkout. No verification-only remote branches or PRs. Open implementation PRs for review; when integration is authorized, validate the integrated develop tree.
- Use [validation](docs/operations.md#validation). Record revision, command, result and missing gates. Build/evaluation success is not live acceptance.
- Never activate/reboot hosts, change live data or secrets, publish services, merge without approval, or rewrite shared history without explicit approval.

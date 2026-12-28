# Working on nixfiles

Start with [README](README.md), the relevant [runbook](docs/README.md), the [ownership decision](docs/adr/0005-configuration-ownership.md), the native module and its consumers. Read [operational constraints](docs/memory/decisions.md) before changing persistent state or access.

- For evaluated ownership, capture `html=$(just graph)` once and query it with `graphify query "symbol" --graph "${html%.html}.json" --depth 1 --budget 800`. Keep this graph private. It includes ignored filenames. See [inspection](docs/cookbook/inspect.md) for the pinned tools.
- Let RTK filter normal commands. Wrapping a shell in `rtk proxy` bypasses filtering. Narrow output at the source and extract only missing evidence from Headroom records.
- Run an approved repository command directly. Investigate internals when blocked.
- Verify in an isolated local checkout on neko7. Record the revision, command, result and [missing checks](docs/cookbook/ci-validation.md). For hooks, record execution or audit evidence. Exercise interactive initialization against read-only managed links and declare required consent in Nix.
- Check affected guides and their history from creation. Update current procedures in place and preserve recovery instructions.
- Never publish verification refs. Run integration checks on the reviewed tree. Obtain explicit approval before activation, reboot, live data or secret changes, service publication, merges or shared history rewrites.

## Change boundaries

| Decision | Evidence |
| --- | --- |
| Resolve packages with `nix shell` or a disposable `nix build -o` link. Resolve pinned sources once per revision. | Managed Codex Bash hook rejects multiple literal store assignments. [Inspection](docs/cookbook/inspect.md) |
| Read selected log lines with `tail -n 40` or a scoped search. | Managed hook checks direct reads in command lists. `just check codex-rtk-artifacts` exercises both rules. |
| Keep feature inputs beside the owner. Keep host choices on the host. | `just graph <feature>` shows inputs. Module discovery rejects orphan private directories. |
| Preserve explicit selections, disabled alternatives and native priorities. Require only proven dependencies. | `just check framework` and `just diff-config` |
| Migrate callers before removing an internal interface. | `just impact <feature>`, `just retire <feature> HEAD` and the Git diff against the base revision |

For optional peers use `helpers.featureEnabled "name" config.local.features`. For required peers keep direct option access. See [feature predicates](lib/features.nix) and [user selection](lib/users.nix) before filtering users or features.

## Shared decisions

Choose the language that owns the decision. Nix resolves declarations and build targets. Scripts handle runtime events and failures. When both need a value, export it once and test a change through both consumers.

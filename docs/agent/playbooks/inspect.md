# Read-only inspection

Use the checkout's direnv shell. Keep credentials, private media, indexes and graph output private.

| Question | Commands |
| --- | --- |
| Revision and inventory | `just revision`, `just inspect`, `just hosts`, `just features` |
| Effective value and surviving definitions | `just value neko7 system.build.toplevel.drvPath`, `just origins neko5 services.openssh.enable`, `nix repl` |
| Evaluated boundaries | `just contracts`, `just check architecture`, [ownership](../memory/architecture.md) |
| Selections and inputs | `just graph zoxide`, `just impact jay` |
| [Trusted checkout](../adr/0006-agent-context.md) | `cce-search "SSH host key persistence"` (optional `--top-k 8`), `graphify-index` after edits, `graphify-search services.openssh --depth 1 --budget 800` |
| Review tracked edits | `diff-blast` for unstaged changes and `diff-blast --staged` for staged changes. Inspect untracked files separately with `git status --short`. |
| Review commits | Check `git rev-parse HEAD` against the requested target. In `diff-blast BASE..HEAD`, replace only BASE. For the last commit run `diff-blast HEAD~1..HEAD`. For a different target use `git diff BASE TARGET`. |
| Independent review | Fresh `codex review --base <branch>` or `codex review --uncommitted` |
| [Checks](ci-validation.md) | `just eval-checks` or targeted `nix eval` |

Check `options.<path>.definitionsWithLocations` for surviving definitions. Keep the source index under `$XDG_CACHE_HOME/cce-search` private.

For managed home features, query `just feature-data origins.nixos.neko7.home.tenzyu.zoxide`. The `selection` paths in `just impact zoxide` identify host declarations, including managed-user selections in `configuration.nix` and definitions from host fragments. The `effective` paths identify the definitions that survive evaluation.

## Change or retire a feature

1. Check disabled selections and imports with `just retire bluetooth` and `git grep -F -- bluetooth.nix`. Indexes, literal edges and surviving definitions can miss consumers.
2. Run `just retire bluetooth HEAD` after editing (`HEAD~1` after commit). Check prior Preservation owners, overlaps, guest volumes and disk separately. Reports delete nothing.
3. Compare derivations, selections and claims with `just diff-config`, `just diff-config HEAD~1 HEAD` or `just diff-config main WORKTREE`. Both sides need debug.flake inventories. Stage new files. Differences exit zero. Stop on errors. `nixos-rebuild test` requires activation approval.
4. After approved activation run `just persist` on target.

## Trace sources

In a disposable shareable copy, reindex after moves. Allow one CCE writer per checkout.

```sh
nix shell .#graphify .#code-context-engine
graphify update .
graphify query "services.openssh" --depth 1 --budget 800
graphify affected NAME --depth 1
cce index
cce search "services.openssh.enable"
```

Regenerate after edits. The graph includes ignored names. Follow check edges from `declares` through `owns`. [layers.toml](../../../layers.toml) classifies packages for both the audit and `just check architecture`. Every Nix file needs a mapping or an explicit exclusion. Keep host-output exceptions for operations and workloads and impure lab reads file-specific. The gate inspects direct Nix references and module arguments. Verify computed dependencies separately.

```sh
html=$(just graph)
graphify query "cclip-start.sh" --graph "${html%.html}.json" --depth 1 --budget 800
tool=$(nix build --no-link --print-out-paths .#feature-graph)
"$tool/bin/python3" modules/ops/inspection/audit_graph.py "${html%.html}.json"
```

## Inspect a package or pinned input

```sh
nix shell .#git .#delta -c git config pager.diff
scratch=$(mktemp -d)
nix build .#git -o "$scratch/git"
"$scratch/git/bin/git" config alias.st
nix flake archive --dry-run --json > "$scratch/inputs.json"
src=$(jq -r '.inputs.wrappers.path' "$scratch/inputs.json")
rg -n 'starship' "$src"/modules
```

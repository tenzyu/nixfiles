# Read-only inspection

Run these commands from the checkout in the active direnv shell.

```sh
just revision
just inspect
just hosts
just value neko7 system.build.toplevel.drvPath
just origins neko5 services.openssh.enable
just features
```

Read effective values from `config`. Find the locations of surviving definitions in `options.<path>.definitionsWithLocations`. Native priority merging does not expose discarded definitions as current provenance. `nix repl` and nixd provide interactive exploration.

## Change or retire a feature

1. Run `just impact jay` for evaluated selections, registrations and winning local definitions. Treat text matches, flags and check names as leads. They can include optional consumers or miss callers.
2. Before removal, run `just retire bluetooth`. Check disabled selections too. Search for explicit imports with `git grep -F -- bluetooth.nix`.
3. Run `just retire bluetooth HEAD` after editing or use `HEAD~1` after committing. The report accepts removed features. It reads prior claims by exact Preservation owner and shows current overlaps across owners.
4. Inspect other owner names, guest volumes and disk contents separately. After approved activation, run `just persist` on the target for unclaimed data. Retirement reports run locally and delete nothing.

## Compare revisions

```sh
just diff-config                 # HEAD to working tree
just diff-config HEAD~1 HEAD     # previous commit to current commit
just diff-config main WORKTREE
```

Compare system and Home Manager derivations, feature selections and Preservation claims. A changed derivation indicates a recipe change. Verify runtime effects separately.

Both revisions must expose `debug.flake` feature inventories. Identical commits share evaluation. `WORKTREE` always evaluates separately and includes new files only after staging. Success exits zero even with differences.

[Run focused checks](ci-validation.md). Stop on evaluation, build or permission failure. `nixos-rebuild test` activates units and requires approval.

## Search and map a checkout

For pinned tools, run `nix shell .#graphify .#code-context-engine`. In a disposable copy of shareable sources, exclude credentials, keys and private media.

- Run `graphify update .`, then `graphify query "services.openssh" --depth 1 --budget 800` for bindings, lexical references and literal imports. Try `graphify affected NAME --depth 1` for callers.
- Run `cce index`, then `cce search "services.openssh.enable"`. Exact attribute paths rank before mentions.

Reindex the same copy after moves. Both tools resolve relative imports within indexed files. Evaluate dynamic imports and final values separately.

In a trusted checkout, use `graphify-index` after manual edits, then `graphify-search services.openssh --depth 1 --budget 800`. The wrapper writes below `$XDG_CACHE_HOME/graphify` and creates an absent index on first query. Git events refresh both indexes in the [automatic scope](../adr/0006-agent-context.md). Use `diff-blast` for unstaged changes, `diff-blast --staged` for staged changes or `diff-blast BASE..HEAD` for a range. Caller and test hints describe the current checkout. The output byte ceiling conservatively bounds tokens.

In trusted checkouts, try `cce-search "SSH host key persistence"` in English. Allow minutes for initial indexing. Later queries refresh changes. Widen the default three hits with `--top-k 8` only for a specific gap. This limits hits, not bytes.

Search indexes selected tracked source and Markdown up to 1 MiB, including edits. Check exact names, deletions and untracked files with Git. Keep sensitive inputs out despite exclusions for symlinks, secrets directories and .env names.

The private index in `$XDG_CACHE_HOME/cce-search` (default `~/.cache/cce-search`) contains source text. Use one writer per checkout. The next query reclaims interrupted search copies.

Use `just graph zoxide` to trace selections, definitions, inputs and persisted state. Treat `colocated` files and glob `matches` as hints. Directory references do not imply every child is imported. Check dynamic paths separately.

To query the whole checkout, generate the graph once and reuse it until
the next edit. Keep the output private. It includes ignored filenames.

```sh
html=$(just graph)
graphify query "cclip-start.sh" --graph "${html%.html}.json" --depth 1 --budget 800
```

Open the HTML file offline to explore the same graph visually.
Check dynamic references with `just impact`, `just retire` and `just diff-config`.

## Keep reviews independent

Start a fresh `codex review --base <branch>` or `codex review --uncommitted` session. For custom reviews, give `diff-reviewer` only the base, target and criteria. Disable history inheritance or use another session. Copy uncommitted edits into separate worktrees.

For a packaged command use `nix shell .#git .#delta -c git config pager.diff`.
For repeated probes keep links or a path inventory in the disposable checkout.
Resolve again when the revision or inputs change.

```sh
scratch=$(mktemp -d)
nix build .#git -o "$scratch/git"
"$scratch/git/bin/git" config alias.st
nix flake archive --dry-run --json > "$scratch/inputs.json"
hm=$(jq -r '.inputs["home-manager"].path' "$scratch/inputs.json")
rg -n 'configPath' "$hm/modules/programs/starship.nix"
```

The managed Codex Bash hook rejects two or more literal Nix store path
assignments in a command list. Single artifact inspections remain available.
It also rejects direct `cat` reads of logs and JSONL in lists joined with
newlines, `;`, `&&` or `||`. Use `tail -n 40` or a targeted search.
Broad searches such as `rg .` and `grep -R . .` are checked separately.
Pipelines, redirected reads and unsupported shell syntax can pass through.
Keep sensitive data out of tool input.

For check derivations use `just eval-checks` or a single `nix eval`. The Bash hook rejects direct invocation of the memory-intensive jobs evaluator, including literal shell wrappers. This guard cannot resolve arbitrary runtime-generated commands or inspect external scripts.

The hook refuses blanket Git staging, skipped commit checks and explicit force pushes to main or master. Structured output bypasses RTK for the whole command. Unchanged whole-file reads receive a reminder on the second attempt and a redirect on the third. Use line ranges or a filtered search. Set `AGENT_HOOKS_OBSERVE_ONLY=1` in the Codex environment to record exploration decisions without intervening. Inspect `$XDG_CACHE_HOME/agent-hooks/audit.jsonl` with a bounded reader. Session records expire logically after 15 minutes or ten turns. Without a turn ID each eligible invocation counts as a turn. XDG cache paths default to `~/.cache`.

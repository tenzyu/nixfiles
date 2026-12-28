# Read-only inspection

Run these commands from the checkout in the active direnv shell:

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

Run `just impact jay` to list evaluated system and user selections, registration
files and winning local definitions. The remaining sections offer search hints.
A flag mentioned by a module may be optional. Check names and text matches
cannot establish a complete dependency graph.

Run `just retire bluetooth` before removal. Review disabled selections as well
as enabled ones. Before deleting a registration file, search for its basename
with `git grep -F -- bluetooth.nix` to catch explicit imports.
After editing, run `just retire bluetooth HEAD` to include
previous claims. After committing, use `HEAD~1` for the preceding revision.
Retirement reports also accept a name missing from the current configuration.

Claims match the exact Preservation owner. The report includes overlapping
current claims even if their owner changed. Other owner names, guest volumes
and actual on-disk contents require separate inspection. After activation,
run `just persist` on the target to see unclaimed data. The report never deletes
files or contacts the target.

## Compare revisions

```sh
just diff-config                 # HEAD to working tree
just diff-config HEAD~1 HEAD     # previous commit to current commit
just diff-config main WORKTREE
```

The comparison covers system and managed Home Manager derivation paths,
feature selections and Preservation claims. A changed derivation identifies
a changed build recipe. It does not establish a runtime change. Both revisions
must expose the feature inventory through flake-parts’ `debug.flake`. Two refs
that resolve to the same commit share one evaluation. `WORKTREE` stays separate
from Git revisions even when the checkout is clean. Nix sees Git-tracked files, including new
files added to the index. A successful comparison exits zero even with changes.

See the [focused validation commands](ci-validation.md). No command here activates a host or moves data. `nixos-rebuild test` activates units and is not an inspection command. Stop on evaluation, build or permission failure.

## Search and map a checkout

If the tools are missing or you need this revision's packages, run
`nix shell .#graphify .#code-context-engine` from the nixfiles root.
Use the commands below in that shell.

Use a disposable copy of shareable sources. Keep keys, credentials and
private media out of the copy. Both packaged tools work in other Nix projects.

- Run `graphify update .` and `graphify query "services.openssh" --depth 1 --budget 800` to trace
  bindings, lexical references and literal imports. For direct callers try
  `graphify affected NAME --depth 1`. A missing edge cannot rule out a caller.
- Run `cce index` and `cce search "services.openssh.enable"` to find a
  definition by its full attribute path. Exact definitions rank ahead of
  text that mentions the same path.

After moving a file, rerun `graphify update .` or `cce index` in the same
copy. Each tool resolves relative imports against the files it admits.
Neither tool evaluates Nix. Use the evaluated configuration to check dynamic
imports and the final value of an option.

Run `cce-search "SSH host key persistence"` in a trusted checkout. The first
index can take several minutes. Subsequent searches refresh changed files.
Start with the default three hits. Widen with `cce-search --top-k 8 "question"`
if the first results leave a specific gap. This limits hits, not bytes.
Prefer English terms and identifiers with the bundled English embedding model.
Search covers selected tracked source and Markdown files up to 1 MiB, including
working edits. Symlinks, secrets directories and .env names are skipped.
Keep sensitive inputs out of the checkout. The private index under
`$XDG_CACHE_HOME/cce-search` (default `~/.cache/cce-search`) contains source
text. Each checkout has one incremental index writer. Searches use private
copies of the source and index, with copy-on-write where available. The next
search reclaims abandoned copies after an interruption. Query statistics are
discarded with the copy. Check exact names, untracked files and deletions separately with Git.

Start with `just graph zoxide` to follow one feature from host selections
to registration, definitions, source inputs and persisted state. Nearby files
are candidates marked `colocated`. The Nix parser follows literal paths.
For a literal path such as `${./assets}/theme.toml`, the graph records both
the directory and the named file. A directory alone does not imply that
every child is imported. Simple filename globs produce inferred `matches` edges.
Dynamic paths may be missing.

To query the whole checkout, generate the graph once and reuse it until
the next edit. Keep the output private. It includes ignored filenames.

```sh
html=$(just graph)
graphify query "cclip-start.sh" --graph "${html%.html}.json" --depth 1 --budget 800
```

Open the HTML file offline to explore the same graph visually.
Check dynamic references with `just impact`, `just retire` and `just diff-config`.

## Keep reviews independent

For an authorized independent review, start a fresh Codex session with
`codex review --base <branch>` or `codex review --uncommitted`. For a
custom brief, use the managed `diff-reviewer` role with history inheritance
disabled. Pass the base, target and acceptance criteria. If the client
cannot isolate history, use a separate session. A separate worktree needs
its own copy of any uncommitted changes.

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

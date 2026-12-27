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
as enabled ones. After editing, run `just retire bluetooth HEAD` to include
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
must expose the feature inventory. Nix sees Git-tracked files, including new
files added to the index. A successful comparison exits zero even with changes.

See the [focused validation commands](ci-validation.md). No command here activates a host or moves data. `nixos-rebuild test` activates units and is not an inspection command. Stop on evaluation, build or permission failure.

## Search and map a checkout

Run `just search "SSH host key persistence"` in a trusted checkout. The first
index can take several minutes. Subsequent searches refresh changed files.
Prefer English terms and identifiers with the bundled English embedding model.
Search covers selected tracked source and Markdown files up to 1 MiB, including
working edits. Symlinks, secrets directories and .env names are skipped.
Keep sensitive inputs out of the checkout. The private index under
`$XDG_CACHE_HOME/cce-search` (default `~/.cache/cce-search`) contains source
text. Check exact names, untracked files and deletions separately with Git.

Run `just graph` for the overview or `just graph zoxide` for one feature with
its effective definition sites. Open the printed HTML offline. The adjacent
`graph.json` supports `graphify explain zoxide --graph /path/to/graph.json`.
Both files are private snapshots. Regenerate after edits. The overview omits
unselected defaults. Edges describe selections and persistence, not every
possible caller. Use `just impact`, `just retire` and `just diff-config`
to check a change against its base.

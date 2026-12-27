---
name: verify-nixfiles
description: Verify the nixfiles CLI on neko7 after changes to just recipe discovery, kernel recipes, workload image names, or Nix CI checks.
---

# Verify nixfiles

## Launch

From the repository root on neko7, select a reviewed commit. Use Git, Python 3, just, Nix and jq from the host.

```sh
v=.agents/skills/verify-nixfiles/verify
rev=$(git rev-parse HEAD)
"$v" doctor "$rev"
```

Each invocation creates a private local clone, checks out the commit and runs the CLI directly. Uncommitted edits are excluded. No server starts.

Run `"$v" --help` and select the affected drives at the same revision.
Use `images` with `fixture` for workload discovery and `ci` with `validation`
for [CI changes](../../../docs/cookbook/ci-validation.md). Listing recipes
does not exercise builds. A cached result covers only that derivation.

Use reviewed recipes. Commands retain host access and may populate the Nix
store. Do not activate systems, operate services or publish refs.

Require the helper's `PASS`. Keep the printed evidence directory and report
the revision, commands, results and skipped integration checks. Copy evidence
before temporary files expire.

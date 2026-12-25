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

## Doctor

Require `PASS`. The helper checks the revision and runs `just --list` before each drive. Stop if the listing lacks `images` or the `kernel` module.

## Drive

Choose the affected entries in the [feature map](features/README.md). For example, run `"$v" images "$rev"`. Use only reviewed recipes. The clone isolates files, but commands still have host access. Nix may fetch inputs and populate the store.

## Evidence

Keep the printed `/tmp/verify-nixfiles.*` directory. Report the revision, command, stdout, stderr, exit code and skipped checks. Require the mapped result, an empty Git `status` including ignored files and the helper's `PASS` file. A command can exit zero and fail an assertion. Copy proof before temporary files expire.

## Cleanup

The helper removes its own clone on success or failure. Confirm no scratch directory remains under the printed path. Keep the evidence files. No activation, service operations or ref publication belong in this workflow.

## Helpers

`verify FEATURE [REVISION]` defaults to HEAD. Run `"$v" --help` for accepted features.

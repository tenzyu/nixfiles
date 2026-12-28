---
name: verify-nixfiles
description: Verify the nixfiles operator CLI on neko7 after changes to just recipe discovery, kernel commands, workload image names, CI selection or Nix validation.
---

# Verify nixfiles

## Launch

Start at the repository root on neko7 with Git, Python 3, just, Nix and jq on PATH.
Use a reviewed commit. The helper excludes uncommitted edits.

```sh
v=.agents/skills/verify-nixfiles/verify
rev=$(git rev-parse HEAD)
"$v" --help
```

Each invocation creates a private local clone, checks out the requested commit
and runs short-lived commands. No server or PTY is needed. Clones are separate
but share the host's Nix store and caches. Run build drives serially.
Recipes retain host access. Do not activate systems, operate services or publish refs.

## Doctor

```sh
"$v" doctor "$rev"
```

Expect a private evidence directory and `PASS`. In that directory, check
`revision` against `$rev` and `doctor.stdout` for the images recipe and kernel
module. Every drive repeats this check in its own clone. After any failure
inspect the evidence, run doctor again and retry in a fresh clone.

## Drive

Choose the affected behavior in the [feature map](features/README.md).
For example, run `"$v" just "$rev"` to compare the default recipe with the
listing. Use the same commit for every drive in a pass. The executable
[verify](verify) owns the commands and assertions.

## Evidence

Keep the printed `/tmp/verify-nixfiles.*` directory for **each** invocation.
Compare the step's `.command`, `.stdout`, `.stderr` and `.exit` files with the
expected result in the map. Require a zero exit, an empty `status` including
ignored paths, and a `PASS` file. Report the revision, evidence paths and
unverified integration checks. A cached output covers only that derivation.
A clean clone says nothing about network use or writes outside it.

## Cleanup

The helper removes the checkout on normal exit and handled failures.
Check that the evidence files remain and no scratch directory remains inside
the printed directory. If interrupted, inspect the directory and remove only
that run's abandoned clone after its processes exit. Preserve diagnostics
including `failure` when present. Copy evidence before temporary files expire.

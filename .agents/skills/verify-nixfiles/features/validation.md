# CI and validation

## Sub-features

Contributors can run CI selection regression cases and compare the
default validation build with its declared membership.

## How to get to it (user POV)

Run `just check-ci` for the planner tests. Inspect `just validation-plan`
and build its focused checks with `just check`.

## Driving it with verify

```sh
"$v" ci "$rev"
"$v" validation "$rev"
```

Look for a nonzero test count and final `OK` in `ci.stderr`. The
[planner tests](../../../../modules/ops/ci-selection/test_plan.py) use disposable Git
history. They do not report jobs selected for the current checkout.

In `plan.stdout`, confirm that the check under review has its intended
placement. For deferred checks, inspect both `runBy` and `reason`. The helper verifies that focused checks
include patched checks and exclude deferred ones. It compares the names
in the built output (`members.json`) with that focused list and checks
that no result link remains in the clone. A check missing from both the
plan and the build still requires review.

## Gotchas

The [aggregate](../../../../modules/checks/validation.nix) excludes deferred
checks. Record those separately using the
[CI guide](../../../../docs/agent/playbooks/ci-validation.md). Local planner success
does not prove that a hosted workflow ran.

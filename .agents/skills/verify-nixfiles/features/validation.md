# CI and validation

## Sub-features

Contributors can check which changes trigger CI and build the default
validation set before submitting a change.

## How to get to it (user POV)

Use `just check-ci` for the PR planner and `just check` for Nix validation.

## Driving it with verify

```sh
"$v" ci "$rev"
"$v" validation "$rev"
```

Look for a nonzero test count and final `OK` in `ci.stderr`. The
[planner tests](../../../../scripts/ci/test_plan.py) use disposable Git
history. The build must return an existing output in `validation.stdout`
without leaving a result link in the clone.

## Gotchas

The [aggregate](../../../../modules/checks/validation.nix) excludes deferred
checks. Record those separately using the
[CI guide](../../../../docs/cookbook/ci-validation.md). Local planner success
does not prove that a hosted workflow ran.

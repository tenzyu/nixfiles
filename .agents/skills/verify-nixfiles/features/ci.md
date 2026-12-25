# CI checks

Test pull request selection and build the local validation aggregate.

## Sub-features

- `ci` runs planner tests.
- `validation` builds the aggregate.

## How to get to it (user POV)

Run `python3 -B scripts/ci/test_plan.py` or the [validation build](../../../../docs/cookbook/ci-validation.md).

## Driving it with verify

Preconditions: Doctor passes. Allow time and store space for the aggregate.

- `"$v" ci "$rev"` reports a positive test count and `OK` in `ci.stderr`.
- `"$v" validation "$rev"` returns an existing store path in `validation.stdout` and leaves no result link.

## Gotchas

Planner tests use disposable Git repositories. Report excluded integration jobs separately. A cached output proves availability only for that derivation.

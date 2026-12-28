# Image discovery

## Sub-features

Operators can list workload images in plan order. The recipe fixture
checks discovery against a small independent workload definition.

## How to get to it (user POV)

Run `just images` to see names and `just check instance-recipes` to verify
the operator recipes.

## Driving it with verify

```sh
"$v" images "$rev"
"$v" fixture "$rev"
```

Compare each line of `images.stdout` with the corresponding name in
`workloads.stdout`. Check for missing, extra or reordered names. The second
drive must return an existing check output in `fixture.stdout`.

## Gotchas

The listing and plan share a data source. Keep the
[fixture](../../../../tools/operator/instance-recipes.nix) in the proof
so an unrelated package cannot silently become a workload. Neither drive
proves a guest image boots.

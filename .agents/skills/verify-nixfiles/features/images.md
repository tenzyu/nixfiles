# Image discovery

## Sub-features

Operators can list workload images in plan order. The fixture runs the
recipe against the evaluated release plan alongside an unrelated image
package and compares the result with the declared workload names.

## How to get to it (user POV)

Run `just compute images` to see names and `just check workload-images` to verify
the workload listing.

## Driving it with verify

```sh
"$v" images "$rev"
"$v" fixture "$rev"
```

The helper compares each line of `images.stdout` with the corresponding
name in `workloads.stdout` and checks that the output in `fixture.stdout`
exists. Confirm that the names include the workloads you intended to ship.

## Gotchas

The listing and plan share a data source. Keep the
[fixture](../../../../modules/workloads/releases.nix) in the proof
so an unrelated package cannot silently become a workload. Neither drive
proves a guest image boots.

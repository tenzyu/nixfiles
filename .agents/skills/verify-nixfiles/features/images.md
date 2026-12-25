# Workload images

Discover workload names available for image builds.

## Sub-features

- `images` lists names from the real flake.
- `fixture` runs the instance recipe check.

## How to get to it (user POV)

Run `just images` or build `.#checks.x86_64-linux.instance-recipes` with `nix build --no-link`.

## Driving it with verify

Preconditions: Nix can resolve the pinned inputs. The fixture requires a revision exposing the check.

- `"$v" images "$rev"` compares `images.stdout` with the names in `workloads.stdout` from the CI plan.
- `"$v" fixture "$rev"` returns an existing store path in `fixture.stdout`.

## Gotchas

Package attributes such as `neko7-immich-image` fail the names check. Fixture success alone leaves real discovery unverified.

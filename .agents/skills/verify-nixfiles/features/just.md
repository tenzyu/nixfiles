# Recipe discovery

See the available commands from the repository root.

## Sub-features

- `doctor` lists recipes explicitly.
- `just` opens the default listing.

## How to get to it (user POV)

Run `just --list` or `just`.

## Driving it with verify

Preconditions: Launch completed.

- `"$v" doctor "$rev"` shows `images` and `kernel ...` in `doctor.stdout`.
- `"$v" just "$rev"` produces identical output in `just.stdout`.

## Gotchas

Listing a recipe proves discovery only.

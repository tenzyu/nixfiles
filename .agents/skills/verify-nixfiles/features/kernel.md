# Kernel recipes

Find kernel commands without starting a build.

## Sub-features

- `kernel` lists the nested recipes.

## How to get to it (user POV)

Run `just --list kernel`. The grouped module also opens with `just kernel`.

## Driving it with verify

Preconditions: Doctor sees the grouped module.

- `"$v" kernel "$rev"` lists `build`, `lab`, `warm` and `plan` in `kernel.stdout`.

## Gotchas

At `9effa88`, bare `just kernel` starts a build. The helper exercises only the explicit list command.

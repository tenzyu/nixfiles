# Command discovery

## Sub-features

Operators can discover top-level commands without arguments and inspect
kernel operations without selecting a host action.

## How to get to it (user POV)

Run `just` at the checkout root. Use `just kernel` or `just --list kernel` for kernel help.

## Driving it with verify

```sh
"$v" just "$rev"
"$v" kernel "$rev"
```

In the first directory, `just.stdout` must match `doctor.stdout` exactly.
In the second, `kernel-help.stdout` must match `kernel.stdout` and offer
build, lab, warm and plan. For group changes or other renames, inspect
the affected headings and commands in both listings. The helper checks
entry-point equality and selected names, not every group or recipe.

## Gotchas

Listing [kernel recipes](../../../../modules/ops/kernel/justfile) exercises
discovery only. It does not build a kernel or launch a lab machine.

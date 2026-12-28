# Command discovery

## Sub-features

Operators can discover top-level commands without arguments and inspect
kernel operations without selecting a host action.

## How to get to it (user POV)

Run `just` at the checkout root. Run `just --list kernel` for kernel help.

## Driving it with verify

```sh
"$v" just "$rev"
"$v" kernel "$rev"
```

In the first directory, `just.stdout` must match `doctor.stdout` exactly.
In the second, `kernel.stdout` must offer build, lab, warm and plan.
A missing group or renamed command is visible before any build starts.

## Gotchas

Listing [kernel recipes](../../../../scripts/kernel/justfile) exercises
discovery only. It does not build a kernel or launch a lab machine.

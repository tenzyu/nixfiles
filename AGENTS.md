# Instructions for agents

Use [MEMORY.md](MEMORY.md) to locate the relevant source or runbook. Read only what the task needs. Preserve explicit host feature selections, native module semantics and existing behavior.

Use source for declarations and [evidence](docs/memory/evidence.md) for test and runtime claims. Verify the affected native Nix checks ([commands](docs/cookbook/ci-validation.md)). Update the affected canonical page when a decision changes. Keep dated observations and failed experiments at immutable commit or CI links. Check local documentation links.

Follow [configuration decisions](docs/memory/decisions.md). Never activate or reboot hosts, change live data or secrets, publish services, or merge PRs without explicit approval.

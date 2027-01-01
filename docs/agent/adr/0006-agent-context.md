# Agent context on neko7

Accepted for tenzyu on neko7.

[CCE](https://github.com/elara-labs/code-context-engine) uses the packaged [Nix grammar](https://github.com/nix-community/tree-sitter-nix) for binding search. [Graphify](https://github.com/Graphify-Labs/graphify) extracts bindings and literal inputs. Checkout graphs add Git inventory, evaluated selections and Preservation ownership. Syntax cannot resolve imports, overrides or host choices. Review the diff and both revisions for dynamic callers.

Limit automatic indexing to trusted projects in `~/.nixfiles`, under `~/dev` and in previously indexed roots. A local `core.hooksPath` overrides the global dispatcher. Existing indexes persist after you disable a tool.

Treat hook feedback as advisory for unsupported shell syntax. Verify caller and test hints from `diff-blast` against both revisions.

Headroom 0.44.0 supports one upstream per API family on each listener. Declare isolated listeners under `local.headroom.instances.<name>`, which publish typed endpoints into `local.ai.proxies.<name>` rather than importing private Headroom internals across features. Never infer trust from a model or provider name; test wire protocol, credential routing and recovery with mock endpoints before adding an adapter.

Coding Agent tools (`graphify`, `code-context-engine`, `rtk`, `headroom`, `agent-harness`) publish capabilities and proxies into the typed L1 `local.ai.*` registry (`just contracts`), and agent clients (`codex`, `t3code`/Antigravity) register under `local.ai.clients.<name>` rather than duplicating pairwise integration glue. `agent-harness` supplies the launcher shared by PATH and absolute hook commands. The adapters call `harness guard hook` for JSONL telemetry (`$XDG_CACHE_HOME/agent-hooks/events.jsonl`), the role boundary (session-scoped via `$orchestrator` or `[role:orchestrator]`, released by `$orchestrator-off` or `[role:default]`, also enforced by `AGENT_ROLE=orchestrator`), and card injection (active under `HARNESS_ARENA_CARD` or `[deck:X]` tags).

Nixfiles supplies a shared entry point and the T3 client adapter. A user-owned
Nix profile selects the harness independently of system and T3 generations.
[Initialize the manager](../../human/cookbook/t3code-neko7.md#harness-releases)
from a trusted committed checkout before activation. The manager uses the
harness flake's launcher, package, checks and locked dependencies. Activation
does not build or select releases. Missing executables fail closed in hooks.
Manual commands arrive through hooks. T3 reads the selected catalog and
nixfiles leaves provider skill discovery alone.

Keep the Responses patch until the unmodified WebSocket test passes upstream. Retrieve missing evidence by hash.

Keep Google sign-in and model requests in agy. Antigravity and Codex share a volatile recovery store. Keep the original output if compression or recovery fails.

Antigravity wraps three fail-open orchestration hooks around native execution. Large `exit_plan_mode` plans are written atomically to the artifact `scratch/` directory and replaced with a pointer so the harness echo does not duplicate the full plan. `task_status` is denied for tasks whose completion notification already delivered the result body inline, while notifications that omit the body, post-checkpoint calls, and follow-up sends pass through. `PreInvocation` suppresses intermediate wakes while async siblings in a non-race parallel batch are still running, failing open on errors, cancellations, races, or batches older than 15 minutes. Set `AGENT_HOOKS_OBSERVE_ONLY=1` to audit without acting or `AGY_DELEGATE_BARRIER=0` to disable the wave barrier. All three hooks require signed-in live verification before relying on them.

Test each client's native hooks, instructions and recovery before enabling it. Replay the shared command cases and verify native execution in a signed-in session. Commands outside those hooks bypass policy.

Record decisions in Git and ADRs. Codex review defaults to read-only with role instructions. Callers control history isolation and visible revisions.

See [inspection](../playbooks/inspect.md) for limits and usage.

# Agent context on neko7

Accepted for tenzyu on neko7.

Use [CCE](https://github.com/elara-labs/code-context-engine) for local discovery.
The packaged [Nix grammar](https://github.com/nix-community/tree-sitter-nix)
splits bindings for search. Syntax alone cannot determine the result of
module imports, overrides or host selections.

The packaged [Graphify](https://github.com/Graphify-Labs/graphify) extracts
Nix bindings and literal inputs in any project. The checkout view reuses
that extractor and adds Git inventory, evaluated feature selections and
Preservation ownership. Review the Git diff and both revisions for
dynamic callers.

Home Manager adds guidance to Codex when each tool is enabled. Keep RTK and
Headroom on the existing output path. Run discovery on demand per checkout.
Avoid global watchers, shared session history and editor configuration writes.
Disable either feature independently to remove its package and instructions.
Cached indexes remain local until removed.

See [inspection](../cookbook/inspect.md) for usage and limits.

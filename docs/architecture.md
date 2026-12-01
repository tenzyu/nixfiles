# Configuration architecture


## Architecture

### Entry and registry

`flake.nix` explicitly imports `modules/_internal/configurations/default.nix` and `import-tree ./modules`, `import-tree ./tests/checks` and `tools/operator/flake-module.nix` into flake-parts. `import-tree` excludes the `_internal` directory. The module tree contains no separate flake. Checks have their own registration boundary under tests/checks. `modules/50-features/<domain>/*.nix` registers `flake.modules.nixos.<name>`, `flake.modules.homeManager.<name>`, optional `flake.local.featurePolicies.<name>`, and checks. Hosts in `modules/00-hosts/` contribute `configurations.nixos.<host>.module`.

```text
import-tree -> flake-parts -> flake.modules registrations
                            -> typed configurations.*.<name>.module
                            -> compacted seed + registered modules
                            -> NixOS (including embedded Home Manager) or standalone Home Manager
```

### Responsibility boundary

`default.nix` imports the flake-parts registry and exposes `debug.options`. `configurations.nix` instantiates NixOS and standalone Home Manager. `materializers/options.nix` shares the common user and context declarations between the typed seed and the target modules. Feature names in both stages come from the public `flake.modules` entries.

The typed `attrsOf` / `submodule` entries expose `local.features`, `local.users` and context fields to nixd through `debug.options`. Plain `types.deferredModule` would forward definitions to the target evaluator directly. Its `getSubOptions` in the pinned Nixpkgs exposes only `_module`, so this adapter retains the typed seed.

### Projection rules

- `local.features.<name>.enable` selects a system feature. `local.users.<user>.features.<name>.enable` selects a user feature.
- The seed drops nullable `null` definitions and forwards explicit `false` / `true` into NixOS and standalone Home Manager at regular priority. The adapter retains the typed host seed's user selection separately from the evaluated NixOS user feature value. Embedded Home Manager emits a definition when the host selection is non-null **or** the native NixOS user feature is effectively true. The emitted value is the native-effective bool. When the effective NixOS user feature is `false` and the host does not select it, the adapter emits no definition. Home Manager defaults then determine the value.
- `local.context.systemStateVersion` accepts the host's verified initial NixOS compatibility version. The adapter projects it as a regular `system.stateVersion` definition. It wins over native `mkDefault`, conflicts with a different regular definition, and yields to native `mkForce`. Leaving it unset uses the Nixpkgs definition.
- For enabled users, `local.users.<user>.context` supplies the account home directory, wheel membership, and Home Manager's `local.user` fields. It also supplies the defaults for `home.homeDirectory` and `home.stateVersion`. Embedded Home Manager uses `useGlobalPkgs = true` and `useUserPackages = true` and loads the registered Home Manager modules through `sharedModules`.
- The Home Manager `nh` feature installs `nh` and sets its `NH_OS_FLAKE` session variable when `local.context.flakePath` is set.
- Standalone `configurations.homeManager` uses the same Home Manager feature registrations. The three current host declarations are NixOS configurations.

Priorities on typed seed fields resolve against other seed definitions before projection. For example, a seed `mkForce` can win inside the seed, then a target `mkForce` can override the compacted value. Freeform target options and a literal `imports` list can pass through the seed. Target imports and registered feature modules evaluate against the native target `config`; a function evaluated as a seed sees the seed's `config`.

NixOS uses `system.stateVersion` to select defaults for persistent state. The Nixpkgs revision determines OS upgrades. Home Manager uses each user's independent `homeStateVersion`. [NixOS option reference](https://nixos.org/manual/nixos/stable/options#opt-system.stateVersion)

### Selection vs. effective feature state

Feature selection has three distinct levels: the typed host `null | false | true` authoring decision, the NixOS `local.users.<name>.features` effective `bool`, and the Home Manager `local.features` effective `bool`. The two module systems merge independently. A host explicit `false` defeats an HM `mkDefault true`, while host `null` allows that soft default. NixOS user-level `mkForce` can change the value emitted into HM, but does not transport its priority wrapper into HM. Existing external positive user-feature contributions continue to project into HM. See [ADR-0001](https://github.com/tenzyu/nixfiles/blob/50c01ab9271400d149c93593fa4c3e9cba47332f/docs/adr/0001-canonical-feature-semantics.md).

### Cross-scope feature invariant

A feature selected through `local.users.<user>.features` implies the same-named NixOS feature via `mkDefault true` when a NixOS counterpart exists. The NixOS module asserts that the implied feature is enabled. For example, neko5 selects Steam in the user feature list and the adapter enables its NixOS module, which sets `programs.steam.enable`. For Zsh, the NixOS feature also assigns Zsh as the login shell to users who select it through that path.

### Package policy

Feature policy declarations are not blanket package authorization. The NixOS materializer aggregates enabled system and user feature policy into `local.nixpkgsPolicy`, then maps to `nixpkgs.config.allowUnfreePredicate` and `permittedInsecurePackages`. The unfree predicate uses a name-indexed `lib.genAttrs` set and `builtins.hasAttr`; the original scoped policy semantics remain unchanged. Standalone Home Manager has a separate materializer.

### Semantic value composition

The shared [composition library](#named-composition-of-ordinary-nix-values) supplies `namedPipeline`, `namedDisjoint` and `overrideExisting` **for ordinary Nix values**. The adapter uses named stages when projecting typed seeds and explicitly checks disjoint or intentionally replaced fields when composing its input data. These functions do not introduce an alternate NixOS module evaluator.

Value transformations (`lib.pipe`), overlay fixed points (`lib.composeManyExtensions`) and option definitions (`imports`, `lib.mkMerge`, type/priority merging) have different semantics. For actual NixOS/Home Manager settings, retain native module definitions and inspect `options.<path>.definitionsWithLocations` when source provenance matters.

### Verification interfaces

`nix build -L --no-link .#checks.x86_64-linux.framework` runs native Nix tests of typed options, projection, priority, direct imports, user policy and standalone Home Manager. Host-policy checks separately cover actual NixOS configurations. Verify live nixd completion and activation separately.

See [host declarations](../modules/00-hosts), [decisions](#configuration-decisions), and [roadmap](../ROADMAP.md).

### Native option ownership

Use the narrowest native option. System services and privileges belong to NixOS. User configuration belongs to Home Manager. Use `xdg.configFile` for XDG files, `programs.<name>` for application settings, and `services.udev.packages` when an early udev rule must precede the seat rules. Scope package exceptions through `flake.local.featurePolicies.<feature>`.

Keep host identities in host declarations. Use the matching `local.features.<name>.enable` guard. Cross-feature effects belong under `60-integrations`. Look up options against the locked Nixpkgs and Home Manager versions.

### Host networking

Register static addresses, bridges, private links and shared HTTP endpoints in `modules/00-hosts/<host>/network.nix` under `networking.hosts.<host>`. The typed flake-parts option is defined in `modules/10-foundations/networking.nix`. Consumers reference the named entry; `authority` and `url` derive from the bind target and port. Native options remain authoritative where they already describe the complete listener (for example OpenSSH).

Endpoint registration is not ingress permission. The separate `tailnetHttpsRoutes` entry describes a target for the existing explicitly approved Serve restore; it does not create a route. Keep firewall, service lifecycle and external-provider state with their native owners. Incus/DHCP own dynamic addresses. Do not add a second runtime registry.

`nix build -L --no-link .#checks.x86_64-linux.network-authority` changes T3 and MCP ports independently in the flake module graph and verifies their evaluated listeners, routes/probes or bind/firewall policies, plus unrelated endpoint stability.

For observability, native Prometheus and exporter ports own their server-side scrape consumers. Grafana's datasource and whitelist follow the Prometheus port; Incus's native metrics listener owns its scrape target. Keep telemetry on the approved loopback boundary. The dashboard's browser links use the operator's SSH **client-side** forwarding ports, which are separate from remote listener ports. The `framework` check mutates native listener ports and verifies their dependent consumers without altering the preview target.

## Configuration decisions

### Configuration and state

- Preserve the explicit typed feature interface and native NixOS/Home Manager merging. See [architecture](#architecture) and [ADR-0001](https://github.com/tenzyu/nixfiles/blob/50c01ab9271400d149c93593fa4c3e9cba47332f/docs/adr/0001-canonical-feature-semantics.md).
- Prefer native application settings and on-demand inspection. Do not enforce a global HOME layout or migrate data for naming alone. The existing migration engine remains in place. Its retirement requires separate review. See [ADR-0003](https://github.com/tenzyu/nixfiles/blob/50c01ab9271400d149c93593fa4c3e9cba47332f/docs/adr/0003-home-layout-reuse-first.md) and [HOME migration](../assets/home-layout/README.md).
- Preserve ambiguous copies and journal state. A generation rollback does not reverse data movement or application schema changes.
- Use native Nix GC. Do not add another reachability or generation-pruning system. See [store maintenance](operations.md#nix-store-maintenance).

### Services and access

- Keep one writer per persistent application database. The unselected OpenCode service requires a separate migration and recovery plan. See [OpenCode migration](remote-development.md#neko7-の-opencode-user-service-を移行する).
- Preserve Minecraft's existing world, service identity, lifecycle lock, and uncertain-job guard. A failed backup after stop must not automatically restart the service. See [Minecraft backup](games.md#back-up-minecraft-and-recover-failed-operations).
- Keep credentials outside Git and the Nix store. Preserve Tailscale identity. A provider flag does not prove provisioning. See [secrets](security.md#secrets-and-native-tailscale-lifecycle).
- Do not expose neko7 through its public uplink. Use authenticated Tailnet access or the approved Cloudflare private CIDR route for MCP. Never use Funnel or a public origin. See [MCP](remote-development.md#neko7-remote-mcp).

### Application boundaries

- SplitCast owns capture, encoding, transport and product acceptance upstream. nixfiles consumes its pinned artifacts. See [consumer](splitcast.md#splitcast-consumer).
- Preserve Jay Direct Scanout and scoped osu! audio policy. Compositor counters do not prove physical latency. See [desktop](desktop.md#operate-and-verify-the-neko5-desktop-and-gamescope).
- Parsec owns existing saved settings and controller mappings. Seed only missing files. See [Parsec review](../assets/parsec-activation/README.md).
- Keep safety operations and tests with actual consumers. Do not create speculative cross-language APIs or replace the HOME migration engine in unrelated cleanup.

[Historical decisions and receipts](https://github.com/tenzyu/nixfiles/blob/12f85998d7e3a579702536ffcf441bd750f34060/docs/memory/decisions.md) retain the detailed prior evidence. [Roadmap](../ROADMAP.md) tracks outstanding acceptance.

## Named composition of ordinary Nix values

[Implementation](../modules/_internal/configurations/lib/composition.nix) · [Tests](../tests/framework/shared.nix)

Nix has three forms of composition:
- Pure value transformation: `lib.pipe`.
- Fixed-point overlay extension: `lib.composeManyExtensions` / `lib.extends`.
- NixOS module definitions: `imports`, `lib.mkMerge` and type/priority merge.

These are not equivalent. In particular, Nix attrset `//` is a **shallow
overwrite**, not NixOS option merging. A shallow overwrite cannot preserve the type and priority rules of NixOS option merging.

`modules/_internal/configurations/lib/composition.nix` defines `namedPipeline {label; steps;}` for ordinary Nix values. The function returns an attribute set with `stageNames` and `run`. Each stage has a distinct, nonempty `name`
and a `run` function. `namedPipeline` uses `lib.pipe` and adds `builtins.addErrorContext` for each stage.

Example:

```nix
let
    composition = import ./modules/_internal/configurations/lib/composition.nix {inherit lib;};
    projection = composition.namedPipeline {
        label = "example-projection";
        steps = [
            {name = "read-typed"; run = x: x.module;}
            {name = "drop-null"; run = lib.filterAttrs (_: x: x != null);}
            {name = "emit-target"; run = x: {config = x;};}
        ];
    };
in projection.run source
```

The NixOS and Home Manager seed materializers each identify
the phases `read-typed`, `compact-optional-fields` and
`emit-native-module`. The materializers retain the previous result, typed options, nixd completion, and definition priority.

### Edge cases and limits

- Nix uses lazy evaluation. `addErrorContext` covers evaluation of the stage result
  only to weak head normal form. It cannot promise that errors in lazily
  forced nested values later always include the stage name.
- Do not apply `deepSeq` to every intermediate result. It can force large graphs,
  alter performance and reveal recursive evaluation cycles.
- The helper does **not** deep-merge attrsets, change option priorities,
  wrap `mkIf`, implement a new type system, or reorder overlay definitions.
- Duplicate names and malformed stages fail rather than being overwritten.
- `flake.lib.helpers.composition` exposes the helper without replacing
  `pkgs.lib` or the native module system.

Tests cover stage order, identity, invalid stages and Nix module wrapper
preservation. Existing `framework-seed` and all-host evaluations cover
the real projection contract.

Sources: [Nixpkgs lib](https://nixos.org/manual/nixpkgs/stable/),
[Nix builtins](https://nix.dev/manual/nix/2.35/language/builtins.html),
[NixOS modules](https://nixos.org/manual/nixos/stable/).

### Named disjoint layers and deliberate replacement

The existing `lib.unionOfDisjoint` fails on overlapping *accessed* keys,
but does not record which source supplied each key. `namedDisjoint` checks key ownership and records the source layer.
It fails on overlapping keys when evaluation demands the merged attrset,
without forcing the layer's values.

```nix
let
    result = composition.namedDisjoint {
        label = "home-context";
        layers = [
            {name = "shared"; attrs = {flakePath = "/repo";};}
            {name = "home"; attrs = {homeStateVersion = "26.05";};}
        ];
    };
in {
    values = result.merged;
    provenance = result.owners; # {flakePath = "shared"; homeStateVersion = "home";}
}
```

`overrideExisting {label; base; replacements;}` is an explicitly named,
shallow replacement. Unlike `lib.overrideExisting`, it **rejects keys
absent from the original attrset** instead of silently ignoring them. It
is intended for schema-shape adjustments in ordinary Nix data, such as
changing existing required seed options to nullable ones.

Neither helper operates on native NixOS option-definition wrappers such as
`lib.mkIf` or `lib.mkMerge`; those always belong in `lib.evalModules`.
`namedDisjoint` validates top-level keys only, never recursively merges
paths, and does not force nested attribute values. For thousands of known-compatible layers, `lib.mergeAttrsList` is the native alternative with lower merge cost for large inputs.

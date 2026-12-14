# Architecture

## Entry and registry

`flake.nix` explicitly imports `modules/_internal/configurations/default.nix` and `import-tree ./modules` into flake-parts. `import-tree` excludes the `_internal` directory. The directory contains no separate flake. `modules/50-features/<domain>/*.nix` registers `flake.modules.nixos.<name>`, `flake.modules.homeManager.<name>`, optional `flake.local.featurePolicies.<name>`, and checks. Hosts in `modules/00-hosts/` contribute `configurations.nixos.<host>.module`.

```text
import-tree -> flake-parts -> flake.modules registrations
                            -> typed configurations.*.<name>.module
                            -> compacted seed + registered modules
                            -> NixOS (including embedded Home Manager) or standalone Home Manager
```

## Responsibility boundary

`default.nix` imports the flake-parts registry and exposes `debug.options`. `configurations.nix` instantiates NixOS and standalone Home Manager. `materializers/options.nix` shares the common user and context declarations between the typed seed and the target modules. Feature names in both stages come from the public `flake.modules` entries. `lib/features.nix` owns selection, schema and projection semantics; the runtime helper interface exposes the same enable predicates.

The typed `attrsOf` / `submodule` entries expose `local.features`, `local.users` and context fields to nixd through `debug.options`. Plain `types.deferredModule` would forward definitions to the target evaluator directly. Its `getSubOptions` in the pinned Nixpkgs exposes only `_module`, so this adapter retains the typed seed.

## Projection rules

- `local.features.<name>.enable` selects a system feature. `local.users.<user>.features.<name>.enable` selects a user feature.
- The seed drops nullable `null` selections and forwards explicit booleans at regular priority. NixOS user feature options retain the same three-valued selection type. Embedded Home Manager emits only non-null selections after NixOS priority resolution. A native `false` disables a feature even without a host seed selection; `mkForce null` restores delegation to Home Manager defaults. The effective NixOS system and Home Manager feature options remain boolean.
- `local.context.systemStateVersion` accepts the host's verified initial NixOS compatibility version. The adapter projects it as a regular `system.stateVersion` definition. It wins over native `mkDefault`, conflicts with a different regular definition, and yields to native `mkForce`. Leaving it unset uses the Nixpkgs definition.
- For enabled users, `local.users.<user>.context` supplies the account home directory, wheel membership, email metadata and `home.stateVersion` default. The native Home Manager NixOS integration derives `home.username` and `home.homeDirectory` from the effective NixOS account. Consume native identity options; `local.user.email` is the only additional runtime user metadata. Embedded Home Manager uses `useGlobalPkgs = true` and `useUserPackages = true` and loads registrations through `sharedModules`. The native `osConfig` argument identifies the embedded OS; the standalone adapter explicitly supplies null.
- The Home Manager `nh` feature installs `nh` and sets its `NH_OS_FLAKE` session variable when `local.context.flakePath` is set.
- Standalone `configurations.homeManager.<name>.module` uses the same registrations. Its typed `local.user.{name,homeDirectory,stateVersion}` fields emit native `home.{username,homeDirectory,stateVersion}` defaults through a separate imported module. Direct native definitions retain their normal priorities; the identity fields do not survive in the target metadata. The adapter supplies the exact flake output key as a module argument, independent of the network hostname. Neither target exposes a writable copy of its output identity. The three current host declarations are NixOS configurations.

Priorities on typed seed fields resolve against other seed definitions before projection. For example, a seed `mkForce` can win inside the seed, then a target `mkForce` can override the compacted value. Freeform target options and a literal `imports` list can pass through the seed. Target imports and registered feature modules evaluate against the native target `config`; a function evaluated as a seed sees the seed's `config`.

NixOS uses `system.stateVersion` to select defaults for persistent state. The Nixpkgs revision determines OS upgrades. Home Manager uses each user's independent `homeStateVersion`. [NixOS option reference](https://nixos.org/manual/nixos/stable/options#opt-system.stateVersion)

## Selection vs. effective feature state

The typed seed and NixOS user options carry selection (`null | false | true`); target system and Home Manager options carry effective booleans. The two module systems merge independently. A native NixOS user selection projects after priority resolution without transporting priority wrappers; `null` emits no Home Manager definition. See [ADR-0001](../adr/0001-canonical-feature-semantics.md).

## Cross-scope feature invariant

A feature selected through `local.users.<user>.features` implies the same-named NixOS feature via `mkDefault true` when a NixOS counterpart exists. The NixOS module asserts that the implied feature is enabled. For example, neko5 selects Steam in the user feature list and the adapter enables its NixOS module, which sets `programs.steam.enable`. Register a NixOS counterpart only for an actual system capability. A Home Manager-only application's policy is collected from its effective Home Manager feature; it needs no empty system module or system-only admission switch. Empty Home Manager registrations for real system-managed user capabilities (such as group membership) retain their user-selection role. For Zsh, the NixOS feature also assigns Zsh as the login shell to users who select it through that path.

## Package policy

Feature policy declarations are typed by the public feature registry, so missing or private feature names cannot register policy. The NixOS materializer takes the union of effective system and evaluated Home Manager feature sets; standalone Home Manager takes its own effective feature set. Package exceptions become `nixpkgs.config.allowUnfreePredicate` and `permittedInsecurePackages` directly. There is no separately writable intermediate exception list. Native NixOS/HM code remains trusted to define native options; this is not an isolation boundary against arbitrary module code.

## Semantic value composition

The shared [composition library](composition.md) supplies `namedPipeline`, `namedDisjoint` and `overrideExisting` **for ordinary Nix values**. The adapter runs one named seed projection pipeline for both target types, with their respective field mappings. It checks disjoint or intentionally replaced fields when composing reusable option schemas. These functions do not introduce an alternate NixOS module evaluator.

Value transformations (`lib.pipe`), overlay fixed points (`lib.composeManyExtensions`) and option definitions (`imports`, `lib.mkMerge`, type/priority merging) have different semantics. For actual NixOS/Home Manager settings, retain native module definitions and inspect `options.<path>.definitionsWithLocations` when source provenance matters.

## Verification interfaces

`nix build -L --no-link .#checks.x86_64-linux.framework` runs native Nix tests of typed options, projection, priority, direct imports, user policy and standalone Home Manager. The framework's independently runnable suites and automatic discovery are described in [validation](../cookbook/ci-validation.md). Host-policy checks separately cover actual NixOS configurations. Verify live nixd completion and activation separately.

See [host declarations](../../modules/00-hosts/), [decisions](decisions.md), and [roadmap](../../ROADMAP.md).

## Native option ownership

Use the narrowest native option. System services and privileges belong to NixOS. User configuration belongs to Home Manager. Use `xdg.configFile` for XDG files, `programs.<name>` for application settings, and `services.udev.packages` when an early udev rule must precede the seat rules. Scope package exceptions through `flake.local.featurePolicies.<feature>`.

Jay's NixOS feature owns the selected compositor package, including portal, Home Manager CLI consumers and schema source. Keep host identities in host declarations. Use the matching `local.features.<name>.enable` guard. Cross-feature effects belong under `60-integrations`. Look up options against the locked Nixpkgs and Home Manager versions.

## Host networking

Register static addresses, bridges, private links and shared HTTP endpoints in `modules/00-hosts/<host>/network.nix` under `networking.hosts.<host>`. Tailnet endpoints use the host key as its MagicDNS name; this is distinct from the native listener address. The typed flake-parts option is defined in `modules/10-foundations/networking.nix`. Consumers reference the named entry; `authority` and `url` derive from the bind target and port. Native options remain authoritative where they already describe the complete listener (for example OpenSSH).

Endpoint registration is not ingress permission. The separate `tailnetHttpsRoutes` entry describes a target for the existing explicitly approved Serve restore; it does not create a route. Keep firewall, service lifecycle and external-provider state with their native owners. Incus/DHCP own dynamic addresses. Do not add a second runtime registry.

`nix build -L --no-link .#checks.x86_64-linux.network-authority` changes T3 and MCP ports independently in the flake module graph and verifies their evaluated listeners, routes/probes or bind/firewall policies, plus unrelated endpoint stability.

For observability, native Prometheus and exporter ports own their server-side scrape consumers. Grafana's datasource and whitelist follow the Prometheus port; Incus's native metrics listener owns its scrape target. Keep telemetry on the approved loopback boundary. The dashboard's browser links use the operator's SSH **client-side** forwarding ports, which are separate from remote listener ports. The `framework` check mutates native listener ports and verifies their dependent consumers without altering the preview target.

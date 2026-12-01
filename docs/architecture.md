# Configuration architecture

## Architecture

[Change rules](../AGENTS.md) define placement and ownership. This page explains evaluation, not operational procedures.

The [configuration adapter](../modules/10-foundations/configuration-adapter/configurations.nix) transforms a host/user seed into native modules. The flake discovers registration modules through import-tree. The registry provides both selectable features and unconditional native contributions (reserved leading-underscore keys, excluded from feature options). The adapter never enumerates a domain's implementation paths.

### Selection and projection

| Scope | Meaning |
| --- | --- |
| `configurations.nixos.<host>.module.local.features` | System seed selection |
| `configurations.nixos.<host>.module.local.users.<user>.features` | User seed selection |
| `configurations.homeManager.<name>.module.local.features` | Standalone Home Manager seed selection |

Seed selection is `null | false | true`. Null means no definition. Explicit true and false are projected at regular priority; native effective values are booleans. Seed priorities resolve before projection; target priorities resolve independently. A seed `mkForce` does not carry its priority wrapper into the target module system.

Embedded Home Manager emits a user feature definition when its host seed is non-null or its evaluated NixOS user feature is true. Otherwise Home Manager's own defaults determine the value. The emitted value is the evaluated NixOS boolean. A selected user feature with a same-named NixOS counterpart implies that system feature through `mkDefault true`; a native assertion rejects a disabled counterpart.

Embedded user `local.users.<name>.home` supplies only Home Manager local option values, not native NixOS or Home Manager options. The native Home Manager schema validates them; `user` and `context` cannot be replaced. Home-only feature selections do not imply a same-named system feature.

The adapter retains typed submodules for nixd completion. See [feature options](../modules/10-foundations/configuration-adapter/feature-options.lib.nix), [seed projection](../modules/10-foundations/configuration-adapter/seed-projection.lib.nix) and [account projection](../modules/10-foundations/configuration-adapter/accounts.lib.nix). Native modules, including literal target imports, evaluate against the target config; a seed function sees the seed config. Freeform target definitions pass through the adapter's supported projection boundary.

`local.context.systemStateVersion` projects to regular `system.stateVersion`. Null leaves the Nixpkgs default intact; native `mkDefault` loses, an unequal regular definition conflicts, and `mkForce` wins. Each user's independent `homeStateVersion` controls Home Manager compatibility. Neither option selects the Nixpkgs revision.

Embedded Home Manager shares the NixOS package set. [Package policy](../modules/10-foundations/feature-policy.nix) aggregates only enabled feature exceptions; standalone Home Manager owns its own policy. [Home Manager defaults](../modules/10-foundations/home-manager-defaults.nix) are native contributions, not adapter behavior.

### Network authority

[Topology schema](../modules/10-foundations/networking.nix) describes named static host interfaces, bridges, private links and shared HTTP endpoints. Host declarations supply values. Native services own complete listener settings wherever possible; consumers follow those settings instead of duplicating ports. Endpoint registration and derived URL are not permission to expose a service. Incus/DHCP own dynamic addresses. Client-side SSH forward ports are independent of server listeners.

See [network and credentials](security.md), [compute ingress and observability](compute.md#tailnet-only-ingress-host-invariant) and [MCP](remote-development.md#neko7-remote-mcp) for operational constraints.

## Named composition of ordinary Nix values

[Source](../modules/10-foundations/composition.lib.nix) · [Tests](../tests/framework/shared.nix)

`namedPipeline` adds stage names and error context to `lib.pipe`. `namedDisjoint` rejects shallow key collisions and records ownership. `overrideExisting` rejects unknown replacement keys. Use the native Module System for option-definition wrappers and priorities; use native overlay composition for package fixed points. These are different operations. [Diagnostic tests](../tests/framework/test-composition-diagnostics.sh) verify stage names and rejected inputs; the unit tests verify that unconsumed values remain lazy.

## Configuration decisions

Domain-specific contracts have one owning guide:

- [HOME state](home-state.md) and [migration/recovery](../assets/home-layout/README.md)
- [Compute ingress and independent releases](compute.md)
- [Remote development, MCP, T3 and OpenCode](remote-development.md)
- [Minecraft backup and recovery](games.md)
- [Desktop acceptance](desktop.md) and [Splitcast consumer](splitcast.md)
- [Secrets and Nix trust](security.md) and [native store maintenance](operations.md#nix-store-maintenance)

[Historical feature semantics](https://github.com/tenzyu/nixfiles/blob/50c01ab9271400d149c93593fa4c3e9cba47332f/docs/adr/0001-canonical-feature-semantics.md) and [HOME layout decision](https://github.com/tenzyu/nixfiles/blob/50c01ab9271400d149c93593fa4c3e9cba47332f/docs/adr/0003-home-layout-reuse-first.md) are historical records. [Roadmap](../ROADMAP.md) owns outstanding acceptance.

## Verification

`nix build -L --no-link .#checks.x86_64-linux.framework` checks typed options, projection, priority, native registration, user policy and standalone Home Manager. [Validation](operations.md#validation) lists other gates. Live editor completion and host activation are separate.

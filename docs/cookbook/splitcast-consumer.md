# Splitcast consumer

nixfiles consumes two independent inputs. [flake.lock](../../flake.lock) is the source of their revisions.

| Input | Consumer |
| --- | --- |
| `splitcast` | [Capture feature](../../modules/50-features/media/splitcast-capture.nix), [production feature](../../modules/50-features/media/splitcast-production.nix) |
| `splitcast-zero` | [neko5 OBS capture](splitcast-zero-obs.md) |

The original capture role is disabled. neko7 production uses an independent runtime profile. The embedded production role is disabled; the Rust candidate gate remains false and the upstream unit has no autostart target. See [workload migration](compute-workload-migration.md).

## Update and check the product input

1. Review the upstream release and run `nix flake update splitcast`.
2. Keep the upstream Nixpkgs lock. Overriding it changes derivation inputs and can invalidate cache compatibility.
3. Compare the output store paths with the signed cache. Update [cache policy](../../modules/50-features/media/_internal/cache.nix) only after verifying provenance and signatures. The key and URL apply only to selected consumer roles.
4. Run the [validation](ci-validation.md) checks and the upstream product tests. For a cache audit, dispatch the existing workflow with `cache_strict=true`. It copies and verifies pinned outputs in an isolated store. A cache tag alone is not proof of completeness.
5. Inspect the generated unit and TOML, peer settings and cgroup teardown before requesting deployment approval.

Upstream owns capture, encoding, transport and product acceptance. The host owns activation, credentials, privileges and ingress. A lock change does not deploy the product.

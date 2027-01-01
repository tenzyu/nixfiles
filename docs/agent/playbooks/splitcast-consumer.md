# Splitcast consumer

Update `splitcast` for [capture](../../../modules/features/splitcast/splitcast-capture.nix) and [production](../../../modules/features/splitcast/splitcast-production.nix). [OBS](../../human/cookbook/splitcast-zero-obs.md) pins `splitcast-zero` separately. Deploy via [workload releases](../../human/cookbook/workload-releases.md).

## Update and check the product input

1. Review the upstream release and run `just lock update splitcast`.
2. Keep the upstream Nixpkgs lock. Overriding it changes derivation inputs and can invalidate cache compatibility.
3. Compare the output store paths with the signed cache. Update the SplitCast entry in [shared caches](../../../modules/features/nix/shared-caches.json) only after verifying provenance and signatures. [Selected host roles](../../../modules/features/splitcast/_splitcast-cache.nix) and [CI](../../../.github/actions/nix-setup/action.yml) read the same key and URL.
4. Run the [validation](ci-validation.md) checks and the upstream product tests.
5. Inspect the generated unit and TOML, peer settings and cgroup teardown before requesting deployment approval.

Upstream owns capture, encoding, transport and product acceptance. The host owns activation, credentials, privileges and ingress. A lock change does not deploy the product.

# TODO

- [ ] Restore public CI coverage when `agent-harness` is renamed and published.
  Replace the local Git URL in [flake.nix](flake.nix) with the renamed public
  repository and run `nix flake update agent-harness`. Review the new revision
  and hash in [flake.lock](flake.lock). Remove the temporary input override and
  [placeholder](.github/actions/nix-setup/harness.nix) from
  [Nix setup](.github/actions/nix-setup/action.yml) and the exclusions in
  [validation](modules/checks/validation.nix). Until then, run
  `just check agent-harness-core`, `just check codex-rtk-artifacts`,
  `just check codex-rtk`, `just check t3-antigravity` and
  `nix build --no-link .#neko7-t3-runtime` locally on neko7.
  Before closing this item, verify all five targets on a clean runner with
  the full supply chain enabled and confirm the private relay evaluates.

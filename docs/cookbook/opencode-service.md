# Optional OpenCode service on neko7

[Module](../../modules/50-features/development/opencode-neko7-service.nix) · [Host selection](../../modules/00-hosts/neko7/configuration.nix)

neko7 does not select opencode-neko7-service. The reusable feature defines the user unit opencode-neko7-persistent.service, using OpenCode 2.2.1 from nixpkgs-opencode. It serves loopback port 4096, derives WorkingDirectory and private EnvironmentFile from the native home directory, and derives PATH from native XDG/profile settings, and restarts on failure. The version assertion and unit definition are authoritative.

To deploy this optional service, configure the private environment and working directory, verify package and credentials, ensure port 4096 and the database are not owned by another process, test backup/restore and resource limits, then obtain approval before enabling the feature. Do not start multiple database writers. Never print EnvironmentFile contents or copy provider credentials into Git.

Inspect using systemctl --user status opencode-neko7-persistent.service and journalctl --user -u opencode-neko7-persistent.service. Verify authenticated client access, sessions and tool execution. Stop the unit and preserve its state on failure. User-manager linger is not managed by this feature. See [development environments](opencode-devshells.md).

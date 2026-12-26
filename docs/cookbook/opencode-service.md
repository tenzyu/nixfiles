# Optional OpenCode service on neko7

[Module](../../modules/features/development/opencode-neko7-service.nix) · [Host selection](../../modules/hosts/neko7/configuration.nix)

[Service tests](../../modules/features/development/opencode-neko7-service.nix) evaluate a renamed user and a custom state directory.

To deploy this optional service, configure the private environment and working directory, verify package and credentials, ensure port 4096 and the database are not owned by another process, test backup/restore and resource limits, then obtain approval before enabling the feature. Do not start multiple database writers. Never print EnvironmentFile contents or copy provider credentials into Git.

Inspect using systemctl --user status opencode-neko7-persistent.service and journalctl --user -u opencode-neko7-persistent.service. Verify authenticated client access, sessions and tool execution. Stop the unit and preserve its state on failure. User-manager linger is not managed by this feature. See [development environments](opencode-devshells.md).

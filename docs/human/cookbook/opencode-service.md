# Deploy the optional OpenCode service on neko7

1. Check the [package and user settings](../../../modules/features/development/opencode-neko7-service.nix). Configure the private environment and working directory. Verify credentials. Never print EnvironmentFile contents or commit credentials.
2. Confirm port 4096 and the database are free. Never start a second writer. Test backup, restore and resource limits.
3. Obtain approval before [enabling the service](../../../modules/hosts/neko7/configuration.nix). It does not manage user linger.
4. Check status and logs. Verify authenticated access, sessions and tool execution. On failure, stop the unit and preserve its state.

```sh
systemctl --user status opencode-neko7-persistent.service
journalctl --user -u opencode-neko7-persistent.service
```

See [development environments](opencode-devshells.md).

# Network, secrets and Nix trust


## Secrets and native Tailscale lifecycle

### Ownership

- Keep feature selection in the host list and declare each secret in the
  consuming module using native `sops.secrets` and
  `config.sops.secrets.<name>.path`.
- For operator-provisioned neko7 MCP credentials, use root-only host files and native `LoadCredential`; see [remote MCP](remote-development.md#neko7-remote-mcp). Do not place these credentials in SOPS or the Nix store.
- Start with a manifest per host. If recipients, rotation schedules, or maintainers differ, split the files. Give each file only the recipients that need it.
  Keep plaintext values and decryption identities outside Git and the Nix store.
- On neko7, trust extends to root in the guest and to the Proxmox
  administrators who can inspect the VM's memory and storage. SOPS protects
  stored ciphertext. Runtime isolation requires a separate trust boundary.
  User services running as the same UID also share that UID's access.

| Consumer | Credential owner |
| --- | --- |
| MCP | root-only files, [MCP runbook](remote-development.md#neko7-remote-mcp) |
| Splitcast | native stream-key file; OAuth refresh tokens belong to the client |
| T3/OpenCode | provider login or provider-specific key; verify the running unit before migrating |
| Game guests | existing read-only enrollment file; preserve node identity |
| NixOS accounts | `neededForUsers`, `hashedPasswordFile` when required |
| User apps | user-scoped native sops-nix if needed |

A host selecting the age identity does not provision any application credential. Check the actual consumer. [Twitch token refresh](https://dev.twitch.tv/docs/authentication/refresh-tokens/) and [OpenCode config variables](https://opencode.ai/docs/config/#variables) describe provider-specific behavior.

### Provision and recover a host age identity

The neko5 and neko7 feature declarations select the same local path,
`/var/lib/sops-nix/key.txt`, with a **different** age identity on each
machine. The parent directory is root-owned with mode `0700` and the key
file is root-owned with mode `0600`. Store a verified copy of each
identity in a separate Bitwarden Secure Note for recovery. Routine
activation reads the local key and works offline. Rebuilds do not
auto-generate a replacement identity.

If a host has no identity, create the directory.
As root with a restrictive umask, run `age-keygen -o /var/lib/sops-nix/key.txt`.
Record only the recipient printed by
`age-keygen -y /var/lib/sops-nix/key.txt` in the SOPS policy. Confirm a
Bitwarden restore derives the same public recipient and decrypts a
fixture before depending on the backup. Back up the encrypted manifests
as well. A replacement host can restore the saved age identity before
activating any service that needs it.

For an intentional age key replacement, keep a verified recovery identity
and both the old and new keys until acceptance. Update the recipient policy.
Run `sops updatekeys` for the affected files.
Before retiring the old identity, verify decryption with the new identity. If a recipient was
compromised, review historical ciphertext, rotate affected SOPS data
keys, and rotate or revoke exposed service credentials at the provider.
Changing recipients cannot revoke a token or remove old Git history.
The dedicated age keys on neko5 and neko7 make SSH host-key rotation
independent of SOPS. Deployments that use SSH-derived recipients must
reencrypt for the next host key before removing the old one.

### Deliver credentials to services

1. Use the service's native `passwordFile`, `tokenFile`, or `authKeyFile`
   with the SOPS runtime path when supported.
2. For a systemd unit that accepts a credential path, use
   `LoadCredential` with the secret's evaluated runtime path:

   ```nix
   {config, ...}: {
    systemd.services.example.serviceConfig.LoadCredential = [
        "api-key:${config.sops.secrets.example-api-key.path}"
    ];
   }
   ```

   Point the consumer at `$CREDENTIALS_DIRECTORY/api-key` or pass a file
   path using the `%d` specifier in the unit.
3. For applications that require an inline value in a config file, use
   `sops.templates` with placeholders and restrict the rendered file's
   owner and mode. Choose a format or encoding that the consumer parses
   safely.
4. Use an `EnvironmentFile` only for applications that require environment variables.
   Account for inheritance by child processes and diagnostic output.
   [systemd.exec credential and environment options](https://www.freedesktop.org/software/systemd/man/latest/systemd.exec.html#Credentials)

Audit the receiving process too. Both ARK implementations embed
`ARK_ADMIN_PASSWORD` in the server URL passed in argv. Moving those
environment files into SOPS would leave the argv and logging exposure.
Resolve that consumption path before migrating the credential.

SOPS changes take effect on the NixOS activation path. If the application can reopen and reload the secret, use `reloadUnits`.
If the application reads the secret at startup or systemd must refresh its credential snapshot, use `restartUnits`. Schedule interruptions explicitly. Keep
provider token expiry, refresh, and revocation with the credential's
owner.

### Minecraft enrollment

The existing guest auth file is `/var/lib/game-containers/minecraft/secrets/tailscale-authkey`. The persistent node identity lives in `/var/lib/game-containers/minecraft/.state/tailscale`. Do not re-enroll a working guest.

The [native guest module](../modules/50-features/game-servers/container-model/tailscale.lib.nix) owns authKeyFile and its autoconnect condition. For a separately approved SOPS migration, change both paths together, use a read-only bind mount and order container startup after secret installation. A single-file bind mount retains its inode across SOPS generation changes; restart only during an approved maintenance window. Verify mount permissions, unchanged node ID and a real client connection.

The [previous example](https://github.com/tenzyu/nixfiles/blob/de67affef86f8556604a1085aba4c092ce5686a5/docs/cookbook/secrets-and-tailscale.md#minecraft-example-on-neko7) is historical, not deployed configuration.

### SSH keys

Keep public `authorizedKeys` in host declarations. The dedicated neko5
remote-builder key (`/root/.ssh/neko7-nixbuilder`) is a potential runtime
secret. Confirm local key recovery and a remote build before changing
that credential. It accesses neko7's trusted Nix daemon. See the
[Nix trust boundary](#nix-trust-boundary-neko5--neko7).

### Validation

- Evaluate `nixosConfigurations.neko7.config.system.build.toplevel.drvPath` and all other existing host derivations.
- Verify neko5 and neko7 resolve the local key file and do not import
  either SSH host key. Try a synthetic ciphertext for each recipient
  on both hosts. Only its intended host should decrypt it.
- Native Tailscale must have exactly one auth ownership path through `services.tailscale.authKeyFile` and the generated `tailscaled-autoconnect`. Do not use the old custom `tailscale-autoconnect`.
- Before any runtime switch, inspect existing node identities, boot activation behavior, network reachability, and secret permissions. Keep an offline rollback and previously working auth files.

Upstream documentation includes [sops-nix](https://github.com/Mic92/sops-nix) and [NixOS Tailscale module](https://github.com/NixOS/nixpkgs/blob/nixos-26.05/nixos/modules/services/networking/tailscale.nix).

## Nix trust boundary (neko5 / neko7)

### Policy

The NixOS `nix` feature sets `nix.settings.accept-flake-config = false`.
This prevents the machine from silently trusting `nixConfig` supplied by
an arbitrary Flake. The repository defines shared substituters and signing keys in
`modules/50-features/nix/nix.nix`. Only the enabled capture or production role adds the SplitCast release
substituter and key from `modules/50-features/media/splitcast-cache.lib.nix`.
Do not re-enable global auto-accept to repair a cache miss.

The `nix-access` feature grants the enabled human account
Nix daemon `trusted-users` privileges. This is *not* a sandbox or an
unprivileged build role; granting the feature is a security decision.

The `nix-remote-builder` feature keeps `nixbuilder` trusted because
`ssh-ng` distributed builds use the remote Nix daemon. Its declared
`neko5-nixbuilder.pub` SSH key has OpenSSH `restrict` and a forced
`nix-daemon --stdio` command. That key allows no general SSH shell, PTY or forwarding. **This does not make the Nix daemon RPC itself unprivileged.**
Other pre-existing authorized keys or alternate account access are not
audited merely by this source declaration.

The generic `ssh` feature configures the daemon and Tailnet firewall rule.
It does not configure individual authorized keys. The `neko7-to-neko5` public key is
now declared only by `modules/00-hosts/neko5/configuration.nix`.
This removes that key from the *declarative* neko6/neko7 configuration.
Before switching either host, compare the generated authorized-key files
against active SSH sessions and verify another authorized recovery route.

### Verification before activation

The PR's `Nix validation` job evaluates the effective setting for
neko5/neko7, the restricted authorized key on neko7, and the continued
`ssh-ng` client configuration on neko5. CI evaluation does not test
the running SSH daemon or distributed builds.

After the operator approves the switch, run the relevant checks on each affected host:

```sh
# On neko7: verify the generated key restriction and SSH configuration
sudo grep -F 'nix-daemon --stdio' /etc/ssh/authorized_keys.d/nixbuilder
sudo sshd -T -C user=nixbuilder,host=neko7,addr=127.0.0.1 | grep -i authorizedkeysfile

# On neko5: force an uncached small remote build using the existing ssh-ng
# builder and verify a remote build really occurred (do not merely evaluate).
nix show-config --json | jq '."accept-flake-config".value'
```

The final command checks only the effective configuration. It does not test a remote build. Check the job logs
and negotiated SSH command before claiming continued builder availability.
Do not activate remotely without an access/rollback path.

### Failure and rollback

A remote-builder handshake failure, SSH authorization failure, or loss of
an existing accepted Flake workflow blocks activation. Restore the prior
NixOS generation/SSH key material if needed; no data migration is part
of this change. Use the previous revision of `nix.nix` and
`nix-remote-builder.nix` to revert the policy in Git if the
failure is reproducible.

{
  flake.modules.nixos.gnome-keyring = {
    config,
    lib,
    ...
  }: {
    config = lib.mkIf config.local.features.gnome-keyring.enable (lib.mkMerge [
      {
        services.gnome.gnome-keyring.enable = true;
      }
      (lib.mkIf config.services.gnome.gcr-ssh-agent.enable {
        # GCR already owns a systemd socket and publishes SSH_AUTH_SOCK.
        # Drop only the eager boot dependency; retain the agent, keyring,
        # socket, passphrase prompts and unlocked identities after first use.
        systemd.user.services.gcr-ssh-agent.wantedBy = lib.mkForce [];
      })
    ]);
  };

  flake.modules.nixos._home-state = {
    config,
    lib,
    ...
  }: {
    preservation.preserveAt.gnome-keyring = lib.mkIf (config.services.gnome.gnome-keyring.enable) {
      persistentStoragePath = "/persist";
      users =
        lib.mapAttrs (_: _: {
          directories = [
            {
              directory = ".local/share/keyrings";
              mode = "0700";
            }
          ];
        })
        config.home-manager.users;
    };
  };
}

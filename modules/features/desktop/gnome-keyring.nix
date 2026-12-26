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

  perSystem = {leafFixture, ...}: {
    frameworkSuites.leaf.keyring = let
      inherit (leafFixture) os sysOff;
      sysOn = os ["gnome-keyring"] {};
      sysGcrOff = os ["gnome-keyring"] {services.gnome.gcr-ssh-agent.enable = false;};
    in {
      expr = {
        on = sysOn.services.gnome.gnome-keyring.enable;
        off = sysOff.services.gnome.gnome-keyring.enable;
        gcrOff = sysGcrOff.services.gnome.gcr-ssh-agent.enable;
      };
      expected = {
        gcrOff = false;
        off = false;
        on = true;
      };
    };
  };
}

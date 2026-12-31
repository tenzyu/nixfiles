{
  config,
  lib,
  ...
}: let
  profile = config.local.profiles.tenzyu or null;
in {
  boot.initrd.systemd.services.check-state.script = lib.mkAfter ''
    require_file /home/tenzyu/.nixfiles/flake.nix
  '';

  # Managed links inside preserved application directories survive the root reset.
  preservation.preserveAt.nixfiles-profile = lib.mkIf (profile != null) {
    persistentStoragePath = "/persist";
    users.tenzyu.directories = [
      {
        directory = lib.removePrefix "${profile.home.homeDirectory}/" profile.home.profileStateDirectory;
        mode = "0700";
      }
    ];
  };

  preservation.preserveAt.tenzyu = {
    persistentStoragePath = "/persist";
    users.tenzyu.directories = [
      ".nixfiles"
      "dev"
      {
        directory = "Projects";
        mode = "0700";
      }
      "Transcripts"
      {
        directory = ".ssh";
        mode = "0700";
      }
      {
        directory = ".gnupg";
        mode = "0700";
      }
    ];
  };
}

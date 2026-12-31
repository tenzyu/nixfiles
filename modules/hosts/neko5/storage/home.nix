{lib, ...}: {
  local.features.ephemeral-btrfs.loginUser = "tenzyu";

  boot.initrd.systemd.services.check-state.script = lib.mkAfter ''
    require_file /home/tenzyu/.nixfiles/flake.nix
  '';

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

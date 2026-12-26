{...}: {
  flake.modules.nixos.nix-remote-builder = {
    config,
    lib,
    ...
  }: let
    state = "/var/lib/nixbuilder";
  in {
    config = lib.mkIf config.local.features.nix-remote-builder.enable {
      systemd.tmpfiles.rules = ["d ${state} 0700 nixbuilder nixbuilder -"];
      users.groups.nixbuilder = {};
      users.users.nixbuilder = {
        isSystemUser = true;
        group = "nixbuilder";
        useDefaultShell = true;
      };
      nix.settings = {
        # Required by ssh-ng remote builds per the Nix distributed-build
        # manual. Restrict access at the authorized key; do not drop trust
        # without independently proving the distributed build path.
        trusted-users = ["nixbuilder"];
      };
    };
  };
}

{inputs, ...}: {
  flake.lib.ephemeralBtrfs.rootBlank = ./_assets/root-blank.sh;

  flake.modules.nixos.ephemeral-btrfs = {lib, ...}: let
    name = lib.types.strMatching "[A-Za-z0-9][A-Za-z0-9_.-]*";
  in {
    imports = [
      (import ./_root.nix inputs.preservation)
      ./_home.nix
    ];

    options.local.features.ephemeral-btrfs = {
      loginUser = lib.mkOption {
        type = lib.types.str;
        description = "Local account whose password and managed profile are preserved.";
      };
      rescueSpecialisation = lib.mkOption {
        type = name;
        default = "rescue";
        description = "Boot specialisation for read-only root volume recovery.";
      };
      layoutFile = lib.mkOption {
        type = name;
        default = "ephemeral-btrfs-state-layout";
        description = "Name of the layout marker under /etc.";
      };
      preSwitchCheckName = lib.mkOption {
        type = name;
        default = "ephemeralBtrfsState";
        description = "Name of the system switch check for layout changes.";
      };
    };
  };
}

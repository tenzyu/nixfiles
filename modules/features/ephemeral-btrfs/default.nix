{inputs, ...}: {
  flake.lib.ephemeralBtrfs.rootBlank = ./_assets/root-blank.sh;

  flake.modules.nixos.ephemeral-btrfs = {lib, ...}: {
    imports = [
      (import ./_root.nix inputs.preservation)
      ./_home.nix
    ];

    options.local.features.ephemeral-btrfs.loginUser = lib.mkOption {
      type = lib.types.str;
      description = "Local account whose password and managed profile are preserved.";
    };
  };
}

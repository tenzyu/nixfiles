{flake, ...}: let
  render = import ../../../public/lib/render-source-file.nix;
  inherit (flake.nixosConfigurations.neko5.config.local.features) ephemeral-btrfs ucsi-recovery;
  # Compare store identities as well as bytes. Native Nix accepts a second
  # copy via builtins.path but gives it a different address. iets rejects it.
  checkStoreFile = name: file: {
    expr = render name (builtins.readFile file);
    expected = file;
  };
in {
  testRepositorySource = let
    text = builtins.readFile ./test-profile-reconciliation.py;
  in {
    expr = render "fixture.py" text;
    expected = builtins.toFile "fixture.py" text;
  };
  testPersist = checkStoreFile "persist.py" ephemeral-btrfs.persistScript;
  testUcsiRecovery = checkStoreFile "${ucsi-recovery.commandName}.py" ucsi-recovery.script;
}

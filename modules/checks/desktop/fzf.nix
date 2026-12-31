{
  perSystem = {
    config,
    lib,
    pkgs,
    system,
    ...
  }: let
    desktopFixture = config.hostFixtures.desktop;
    homeWith = config.frameworkTesting.homeWith;
    inherit (desktopFixture) host user;
    fzf =
      if desktopFixture.hm.local.features.fzf.enable
      then desktopFixture.hm.local.fzf
      else (homeWith host user {local.features.fzf.enable = lib.mkForce true;}).local.fzf;
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      fzf-search = pkgs.runCommand "fzf-search" {nativeBuildInputs = [pkgs.diffutils];} ''
        mkdir -p tree/.git tree/.hidden
        touch tree/.git/ignored tree/.hidden/inside tree/visible
        printf '%s\n' .hidden/ .hidden/inside visible > expected
        cd tree
        export LC_ALL=C
        ${fzf.defaultCommand} | sort > ../default
        ${fzf.fileWidget.command} | sort > ../files
        ${fzf.changeDirWidget.command} | sort > ../dirs
        diff -u ../expected ../default
        diff -u ../expected ../files
        test -r ${fzf.package}/share/fzf/key-bindings.zsh
        ${fzf.package}/bin/fzf --version
        diff -u <(echo .hidden/) ../dirs
        touch "$out"
      '';
    };
  };
}

{
  perSystem = {
    desktopFixture,
    lib,
    pkgs,
    system,
    ...
  }: let
    inherit (desktopFixture) host user;
    fzf =
      if desktopFixture.hm.local.features.fzf.enable
      then desktopFixture.hm.programs.fzf
      else
        (host.extendModules {
          modules = [{home-manager.users.${user}.local.features.fzf.enable = lib.mkForce true;}];
        }).config.home-manager.users.${
          user
        }.programs.fzf;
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

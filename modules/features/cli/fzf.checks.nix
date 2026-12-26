{self, ...}: {
  perSystem = {
    lib,
    pkgs,
    system,
    ...
  }: let
    inherit (self.nixosConfigurations) neko5;
    fzf =
      (neko5.extendModules {
        modules = [{home-manager.users.tenzyu.local.features.fzf.enable = lib.mkForce true;}];
      }).config.home-manager.users.tenzyu.programs.fzf;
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
        diff -u <(echo .hidden/) ../dirs
        touch "$out"
      '';
    };
  };
}

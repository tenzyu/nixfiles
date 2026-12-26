{
  flake.modules.homeManager.fzf = {
    config,
    lib,
    pkgs,
    ...
  }: let
    fdCommand = "${lib.getExe pkgs.fd} --hidden --strip-cwd-prefix --exclude .git";
  in {
    config = lib.mkIf config.local.features.fzf.enable {
      programs.fzf = {
        enable = true;
        enableZshIntegration = true;

        defaultCommand = fdCommand;

        fileWidget.command = fdCommand;
        fileWidget.options = [
          "--preview '${pkgs.bat}/bin/bat -n --color=always --line-range :500 {}'"
        ];

        changeDirWidget.command = "${fdCommand} --type=d";
        changeDirWidget.options = [
          "--preview '${pkgs.eza}/bin/eza --tree --color=always {} | head -200'"
        ];
      };
    };
  };

  perSystem = {leafFixture, ...}: {
    frameworkSuites.leaf.fzf = let
      inherit (leafFixture) hm homeOff;
      homeOn = hm ["fzf"] {};
    in {
      expr = {
        on = homeOn.programs.fzf.enable;
        off = homeOff.programs.fzf.enable;
      };
      expected = {
        off = false;
        on = true;
      };
    };
  };
}

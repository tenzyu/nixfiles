{
  flake.modules.homeManager.fzf = {
    config,
    lib,
    pkgs,
    ...
  }: let
    myDefaultCommand = "${pkgs.fd}/bin/fd --hidden --strip-cwd-prefix --exclude .git";
  in {
    config = lib.mkIf config.local.features.fzf.enable {
      programs.fzf = {
        enable = true;
        enableZshIntegration = true;

        defaultCommand = myDefaultCommand;

        fileWidget.command = myDefaultCommand;
        fileWidget.options = [
          "--preview '${pkgs.bat}/bin/bat -n --color=always --line-range :500 {}'"
        ];

        changeDirWidget.command = "${pkgs.fd}/bin/fd --type=d --hidden --strip-cwd-prefix --exclude .git";
        changeDirWidget.options = [
          "--preview '${pkgs.eza}/bin/eza --tree --color=always {} | head -200'"
        ];
      };
    };
  };
}

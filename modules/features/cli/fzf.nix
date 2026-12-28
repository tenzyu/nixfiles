{self, ...}: {
  flake.modules.homeManager.fzf = {
    config,
    lib,
    pkgs,
    ...
  }: let
    apps = self.packages.${pkgs.stdenv.hostPlatform.system};
    fdCommand = "${lib.getExe pkgs.fd} --hidden --strip-cwd-prefix --exclude .git";
  in {
    config = lib.mkIf config.local.features.fzf.enable {
      programs.fzf = {
        enable = true;
        enableZshIntegration = true;

        defaultCommand = fdCommand;

        fileWidget.command = fdCommand;
        fileWidget.options = [
          "--preview '${apps.bat}/bin/bat -n --color=always --line-range :500 {}'"
        ];

        changeDirWidget.command = "${fdCommand} --type=d";
        changeDirWidget.options = [
          "--preview '${apps.eza}/bin/eza --tree --color=always {} | head -200'"
        ];
      };
    };
  };
}

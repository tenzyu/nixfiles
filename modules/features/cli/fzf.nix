{self, ...}: let
  command = pkgs: "${pkgs.lib.getExe pkgs.fd} --hidden --strip-cwd-prefix --exclude .git";
in {
  flake.wrappers.fzf = {
    wlib,
    pkgs,
    lib,
    ...
  }: {
    imports = [wlib.modules.default];
    package = pkgs.fzf;
    envDefault.FZF_DEFAULT_COMMAND = lib.mkDefault (command pkgs);
  };
  perSystem = {pkgs, ...}: {packages.fzf-plain = pkgs.fzf;};

  flake.modules.homeManager.fzf = {
    config,
    lib,
    pkgs,
    ...
  }: let
    apps = self.packages.${pkgs.stdenv.hostPlatform.system};
    fdCommand = command pkgs;
    inherit (config.programs.fzf) defaultCommand;
  in {
    config = lib.mkIf config.local.features.fzf.enable {
      programs.fzf = {
        enable = true;
        enableZshIntegration = true;

        defaultCommand = lib.mkDefault fdCommand;
        package = lib.mkDefault (
          if defaultCommand == null
          then apps.fzf-plain
          else if defaultCommand == fdCommand
          then apps.fzf
          else
            self.wrappers.fzf.wrap {
              inherit pkgs;
              envDefault.FZF_DEFAULT_COMMAND = defaultCommand;
            }
        );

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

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

  flake.modules.user.fzf = {
    config,
    helpers,
    lib,
    pkgs,
    ...
  }: let
    apps = self.packages.${pkgs.stdenv.hostPlatform.system};
    fdCommand = command pkgs;
    cfg = config.local.fzf;
    widget = {
      command = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
      };
      options = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [];
      };
    };
    widgetEnv = prefix: binding:
      lib.optionalAttrs (binding.command != null) {"${prefix}_COMMAND" = binding.command;}
      // lib.optionalAttrs (binding.options != []) {"${prefix}_OPTS" = lib.concatStringsSep " " binding.options;};
  in {
    options.local.fzf = {
      package = lib.mkOption {
        type = lib.types.package;
        description = "fzf executable and its shell integration files.";
      };
      defaultCommand = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = fdCommand;
        description = "Default candidate command, or null to use fzf's built-in traversal.";
      };
      enableZshIntegration = lib.mkEnableOption "fzf bindings and completion for Zsh" // {default = true;};
      fileWidget = widget;
      changeDirWidget = widget;
    };

    config = lib.mkIf config.local.features.fzf.enable {
      local.fzf = {
        package = lib.mkDefault (
          if cfg.defaultCommand == null
          then apps.fzf-plain
          else if cfg.defaultCommand == fdCommand
          then apps.fzf
          else
            self.wrappers.fzf.wrap {
              inherit pkgs;
              envDefault.FZF_DEFAULT_COMMAND = cfg.defaultCommand;
            }
        );

        fileWidget.command = lib.mkDefault fdCommand;
        fileWidget.options = lib.mkDefault [
          "--preview '${apps.bat}/bin/bat -n --color=always --line-range :500 {}'"
        ];

        changeDirWidget.command = lib.mkDefault "${fdCommand} --type=d";
        changeDirWidget.options = lib.mkDefault [
          "--preview '${apps.eza}/bin/eza --tree --color=always {} | head -200'"
        ];
      };
      home.packages = [cfg.package];
      home.sessionVariables =
        lib.optionalAttrs (cfg.defaultCommand != null) {FZF_DEFAULT_COMMAND = cfg.defaultCommand;}
        // widgetEnv "FZF_CTRL_T" cfg.fileWidget
        // widgetEnv "FZF_ALT_C" cfg.changeDirWidget;
      local.zsh.initContent = lib.mkIf (helpers.featureEnabled "zsh" config.local.features && cfg.enableZshIntegration) (lib.mkOrder 910 ''
        if [[ $options[zle] = on ]]; then
          source ${cfg.package}/share/fzf/key-bindings.zsh
          source ${cfg.package}/share/fzf/completion.zsh
        fi
      '');
    };
  };
}

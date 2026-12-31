{self, ...}: {
  flake.wrappers.zoxide = {
    wlib,
    pkgs,
    ...
  }: {
    imports = [wlib.modules.default];
    package = pkgs.zoxide;
  };

  flake.modules.user.zoxide = {
    config,
    lib,
    pkgs,
    ...
  }: {
    options.local.zoxide = {
      package = lib.mkOption {
        type = lib.types.package;
        default = self.packages.${pkgs.stdenv.hostPlatform.system}.zoxide;
        description = "Zoxide package installed in the user profile.";
      };
      options = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [];
        description = "Arguments passed to zoxide init.";
      };
      enableZshIntegration = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Initialize Zoxide in interactive Zsh sessions.";
      };
    };
    config = let
      cfg = config.local.zoxide;
    in
      lib.mkIf config.local.features.zoxide.enable {
        home.packages = [cfg.package];
        local.zsh.shellAliases.cd = lib.mkIf cfg.enableZshIntegration "z";
        local.zsh.initContent = lib.mkIf cfg.enableZshIntegration (lib.mkOrder 851 ''
          eval "$(${lib.getExe cfg.package} init zsh ${lib.escapeShellArgs cfg.options})"
        '');
      };
  };

  flake.modules.nixos._home-state = {
    config,
    helpers,
    ...
  }: {
    preservation.preserveAt.zoxide = {
      persistentStoragePath = "/persist";
      users = helpers.mapUsersWithFeature "zoxide" config (_: _: {
        directories = [".local/share/zoxide"];
      });
    };
  };
}

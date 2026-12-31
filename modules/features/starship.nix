{self, ...}: {
  flake.wrappers.starship = {
    wlib,
    config,
    lib,
    pkgs,
    ...
  }: {
    imports = [wlib.wrapperModules.starship];
    options.flavor = lib.mkOption {
      type = lib.types.str;
      default = "mocha";
    };
    config.settings =
      {
        format = "$all";
        palette = "catppuccin_${config.flavor}";
      }
      // lib.importTOML "${(self.lib.catppuccinSources pkgs).starship}/${config.flavor}.toml";
  };

  perSystem = {
    config,
    lib,
    pkgs,
    ...
  }: let
    adapterFixture = config.frameworkTesting.adapterFixture;
    custom = adapterFixture.profileWith {
      local.features.starship.enable = true;
      local.starship.settings = {
        add_newline = false;
        format = "fixture-prompt";
      };
    };
  in {
    packages.starship-plain = pkgs.starship;
    checks.starship = pkgs.runCommand "starship-palette" {nativeBuildInputs = [pkgs.zsh pkgs.python3];} ''
      export HOME="$TMPDIR/home" XDG_CONFIG_HOME="$TMPDIR/config" XDG_CACHE_HOME="$TMPDIR/cache"
      export XDG_DATA_HOME="$TMPDIR/data" XDG_STATE_HOME="$TMPDIR/state" XDG_RUNTIME_DIR="$TMPDIR/runtime"
      export ZDOTDIR="$XDG_CONFIG_HOME/zsh" TERM=xterm-256color
      mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$XDG_RUNTIME_DIR"
      ${config.packages.starship}/bin/starship print-config > starship.toml
      python3 - <<'PY'
      import json
      from pathlib import Path
      import tomllib

      config = tomllib.loads(Path("starship.toml").read_text())
      palette = config["palettes"][config["palette"]]
      colors = json.loads(Path("${(self.lib.catppuccinSources pkgs).palette}/palette.json").read_text())
      assert palette["base"] == colors["mocha"]["colors"]["base"]["hex"]
      PY

      printf '%s\n' ${lib.escapeShellArg custom.local.zsh.initContent} > starship-init.zsh
      PATH=${lib.makeBinPath [pkgs.starship]}:$PATH zsh -f -c '
        source ./starship-init.zsh
        print -Pn -- "$PROMPT"
      ' > prompt
      diff -u <(printf fixture-prompt) prompt
      touch "$out"
    '';
  };

  flake.modules.user.starship = {
    config,
    lib,
    pkgs,
    helpers,
    ...
  }: let
    apps = self.packages.${pkgs.stdenv.hostPlatform.system};
    cfg = config.local.starship;
    theme = config.local.catppuccin.starship;
    themed = helpers.featureEnabled "catppuccin" config.local.features && config.local.catppuccin.enable && theme.enable;
    package =
      if cfg.settings == {}
      then apps.starship-plain
      else if cfg.settings == apps.starship.configuration.settings
      then apps.starship
      else
        self.wrappers.starship.wrap {
          inherit pkgs;
          settings = lib.mkForce cfg.settings;
        };
  in {
    options.local.starship = {
      package = lib.mkOption {
        type = lib.types.package;
        default = package;
        description = "Starship package installed in the user profile.";
      };
      settings = lib.mkOption {
        inherit (pkgs.formats.toml {}) type;
        default = {};
        description = "Starship TOML settings.";
      };
      enableZshIntegration = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Initialize Starship in interactive Zsh sessions.";
      };
    };
    config = lib.mkIf config.local.features.starship.enable {
      local.starship.settings = lib.mkIf themed (
        {
          format = lib.mkDefault "$all";
          palette = "catppuccin_${theme.flavor}";
        }
        // lib.importTOML "${(self.lib.catppuccinSources pkgs).starship}/${theme.flavor}.toml"
      );
      home.packages = [cfg.package];
      local.zsh.initContent = lib.mkIf cfg.enableZshIntegration (lib.mkOrder 920 ''
        if [[ "$TERM" != dumb && "$TERM" != linux ]]; then
          eval "$(PATH=${lib.escapeShellArg (lib.makeBinPath [cfg.package])}:$PATH ${lib.escapeShellArg (lib.getExe cfg.package)} init zsh)"
        fi
      '');
    };
  };
}

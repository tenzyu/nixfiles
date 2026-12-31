{self, ...}: {
  flake.wrappers.yazi-plain = {
    wlib,
    config,
    lib,
    pkgs,
    ...
  }: {
    imports = [wlib.wrapperModules.yazi];
    settings.yazi.mgr.show_hidden = true;
    env.YAZI_CONFIG_HOME = lib.mkForce null;
    runShell = [
      ''
        user_config="$HOME/.config/yazi"
        if [[ $XDG_CONFIG_HOME == /* ]]; then user_config="$XDG_CONFIG_HOME/yazi"; fi
        if [[ $YAZI_CONFIG_HOME == /* ]]; then user_config="$YAZI_CONFIG_HOME"; fi
        defaults=${config.generatedConfig.placeholder}
        if [[ ! -d "$user_config" ]]; then
          export YAZI_CONFIG_HOME="$defaults"
        else
          tools=${pkgs.coreutils}/bin
          view=$("$tools/mktemp" -d -t yazi.XXXXXXXX) || exit 1
          trap '"$tools/rm" -rf -- "$view"' EXIT
          for file in "$user_config"/* "$defaults"/*; do
            [[ -e "$file" && ! -e "$view/''${file##*/}" ]] || continue
            "$tools/ln" -s -- "$file" "$view/" || exit 1
          done
          YAZI_CONFIG_HOME="$view" ${lib.getExe config.package} "$@"
          exit $?
        fi
      ''
    ];
  };

  flake.wrappers.yazi = {
    config,
    lib,
    pkgs,
    ...
  }: let
    sources = self.lib.catppuccinSources pkgs;
  in {
    imports = [self.wrapperModules.yazi-plain];
    options.flavor = lib.mkOption {
      type = lib.types.str;
      default = "mocha";
    };
    options.accent = lib.mkOption {
      type = lib.types.str;
      default = "mauve";
    };
    config.constructFiles.theme.builder = lib.mkForce ''
      substitute ${sources.yazi}/${config.flavor}/catppuccin-${config.flavor}-${config.accent}.toml "$2" \
        --replace-fail '~/.config/yazi/Catppuccin-${config.flavor}.tmTheme' "${sources.bat}/Catppuccin ${lib.toSentenceCase config.flavor}.tmTheme"
    '';
  };

  perSystem = {
    pkgs,
    config,
    lib,
    ...
  }: let
    adapterFixture = config.frameworkTesting.adapterFixture;
    custom = adapterFixture.profileWith {
      local.features.yazi.enable = true;
      local.features.catppuccin.enable = true;
      local.yazi.settings.mgr.sort_by = "size";
      xdg.configFile."yazi/theme.toml".source = pkgs.writeText "custom-theme" "";
    };
  in {
    checks.yazi = assert custom.xdg.configFile."yazi/theme.toml".enable;
      pkgs.runCommand "yazi-hidden" {
        nativeBuildInputs = [(pkgs.python3.withPackages (p: [p.pexpect]))];
      } ''
        export HOME="$TMPDIR/home" XDG_CONFIG_HOME="$TMPDIR/config" XDG_CACHE_HOME="$TMPDIR/cache"
        export XDG_DATA_HOME="$TMPDIR/data" XDG_STATE_HOME="$TMPDIR/state" XDG_RUNTIME_DIR="$TMPDIR/runtime"
        export TERM=xterm-256color
        mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$XDG_RUNTIME_DIR"
        grep -F 'sort_by = "size"' ${custom.local.yazi.package.generatedConfig}/yazi.toml
        grep -F 'show_hidden = true' ${custom.local.yazi.package.generatedConfig}/yazi.toml
        touch .visible-proof
        python - <<'PYTHON'
        import os, pexpect
        from pathlib import Path
        def launch():
            views = set(Path(os.environ["TMPDIR"]).glob("yazi.????????"))
            child = pexpect.spawn("${lib.getExe custom.local.yazi.package}", dimensions=(46, 160), timeout=15)
            child.expect_exact(".visible-proof")
            child.send("q")
            child.expect(pexpect.EOF)
            child.close()
            assert child.exitstatus == 0
            assert views == set(Path(os.environ["TMPDIR"]).glob("yazi.????????"))
        launch()
        for folder in [Path(os.environ["XDG_CONFIG_HOME"])/"yazi", Path.home()/"custom config"]:
            if folder.name != "yazi":
                os.environ["YAZI_CONFIG_HOME"] = str(folder)
            folder.mkdir(parents=True)
            (folder/"init.lua").write_text('io.open("loaded", "w"):write("user"):close()')
            launch()
            assert Path("loaded").read_text() == "user"
            Path("loaded").unlink()
            assert list(folder.iterdir()) == [folder/"init.lua"]
        PYTHON
        touch "$out"
      '';
  };

  flake.modules.user.yazi = {
    config,
    lib,
    pkgs,
    helpers,
    ...
  }: let
    apps = self.packages.${pkgs.stdenv.hostPlatform.system};
    cfg = config.local.yazi;
    theme = config.local.catppuccin.yazi;
    wrapper = self.wrappers.yazi;
    themed = helpers.featureEnabled "catppuccin" config.local.features && config.local.catppuccin.enable && theme.enable;
    defaults = apps.yazi-plain.configuration.settings.yazi;
    package =
      if cfg.settings == defaults && !themed
      then apps.yazi-plain
      else if themed && cfg.settings == defaults && theme.flavor == wrapper.flavor && theme.accent == wrapper.accent
      then apps.yazi
      else
        (
          if themed
          then wrapper
          else self.wrappers.yazi-plain
        ).wrap ({
            inherit pkgs;
            settings.yazi = lib.mkForce cfg.settings;
          }
          // lib.optionalAttrs themed {inherit (theme) flavor accent;});
  in {
    options.local.yazi = {
      package = lib.mkOption {
        type = lib.types.package;
        default = package;
        description = "Yazi package installed in the user profile.";
      };
      settings = lib.mkOption {
        inherit (pkgs.formats.toml {}) type;
        default = {};
        description = "Yazi TOML settings.";
      };
      enableZshIntegration = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Install the Yazi directory-switching function in Zsh.";
      };
    };
    config = lib.mkIf config.local.features.yazi.enable {
      local.yazi.settings = defaults;
      home.packages = [cfg.package];
      local.zsh.shellAliases.yy = "yazi";
      local.zsh.initContent = lib.mkIf cfg.enableZshIntegration (lib.mkOrder 920 ''
        function y() {
          local tmp cwd status_code
          tmp=$(mktemp -t yazi-cwd.XXXXX) || return
          ${lib.getExe cfg.package} "$@" --cwd-file="$tmp"
          status_code=$?
          cwd=$(<"$tmp")
          rm -f -- "$tmp"
          if [[ -n "$cwd" && "$cwd" != "$PWD" ]]; then
            builtin cd -- "$cwd" || return
          fi
          return "$status_code"
        }
      '');
    };
  };
}

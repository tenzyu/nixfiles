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
    adapterFixture,
    pkgs,
    config,
    lib,
    ...
  }: let
    custom = adapterFixture.standaloneWith {
      local.features.yazi.enable = true;
      local.features.catppuccin.enable = true;
      nix.package = pkgs.nix;
      programs.yazi.settings.mgr.sort_by = "size";
      xdg.configFile."yazi/theme.toml".source = lib.mkForce (pkgs.writeText "custom-theme" "");
    };
  in {
    checks.yazi = assert custom.xdg.configFile."yazi/theme.toml".enable;
      pkgs.runCommand "yazi-hidden" {
        nativeBuildInputs = [(pkgs.python3.withPackages (p: [p.pexpect]))];
      } ''
        export HOME="$TMPDIR/home" TERM=xterm-256color
        mkdir -p "$HOME"
        grep -F 'sort_by = "size"' ${custom.programs.yazi.package.generatedConfig}/yazi.toml
        grep -F 'show_hidden = true' ${custom.programs.yazi.package.generatedConfig}/yazi.toml
        touch .visible-proof
        python - <<'PYTHON'
        import os, pexpect
        from pathlib import Path
        def launch():
            views = set(Path(os.environ["TMPDIR"]).glob("yazi.????????"))
            child = pexpect.spawn("${lib.getExe config.packages.yazi}", dimensions=(46, 160), timeout=15)
            child.expect_exact(".visible-proof")
            child.send("q")
            child.expect(pexpect.EOF)
            child.close()
            assert child.exitstatus == 0
            assert views == set(Path(os.environ["TMPDIR"]).glob("yazi.????????"))
        launch()
        for folder in [Path.home()/".config/yazi", Path.home()/"custom config"]:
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

  flake.modules.homeManager.yazi = {
    config,
    lib,
    pkgs,
    helpers,
    ...
  }: let
    apps = self.packages.${pkgs.stdenv.hostPlatform.system};
    cfg = config.programs.yazi;
    theme = config.catppuccin.yazi;
    wrapper = self.wrappers.yazi;
    themed = helpers.featureEnabled "catppuccin" config.local.features && config.catppuccin.enable && theme.enable;
    defaults = apps.yazi-plain.configuration.settings.yazi;
    package =
      if cfg.settings == defaults && !themed
      then apps.yazi-plain
      else if cfg.settings == defaults && theme.flavor == wrapper.flavor && theme.accent == wrapper.accent && themed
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
    config = lib.mkIf config.local.features.yazi.enable {
      programs.yazi = {
        enable = true;
        enableZshIntegration = true;
        settings = defaults;
        inherit package;
      };
      xdg.configFile = {
        "yazi/yazi.toml".enable = false;
        "yazi/theme.toml" = lib.mkIf themed {
          enable = (
            toString config.xdg.configFile."yazi/theme.toml".source != "${config.catppuccin.sources.yazi}/${theme.flavor}/catppuccin-${theme.flavor}-${theme.accent}.toml"
          );
        };
        "yazi/Catppuccin-${theme.flavor}.tmTheme" = lib.mkIf themed {enable = false;};
      };
    };
  };
}

{self, ...}: {
  flake.wrappers.yazi-plain = {wlib, ...}: {
    imports = [wlib.wrapperModules.yazi];
    settings.yazi.mgr.show_hidden = true;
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
  }: {
    checks.yazi =
      pkgs.runCommand "yazi-hidden" {
        nativeBuildInputs = [(pkgs.python3.withPackages (p: [p.pexpect]))];
      } ''
        export HOME="$TMPDIR/home" TERM=xterm-256color
        mkdir -p "$HOME"
        touch .visible-proof
        python - <<'PYTHON'
        import pexpect
        child = pexpect.spawn("${lib.getExe config.packages.yazi}", dimensions=(46, 160), timeout=15)
        child.expect_exact(".visible-proof")
        child.send("q")
        child.expect(pexpect.EOF)
        child.close()
        assert child.exitstatus == 0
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
    theme = config.catppuccin.yazi;
    wrapper = self.wrappers.yazi;
    themed = helpers.featureEnabled "catppuccin" config.local.features && config.catppuccin.enable && theme.enable;
    package =
      if !themed
      then apps.yazi-plain
      else if theme.flavor == wrapper.flavor && theme.accent == wrapper.accent
      then apps.yazi
      else wrapper.wrap {
        inherit pkgs;
        inherit (theme) flavor accent;
      };
  in {
    config = lib.mkIf config.local.features.yazi.enable {
      programs.yazi = {
        enable = true;
        enableZshIntegration = true;
        inherit package;
      };
      xdg.configFile = lib.mkIf themed {
        "yazi/theme.toml".enable = false;
        "yazi/Catppuccin-${theme.flavor}.tmTheme".enable = false;
      };
    };
  };
}

{self, ...}: {
  flake.wrappers.yazi-plain = {wlib, ...}: {
    imports = [wlib.wrapperModules.yazi];
    settings.yazi.mgr.show_hidden = true;
  };

  flake.wrappers.yazi = {
    lib,
    pkgs,
    ...
  }: let
    sources = self.lib.catppuccinSources pkgs;
  in {
    imports = [self.wrapperModules.yazi-plain];
    constructFiles.theme.builder = lib.mkForce ''
      substitute ${sources.yazi}/mocha/catppuccin-mocha-mauve.toml "$2" \
        --replace-fail '~/.config/yazi/Catppuccin-mocha.tmTheme' "${sources.bat}/Catppuccin Mocha.tmTheme"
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
    themed = helpers.featureEnabled "catppuccin" config.local.features;
  in {
    config = lib.mkIf config.local.features.yazi.enable {
      catppuccin.yazi.enable = false;
      programs.yazi = {
        enable = true;
        enableZshIntegration = true;
        package =
          if themed
          then apps.yazi
          else apps.yazi-plain;
      };
    };
  };
}

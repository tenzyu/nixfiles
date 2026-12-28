{self, ...}: {
  flake.wrappers.btop-plain = {
    wlib,
    config,
    lib,
    ...
  }: {
    imports = [wlib.wrapperModules.btop];
    # A missing version makes btop try to rewrite the immutable file on exit.
    constructFiles.generatedConfig.content = lib.mkBefore "# btop ${config.package.version}";
    settings = {
      vim_keys = true;
      proc_sorting = "memory";
    };
  };

  flake.wrappers.btop = {
    lib,
    pkgs,
    ...
  }: {
    imports = [self.wrapperModules.btop-plain];
    settings.color_theme = "catppuccin_mocha";
    flags."--themes-dir" = lib.mkForce (toString (self.lib.catppuccinSources pkgs).btop);
  };

  perSystem = {
    pkgs,
    config,
    lib,
    ...
  }: {
    checks.btop =
      pkgs.runCommand "btop-sorting" {
        nativeBuildInputs = [(pkgs.python3.withPackages (p: [p.pexpect]))];
      } ''
        export HOME="$TMPDIR/home" TERM=xterm-256color
        mkdir -p "$HOME"
        python - <<'PYTHON'
        import pexpect
        child = pexpect.spawn("${lib.getExe config.packages.btop}", dimensions=(46, 160), timeout=15)
        child.expect_exact(b"38;2;205;214;244m")
        child.expect(r"← (?:\x1b\[[0-9;]*m)*memory (?:\x1b\[[0-9;]*m)*→".encode())
        child.send("q")
        child.expect(pexpect.EOF)
        child.close()
        assert child.exitstatus == 0
        PYTHON
        touch "$out"
      '';
  };

  flake.modules.homeManager.btop = {
    config,
    lib,
    pkgs,
    helpers,
    ...
  }: let
    apps = self.packages.${pkgs.stdenv.hostPlatform.system};
    themed = helpers.featureEnabled "catppuccin" config.local.features;
  in {
    config = lib.mkIf config.local.features.btop.enable {
      home.packages = [
        (
          if themed
          then apps.btop
          else apps.btop-plain
        )
      ];
    };
  };
}

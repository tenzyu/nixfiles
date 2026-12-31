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
    config,
    lib,
    pkgs,
    ...
  }: {
    imports = [self.wrapperModules.btop-plain];
    options.flavor = lib.mkOption {
      type = lib.types.str;
      default = "mocha";
    };
    config.settings.color_theme = "catppuccin_${config.flavor}";
    config.flags."--themes-dir" = lib.mkForce (toString (self.lib.catppuccinSources pkgs).btop);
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
        export HOME="$TMPDIR/home" XDG_CONFIG_HOME="$TMPDIR/config" XDG_CACHE_HOME="$TMPDIR/cache"
        export XDG_DATA_HOME="$TMPDIR/data" XDG_STATE_HOME="$TMPDIR/state" XDG_RUNTIME_DIR="$TMPDIR/runtime"
        export TERM=xterm-256color
        mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$XDG_RUNTIME_DIR"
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

  flake.modules.user.btop = {
    config,
    lib,
    pkgs,
    helpers,
    ...
  }: let
    apps = self.packages.${pkgs.stdenv.hostPlatform.system};
    theme = config.local.catppuccin.btop;
    wrapper = self.wrappers.btop;
    themed = helpers.featureEnabled "catppuccin" config.local.features && config.local.catppuccin.enable && theme.enable;
    package =
      if !themed
      then apps.btop-plain
      else if theme.flavor == wrapper.flavor
      then apps.btop
      else
        wrapper.wrap {
          inherit pkgs;
          inherit (theme) flavor;
        };
  in {
    config = lib.mkIf config.local.features.btop.enable {
      home.packages = [package];
    };
  };
}

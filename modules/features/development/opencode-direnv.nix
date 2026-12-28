{self, ...}: {
  flake.wrappers.direnv = {wlib, ...}: {
    imports = [wlib.wrapperModules.direnv];
    nix-direnv.enable = true;
  };

  flake.modules.homeManager.opencode-direnv = {
    config,
    lib,
    pkgs,
    ...
  }: let
    apps = self.packages.${pkgs.stdenv.hostPlatform.system};
  in {
    config = lib.mkIf config.local.features.opencode-direnv.enable {
      programs.direnv = {
        enable = true;
        package = apps.direnv;
        nix-direnv.enable = false;
      };
      xdg.configFile."opencode/plugins/direnv.ts".source = apps.opencode-direnv;
    };
  };

  perSystem = {
    pkgs,
    config,
    ...
  }: let
    inherit (config.packages) direnv opencode-direnv;
  in {
    packages.opencode-direnv = pkgs.replaceVars ./_opencode-direnv/direnv.ts {
      direnv = pkgs.lib.getExe direnv;
    };
    checks.opencode-direnv =
      pkgs.runCommand "check-opencode-direnv" {
        nativeBuildInputs = [pkgs.bun direnv];
      } ''
        cp ${opencode-direnv} direnv.ts
        cp ${./_opencode-direnv/direnv.test.ts} direnv.test.ts
        bun test direnv.test.ts
        export HOME="$TMPDIR/home"
        mkdir -p "$HOME/project"
        cd "$HOME/project"
        echo 'if has nix_direnv_version; then export NIX_DIRENV_LOADED=yes; fi' > .envrc
        if direnv export json > denied; then exit 1; fi
        direnv allow .
        direnv exec . printenv NIX_DIRENV_LOADED | grep -x yes
        touch "$out"
      '';
  };
}

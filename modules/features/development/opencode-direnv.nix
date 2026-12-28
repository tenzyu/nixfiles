{self, ...}: {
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
    # DIRENV_CONFIG also selects approval policy. Load nix-direnv before user libraries.
    packages.direnv = pkgs.direnv.overrideAttrs (old: {
      postPatch =
        (old.postPatch or "")
        + ''
          substituteInPlace stdlib.sh --replace-fail '# load direnv libraries' \
            'source ${pkgs.nix-direnv}/share/nix-direnv/direnvrc'
        '';
    });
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
        for policy in "$HOME/.config/direnv" "$HOME/custom policy"; do
          if [[ "$policy" != "$HOME/.config/direnv" ]]; then
            export DIRENV_CONFIG="$policy"
          fi
          mkdir -p "$policy"
          printf '[global]\nstrict_env = true\n' > "$policy/direnv.toml"
          echo 'export USER_POLICY=loaded' > "$policy/direnvrc"
          direnv exec . printenv USER_POLICY NIX_DIRENV_LOADED > actual
          diff <(printf 'loaded\nyes\n') actual
          cp .envrc good
          printf 'false\nexport BYPASSED=yes\n' > .envrc
          direnv allow .
          if direnv export json > result; then exit 1; fi
          ! grep -q BYPASSED result
          mv good .envrc
          direnv allow .
        done
        touch "$out"
      '';
  };
}

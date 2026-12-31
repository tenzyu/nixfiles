{self, ...}: {
  flake.wrappers.direnv = {
    lib,
    pkgs,
    wlib,
    ...
  }: {
    imports = [wlib.wrapperModules.direnv];
    # Keep user policy in its original directory, including when a shell hook runs.
    env.DIRENV_CONFIG = lib.mkForce null;
    constructFiles = lib.mkForce {};
    passthru = lib.mkForce {};
    package = pkgs.direnv.overrideAttrs (old: {
      postPatch =
        (old.postPatch or "")
        + ''
          substituteInPlace stdlib.sh --replace-fail '# load direnv libraries' \
            'source ${pkgs.nix-direnv}/share/nix-direnv/direnvrc'
        '';
    });
  };

  flake.modules.user.opencode-direnv = {
    config,
    helpers,
    lib,
    pkgs,
    ...
  }: let
    apps = self.packages.${pkgs.stdenv.hostPlatform.system};
  in {
    config = lib.mkIf config.local.features.opencode-direnv.enable {
      home.packages = [apps.direnv];
      xdg.configFile."opencode/plugins/direnv.ts".source = apps.opencode-direnv;
      local.zsh.initContent = lib.mkIf (helpers.featureEnabled "zsh" config.local.features) (lib.mkOrder 1950 ''
        eval "$(${lib.getExe apps.direnv} hook zsh)"
      '');
    };
  };

  perSystem = {
    lib,
    pkgs,
    config,
    ...
  }: let
    inherit (config.packages) direnv opencode-direnv;
  in {
    packages.opencode-direnv = pkgs.replaceVars ./_opencode-direnv/direnv.ts {
      direnv = lib.getExe direnv;
    };
    checks.opencode-direnv =
      pkgs.runCommand "check-opencode-direnv" {
        nativeBuildInputs = [pkgs.bun pkgs.jq direnv];
      } ''
        export HOME="$TMPDIR/home" XDG_CONFIG_HOME="$TMPDIR/home/.config" XDG_DATA_HOME="$TMPDIR/data"
        export XDG_CACHE_HOME="$TMPDIR/cache" XDG_STATE_HOME="$TMPDIR/state" XDG_RUNTIME_DIR="$TMPDIR/runtime"
        mkdir -p "$HOME/project" "$XDG_RUNTIME_DIR"
        cp ${opencode-direnv} direnv.ts
        cp ${./_opencode-direnv/direnv.test.ts} direnv.test.ts
        bun test direnv.test.ts
        cd "$HOME/project"
        echo 'if has nix_direnv_version; then export NIX_DIRENV_LOADED=yes; fi' > .envrc
        if direnv export json > denied; then exit 1; fi
        ${lib.getExe pkgs.direnv} allow .
        direnv exec . printenv NIX_DIRENV_LOADED | grep -x yes
        (eval "$(direnv hook bash)"; _direnv_hook; test "$NIX_DIRENV_LOADED" = yes)
        direnv deny .
        ${lib.getExe pkgs.direnv} status --json | jq -e '.state.foundRC.allowed == 2'
        direnv allow .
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

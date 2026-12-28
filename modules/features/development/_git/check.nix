{
  adapterFixture,
  lib,
  pkgs,
  self',
  system,
  ...
}: let
  inherit (self'.packages) git delta;
  home = themed:
    (adapterFixture.active.extendModules {
      modules = [
        {
          home-manager.users.alice = {
            local.features = {
              git.enable = true;
              common.enable = true;
              catppuccin.enable = themed;
            };
            programs.git.settings.user = lib.mkIf themed {
              name = "Test User";
              email = "test@example.invalid";
            };
          };
        }
      ];
    }).config.home-manager.users.alice;
  themed = home true;
  plain = home false;
  disabled = adapterFixture.embedded;
  managed = themed.xdg.configFile."git/config";
  native = lib.getExe pkgs.git;
in {
  checks = lib.optionalAttrs (system == "x86_64-linux") {
    git-package =
      assert !(disabled.xdg.configFile ? "git/config");
      assert !(lib.any (p: builtins.elem (lib.getName p) ["git" "delta"]) disabled.home.packages);
      assert lib.all (p: builtins.elem p themed.home.packages) [git delta];
        pkgs.runCommand "git-package" {nativeBuildInputs = [git delta];} ''
          export HOME="$TMPDIR/home" XDG_CONFIG_HOME="$TMPDIR/xdg"
          mkdir -p "$HOME" "$XDG_CONFIG_HOME/git"
          ${lib.getExe pkgs.delta} --show-config | grep -E 'side-by-side += false'
          git init -q repo
          cd repo
          if ${native} st 2>/dev/null; then exit 1; fi
          git config --list --name-only > "$TMPDIR/keys"
          if grep -E '^(user|credential)\.' "$TMPDIR/keys"; then exit 1; fi
          git st | grep -F 'on main'
          git config --global user.name Local
          git config --global user.email local@example.invalid
          git config --global credential.helper '!f() { echo username=fixture; echo password=stub; }; f'
          test "$(${native} config --file "$HOME/.gitconfig" user.name)" = Local
          printf 'protocol=https\nhost=example.invalid\n\n' | git credential fill | grep -Fx username=fixture
          echo before > file
          git add file
          git commit -qm first
          git last | grep -F '1 insertion'
          git lg | grep -F first
          for command in blame diff log show; do
            test "$(git config pager.$command)" = "${lib.getExe delta}"
          done
          echo after > file
          git diff | $(git config interactive.diffFilter) | grep -F after
          delta --show-config > "$TMPDIR/delta-config"
          grep -F 'Catppuccin Mocha' "$TMPDIR/delta-config"
          for option in navigate side-by-side line-numbers; do
            grep -E "^ +$option += true" "$TMPDIR/delta-config"
          done
          git config --global delta.side-by-side false
          delta --show-config | grep -E 'side-by-side += false'
          git config delta.side-by-side true
          delta --show-config | grep -E 'side-by-side += true'
          git -c alias.st='rev-parse --abbrev-ref HEAD' st | grep -Fx main
          GIT_CONFIG_GLOBAL="$HOME/other" git config --global user.name Other
          test "$(GIT_CONFIG_GLOBAL="$HOME/other" git config user.name)" = Other
          test "$(git config user.name)" = Local

          cd ..
          export HOME="$TMPDIR/managed"
          mkdir "$HOME"
          ln -s ${managed.source} "$XDG_CONFIG_HOME/git/config"
          run() { "$@"; }
          prepareGlobal() {
            ${managed.onChange}
          }
          prepareGlobal
          test "$(git config user.name)" = "Test User"
          test "$(${native} config user.email)" = test@example.invalid
          ${native} config --global user.name Override
          prepareGlobal
          git config --global init.defaultBranch custom
          test "$(${native} config init.defaultBranch)" = custom
          test "$(git config user.name)" = Override
          git config --global --unset init.defaultBranch
          test "$(git config --get-all init.defaultBranch)" = main
          ${native} init -q native
          ${native} -C native st | grep -F 'on main'
          "$(${native} config pager.diff)" --show-config | grep -F 'Catppuccin Mocha'

          export XDG_CONFIG_HOME="$TMPDIR/plain"
          mkdir -p "$XDG_CONFIG_HOME/git"
          ln -s ${plain.xdg.configFile."git/config".source} "$XDG_CONFIG_HOME/git/config"
          test "$(${native} config user.email)" = alice@example.invalid
          ${lib.getExe plain.programs.git.package} config --list --name-only > "$TMPDIR/plain-keys"
          if grep -Fx delta.features "$TMPDIR/plain-keys"; then exit 1; fi
          "$(${native} config pager.diff)" --show-config | grep -E 'side-by-side += true'
          touch "$out"
        '';
  };
}

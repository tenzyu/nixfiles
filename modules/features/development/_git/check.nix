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
  custom = adapterFixture.standaloneWith {
    local.features.git.enable = true;
    programs.delta = {
      enableGitIntegration = lib.mkForce false;
      options.width = 83;
    };
  };
  disabled = adapterFixture.embedded;
  managed = themed.xdg.configFile."git/config";
  native = lib.getExe pkgs.git;
  alternateGit = git.wrap {
    delta = pkgs.delta;
    package = pkgs.symlinkJoin {
      name = "git";
      inherit (pkgs.git) meta;
      paths = [
        pkgs.git
        (pkgs.writeTextDir "etc/gitconfig" (lib.generators.toGitINI {credential.helper = "fixture";}))
      ];
    };
  };
in {
  checks = lib.optionalAttrs (system == "x86_64-linux") {
    git-package =
      assert !(disabled.xdg.configFile ? "git/config");
      assert !(lib.any (p: builtins.elem (lib.getName p) ["git" "delta"]) disabled.home.packages);
      assert lib.all (p: builtins.elem p themed.home.packages) [git delta];
      assert managed.onChange == "";
        pkgs.runCommand "git-package" {nativeBuildInputs = [git delta];} ''
          export HOME="$TMPDIR/home" XDG_CONFIG_HOME="$TMPDIR/xdg"
          mkdir -p "$HOME" "$XDG_CONFIG_HOME/git"
          if ${lib.getExe custom.programs.git.package} config pager.diff; then exit 1; fi
          ${lib.getExe custom.programs.git.package.configuration.delta} --show-config | grep -E 'width += 83'
          ${lib.getExe pkgs.delta} --show-config | grep -E 'side-by-side += false'
          test "$(${lib.getExe alternateGit} config pager.diff)" = "${lib.getExe pkgs.delta}"
          test "$(${lib.getExe alternateGit} config --get-all credential.helper)" = fixture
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
          xdg="$XDG_CONFIG_HOME/git/config"
          printf '[user]\n  email = xdg@example.invalid\n' > "$xdg"
          delta --show-config | grep -F 'Catppuccin Mocha'
          test "$(git config user.email)" = local@example.invalid
          printf '# %s\n' "${git.configuration.constructFiles.gitconfig.outPath}" >> "$xdg"
          test "$(git config init.defaultBranch)" = main
          ${native} config --file "$xdg" delta.navigate false
          delta --show-config | grep -E 'navigate += false'
          git config --global delta.side-by-side false
          git config --global delta.navigate true
          delta --show-config | grep -E 'navigate += true'
          delta --show-config | grep -E 'side-by-side += false'
          git config delta.side-by-side true
          delta --show-config | grep -E 'side-by-side += true'
          test "$(${native} config --file "$xdg" user.email)" = xdg@example.invalid
          rm "$xdg"
          git -c alias.st='rev-parse --abbrev-ref HEAD' st | grep -Fx main
          GIT_CONFIG_GLOBAL="$HOME/other" git config --global user.name Other
          test "$(GIT_CONFIG_GLOBAL="$HOME/other" git config user.name)" = Other
          test "$(git config user.name)" = Local
          ${native} config --file "$HOME/system" init.defaultBranch system
          test "$(GIT_CONFIG_SYSTEM="$HOME/system" git config init.defaultBranch)" = system
          if GIT_CONFIG_NOSYSTEM=1 git config alias.st; then exit 1; fi

          cd ..
          export HOME="$TMPDIR/managed"
          mkdir "$HOME"
          ln -s ${managed.source} "$xdg"
          test "$(${native} config --global user.email)" = test@example.invalid
          test "$(git config --global user.email)" = test@example.invalid
          test "$(git config user.name)" = "Test User"
          test ! -e "$HOME/.gitconfig"
          if ${native} config --global user.name Override 2>/dev/null; then exit 1; fi
          if git config --global user.name Override 2>/dev/null; then exit 1; fi
          test "$xdg" -ef ${managed.source}
          GIT_CONFIG_GLOBAL="$HOME/.gitconfig" git config --global user.name Override
          git config --global init.defaultBranch custom
          test "$(${native} config init.defaultBranch)" = custom
          test "$(git config user.name)" = Override
          test "$(${native} config user.email)" = test@example.invalid
          git config --global --unset init.defaultBranch
          test "$(git config --get-all init.defaultBranch)" = main
          test "$(GIT_CONFIG_GLOBAL=/dev/null git config init.defaultBranch)" = main
          if GIT_CONFIG_GLOBAL=/dev/null git config user.name; then exit 1; fi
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

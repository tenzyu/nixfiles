{
  config,
  lib,
  pkgs,
  self',
  system,
  ...
}: let
  homeWith = config.frameworkTesting.homeWith;
  adapterFixture = config.frameworkTesting.adapterFixture;
  inherit (self'.packages) git delta;
  profile = homeWith adapterFixture.outputs.nixosConfigurations.adapter-defaults;
  home = themed:
    profile "alice" {
      local.user.email = "alice@example.invalid";
      local.features = {
        git.enable = true;
        common.enable = true;
        catppuccin.enable = themed;
      };
      local.git.settings = {
        core.editor = "fixture-editor";
        user = lib.mkIf themed {
          name = "Test User";
          email = "test@example.invalid";
        };
      };
    };
  themed = home true;
  plain = home false;
  profileGit = themed.local.git.package;
  custom = profile "bob" {
    local.features.git.enable = true;
    local.git = {
      package = alternateGit;
      settings = {
        core.editor = "bob-editor";
        core.hooksPath = "/fixture/hooks";
        user.name = "Bob";
      };
    };
    local.delta = {
      enableGitIntegration = lib.mkForce false;
      options.width = 83;
    };
  };
  customDelta = lib.findSingle (p: lib.getName p == "delta") (throw "missing delta") (throw "duplicate delta") custom.home.packages;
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
      assert lib.all (p: builtins.elem p themed.home.packages) [profileGit delta];
      assert builtins.elem custom.local.git.package custom.home.packages;
      assert profileGit.outPath != custom.local.git.package.outPath;
        pkgs.runCommand "git-package" {nativeBuildInputs = [git delta];} ''
          export HOME="$TMPDIR/home" XDG_CONFIG_HOME="$TMPDIR/xdg"
          mkdir -p "$HOME" "$XDG_CONFIG_HOME/git"
          alice=${lib.getExe profileGit}
          bob=${lib.getExe custom.local.git.package}
          (
            unset XDG_CONFIG_HOME
            export HOME="$TMPDIR/empty"
            mkdir -m 0555 "$HOME"
            "$alice" config --show-origin core.editor | grep -F '${profileGit.configuration.constructFiles.gitconfig.outPath}'
            test "$("$alice" config core.editor)" = fixture-editor
            test "$("$alice" config core.hooksPath)" = "${self'.packages.git-hooks-dispatcher}/hooks"
            test "$("$alice" config pager.diff)" = "${lib.getExe delta}"
            test "$("$bob" config core.editor)" = bob-editor
            test "$("$bob" config core.hooksPath)" = /fixture/hooks
            test "$("$bob" config credential.helper)" = fixture
            for tool in "$alice" "$bob"; do
              if "$tool" config --get-regexp '^(user|author|committer)\.'; then exit 1; fi
              if "$tool" config --global core.editor; then exit 1; fi
            done
            test -z "$(ls -A "$HOME")"
          )
          if "$bob" config pager.diff; then exit 1; fi
          ${lib.getExe customDelta} --show-config | grep -E 'width += 83'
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
          (
            export HOME="$TMPDIR/foreign"
            unset XDG_CONFIG_HOME
            mkdir -p "$HOME/.config/git"
            printf '[core]\n  editor = xdg-editor\n[user]\n  name = Visitor\n' > "$HOME/.config/git/config"
            printf '[user]\n  email = visitor@example.invalid\n' > "$TMPDIR/existing"
            ln -s "$TMPDIR/existing" "$HOME/.gitconfig"
            snapshot() {
              stat -c '%n %i %f %y %z %N' "$HOME" "$HOME/.config" "$HOME/.config/git" "$HOME/.gitconfig" "$TMPDIR/existing" "$HOME/.config/git/config"
              sha256sum "$HOME/.gitconfig" "$HOME/.config/git/config"
            }
            snapshot > before
            for tool in "$alice" "$bob"; do
              test "$("$tool" config core.editor)" = xdg-editor
              test "$("$tool" config user.name)" = Visitor
              test "$("$tool" config user.email)" = visitor@example.invalid
              test "$("$tool" -c core.editor=command config core.editor)" = command
            done
            "$alice" -c alias.child='!git config core.hooksPath' child | grep -Fx "${self'.packages.git-hooks-dispatcher}/hooks"
            "$bob" -c alias.child='!git config core.hooksPath' child | grep -Fx /fixture/hooks
            snapshot > after
            diff -u before after
          )
          export HOME="$TMPDIR/managed" PATH="${profileGit}/bin:$PATH"
          mkdir "$HOME"
          ln -s ${managed.source} "$xdg"
          test "$(git config --get-all core.hooksPath)" = "${self'.packages.git-hooks-dispatcher}/hooks"
          test "$(git config --get-all core.editor)" = fixture-editor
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
          ${lib.getExe plain.local.git.package} config --list --name-only > "$TMPDIR/plain-keys"
          if grep -Fx delta.features "$TMPDIR/plain-keys"; then exit 1; fi
          "$(${native} config pager.diff)" --show-config | grep -E 'side-by-side += true'
          touch "$out"
        '';
  };
}

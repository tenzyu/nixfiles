{
  inputs,
  self,
  ...
}: let
  gitValue = lib:
    with lib.types;
    let
      scalar = nullOr (oneOf [bool int float str package path]);
    in
      either scalar (listOf scalar);
in {
  flake.wrappers.delta = {
    config,
    lib,
    pkgs,
    wlib,
    ...
  }: let
    theme = inputs.catppuccin.packages.${pkgs.stdenv.hostPlatform.system}.delta;
    settings =
      lib.recursiveUpdate {
        delta = {
          navigate = true;
          side-by-side = true;
          line-numbers = true;
        };
      } (lib.optionalAttrs (config.flavor != null) {
        delta.features = "catppuccin-${config.flavor}";
        include.path = "${theme}/catppuccin.gitconfig";
      });
  in {
    imports = [wlib.modules.default];

    options.settings = lib.mkOption {
      type = lib.types.attrsOf (gitValue lib);
      default = {};
    };
    options.flavor = lib.mkOption {
      type = lib.types.nullOr (lib.types.enum ["latte" "frappe" "macchiato" "mocha"]);
      default = "mocha";
    };

    config = {
      package = lib.mkDefault pkgs.delta;
      constructFiles.gitconfig = {
        relPath = "share/delta/git/config";
        content = lib.generators.toGitINI (lib.recursiveUpdate settings {delta = config.settings;});
      };
      # libgit2 reads one XDG file before ~/.gitconfig and the repository.
      argv0type = command: ''
        set -e
        xdg="''${XDG_CONFIG_HOME:-$HOME/.config}/git/config"
        if [[ ! -f "$xdg" ]]; then
          export XDG_CONFIG_HOME="${placeholder "out"}/share/delta"
          exec ${command}
        fi

        tmp=$(${pkgs.coreutils}/bin/mktemp -d)
        trap '${pkgs.coreutils}/bin/rm -rf -- "$tmp"' EXIT
        ${pkgs.coreutils}/bin/mkdir "$tmp/git"
        ${pkgs.coreutils}/bin/cat "${config.constructFiles.gitconfig.path}" > "$tmp/git/config"
        ${lib.getExe pkgs.git} config --file "$tmp/git/config" --add include.path "$xdg"
        XDG_CONFIG_HOME="$tmp" ${command}
      '';
    };
  };

  flake.wrappers.git = {
    config,
    lib,
    pkgs,
    wlib,
    ...
  }: let
    delta = lib.getExe config.delta;
  in {
    imports = [wlib.wrapperModules.git];

    options.enableDelta = lib.mkOption {
      type = lib.types.bool;
      default = true;
    };
    options.delta = lib.mkOption {
      type = lib.types.package;
      default = self.packages.${pkgs.stdenv.hostPlatform.system}.delta;
    };

    config = {
      # Upstream's global file hides credentials and makes git config --global read-only.
      env.GIT_CONFIG_GLOBAL = lib.mkForce null;
      runtimePkgs = [pkgs.less];
      constructFiles.systemGitConfig = {
        relPath = "share/git/system.gitconfig";
        content = lib.generators.toGitINI {
          include.path = [config.configFile.path "${config.package}/etc/gitconfig" "/etc/gitconfig"];
        };
      };
      runShell = [
        ''
          xdg="''${XDG_CONFIG_HOME:-$HOME/.config}/git/config"
          if [[ ! -v GIT_CONFIG_SYSTEM ]]; then
            if [[ -v GIT_CONFIG_GLOBAL || ! -f "$xdg" ]] ||
              ! ${lib.getExe config.package} config --file "$xdg" --fixed-value --get include.path "${config.configFile.path}" >/dev/null; then
              export GIT_CONFIG_SYSTEM="${config.constructFiles.systemGitConfig.path}"
            fi
          fi
        ''
      ];
      settings =
        lib.mapAttrsRecursive (_: lib.mkDefault) {
          alias = {
            st = "status --short --branch";
            lg = "log --oneline --graph --decorate --all";
            last = "log -1 --stat";
          };
          color.ui = true;
          init.defaultBranch = "main";
          push.autoSetupRemote = true;
        }
        // lib.optionalAttrs config.enableDelta {
          include.path = config.delta.configuration.constructFiles.gitconfig.outPath or [];
          pager = lib.genAttrs ["blame" "diff" "log" "show"] (_: delta);
          interactive.diffFilter = "${delta} --color-only";
        };
    };
  };

  flake.modules.user.git = {
    config,
    helpers,
    lib,
    pkgs,
    ...
  }: let
    packages = self.packages.${pkgs.stdenv.hostPlatform.system};
    flavor =
      if helpers.featureEnabled "catppuccin" config.local.features && config.local.catppuccin.enable && config.local.catppuccin.delta.enable
      then config.local.catppuccin.delta.flavor
      else null;
    cfg = config.local.delta;
    gitSection = lib.types.attrsOf (lib.types.either (gitValue lib) gitSection);
    selectedDelta =
      if flavor == packages.delta.configuration.flavor && cfg.options == {}
      then packages.delta
      else
        self.wrappers.delta.wrap {
          inherit pkgs flavor;
          settings = cfg.options;
        };
    git = config.local.git;
    # Keep the owner's identity out of the package's system defaults.
    identity = lib.filterAttrs (section: _: builtins.elem (lib.toLower section) ["user" "author" "committer"]) git.settings;
    portable = lib.recursiveUpdate {
      core.hooksPath = "${packages.git-hooks-dispatcher}/hooks";
    } (removeAttrs git.settings (builtins.attrNames identity));
    configureGit = package: let
      wrap = package.wrap or (overrides: self.wrappers.git.wrap (overrides // {inherit pkgs package;}));
    in
      wrap {
        delta = lib.mkDefault selectedDelta;
        enableDelta = lib.mkDefault cfg.enableGitIntegration;
        configFile.content = lib.mkAfter (lib.generators.toGitINI portable);
      };
  in {
    options.local = {
      git = {
        package = lib.mkOption {
          type = lib.types.package;
          apply = configureGit;
        };
        settings = lib.mkOption {
          type = lib.types.attrsOf gitSection;
          default = {};
        };
      };
      delta = {
        enableGitIntegration = lib.mkOption {
          type = lib.types.bool;
          default = true;
        };
        options = lib.mkOption {
          type = lib.types.attrsOf (gitValue lib);
          default = {};
        };
      };
    };
    config = lib.mkIf config.local.features.git.enable {
      local.git.package = lib.mkDefault packages.git;
      home.packages = [git.package selectedDelta];

      xdg.configFile."git/config".text = lib.mkBefore (lib.generators.toGitINI (
        identity // {include.path = git.package.configuration.constructFiles.gitconfig.outPath;}
      ));
    };
  };

  perSystem = import ./_git/check.nix;
}

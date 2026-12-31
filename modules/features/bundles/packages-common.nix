{self, ...}: {
  flake.wrappers = {
    bat = {
      config,
      lib,
      wlib,
      ...
    }: {
      imports = [wlib.wrapperModules.bat];
      preBakeCache = lib.mkDefault (config.themes != {} || config.syntaxes != {});
      env.BAT_CONFIG_DIR = lib.mkIf (config.settings == {} && config.themes == {} && config.syntaxes == {}) (lib.mkForce null);
    };

    eza = {
      config,
      lib,
      wlib,
      ...
    }: {
      imports = [wlib.wrapperModules.eza];
      env.EZA_CONFIG_DIR = lib.mkIf (config.theme == {}) (lib.mkForce null);
    };

    ripgrep = {
      config,
      lib,
      wlib,
      ...
    }: {
      imports = [wlib.wrapperModules.ripgrep];
      env.RIPGREP_CONFIG_PATH = lib.mkIf (config.settings == {}) (lib.mkForce null);
    };

    tealdeer = {
      config,
      lib,
      wlib,
      ...
    }: {
      imports = [wlib.wrapperModules.tealdeer];
      flags."--config-path" = lib.mkIf (config.settings == {}) (lib.mkForce null);
    };
  };

  perSystem = {
    pkgs,
    self',
    ...
  }: {
    checks.packages-common-cli =
      pkgs.runCommand "packages-common-cli" {
        nativeBuildInputs = with self'.packages; [bat eza ripgrep tealdeer];
      } ''
        export HOME="$TMPDIR/home" XDG_CONFIG_HOME="$TMPDIR/config" XDG_CACHE_HOME="$TMPDIR/cache"
        mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" files
        test -x ${self'.packages.bat}/bin/bat
        test -x ${self'.packages.eza}/bin/eza
        test -x ${self'.packages.ripgrep}/bin/rg
        test -x ${self'.packages.tealdeer}/bin/tldr

        echo portable > files/proof.txt
        bat --color=never --paging=never --style=plain files/proof.txt | grep -Fx portable
        eza --color=never files | grep -Fx proof.txt
        rg '^portable$' files/proof.txt | grep -Fx portable
        echo --hidden > "$XDG_CONFIG_HOME/ripgrep"
        cp files/proof.txt files/.hidden
        RIPGREP_CONFIG_PATH="$XDG_CONFIG_HOME/ripgrep" rg -l '^portable$' files | grep -Fx files/.hidden
        printf '# proof\n\n> Portable help.\n' > proof.md
        tldr --no-auto-update --color never --render proof.md | grep -F 'Portable help.'
        touch "$out"
      '';
  };

  flake.modules.homeManager.packages-common = {
    config,
    lib,
    pkgs,
    ...
  }: let
    apps = self.packages.${pkgs.stdenv.hostPlatform.system};
  in {
    config = lib.mkIf config.local.features.packages-common.enable {
      home.packages = with pkgs; [
        apps.bat
        bitwarden-cli
        dust
        apps.eza
        fd
        glow
        apps.ripgrep
        apps.tealdeer
        xdg-ninja

        unzip
        python3
        coreutils
        gnutar
        usbutils
      ];
    };
  };

  flake.modules.nixos._home-state = {
    config,
    helpers,
    ...
  }: {
    preservation.preserveAt.packages-common = {
      persistentStoragePath = "/persist";
      users = helpers.mapUsersWithFeature "packages-common" config (_: _: {
        directories = [".config/Bitwarden CLI"];
      });
    };
  };
}

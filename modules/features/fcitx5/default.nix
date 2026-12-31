{self, ...}: {
  flake.modules.nixos.fcitx5 = {
    config,
    pkgs,
    lib,
    ...
  }: {
    options.local.fcitx5.principleDictionaries.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Install on-demand agent-harness principle dictionaries for fcitx5 QuickPhrase, Karukan, and Mozc.";
    };

    config = lib.mkIf config.local.features.fcitx5.enable (lib.mkMerge [
      {
        i18n.inputMethod = {
          enable = lib.mkDefault true;
          type = lib.mkDefault "fcitx5";
          fcitx5.waylandFrontend = lib.mkDefault true;
          fcitx5.addons = [
            pkgs.fcitx5-mozc-ut
            pkgs.karukan
          ];
        };
      }
      (lib.mkIf config.local.fcitx5.principleDictionaries.enable {
        i18n.inputMethod.fcitx5.quickPhraseFiles.agent-harness-principles = ./_dicts/fcitx5-quickphrase.mb;
        local.profiles =
          lib.mapAttrs (_: _: {
            xdg.dataFile = {
              "karukan-im/user_dicts/agent-harness-principles.txt".source = ./_dicts/karukan-user-dict.txt;
              "fcitx5/agent-harness-mozc.tsv".source = ./_dicts/mozc-user-dict.tsv;
            };
          })
          (lib.filterAttrs (_: u: u.enable) config.local.users);
      })
    ]);
  };

  flake.modules.nixos._home-state = {
    config,
    lib,
    ...
  }: {
    preservation.preserveAt.fcitx5 = lib.mkIf (config.i18n.inputMethod.enable && config.i18n.inputMethod.type == "fcitx5") {
      persistentStoragePath = "/persist";
      users = lib.mapAttrs (_: _: {directories = [".config/fcitx5" ".config/mozc" ".local/share/fcitx5"];}) config.local.profiles;
    };
  };

  perSystem = {config, ...}: let
    frameworkBase = config.frameworkTesting.frameworkBase;
    mkProbe = extra:
      (frameworkBase.extendModules {
        modules = [
          {
            flake.modules.nixos.fcitx5 = self.modules.nixos.fcitx5;
            configurations.nixos.fcitx5-probe.module = {
              system.stateVersion = "26.11";
              local.features.fcitx5.enable = true;
              local.users.alice.enable = true;
              imports = [extra];
            };
          }
        ];
      }).config.flake.nixosConfigurations.fcitx5-probe.config;
    enabled = mkProbe {};
    disabled = mkProbe {local.fcitx5.principleDictionaries.enable = false;};
    inspect = cfg: {
      quickPhrase = cfg.i18n.inputMethod.fcitx5.quickPhraseFiles ? agent-harness-principles;
      karukan = cfg.local.profiles.alice.xdg.dataFile ? "karukan-im/user_dicts/agent-harness-principles.txt";
      mozc = cfg.local.profiles.alice.xdg.dataFile ? "fcitx5/agent-harness-mozc.tsv";
    };
  in {
    frameworkSuites.fcitx5.testPrincipleDictionariesToggle = {
      expr = {
        enabled = inspect enabled;
        disabled = inspect disabled;
      };
      expected = {
        enabled = {
          quickPhrase = true;
          karukan = true;
          mozc = true;
        };
        disabled = {
          quickPhrase = false;
          karukan = false;
          mozc = false;
        };
      };
    };
  };
}

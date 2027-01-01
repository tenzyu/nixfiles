{self, ...}: {
  flake.modules.nixos.fcitx5 = {
    config,
    pkgs,
    lib,
    ...
  }: {
    config = lib.mkIf config.local.features.fcitx5.enable {
      i18n.inputMethod = {
        enable = lib.mkDefault true;
        type = lib.mkDefault "fcitx5";
        fcitx5.waylandFrontend = lib.mkDefault true;
        fcitx5.addons = [
          pkgs.fcitx5-mozc-ut
          pkgs.karukan
        ];
      };
    };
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
    probe =
      (frameworkBase.extendModules {
        modules = [
          {
            flake.modules.nixos.fcitx5 = self.modules.nixos.fcitx5;
            configurations.nixos.fcitx5-probe.module = {
              system.stateVersion = "26.11";
              local.features.fcitx5.enable = true;
              local.users.alice.enable = true;
            };
          }
        ];
      }).config.flake.nixosConfigurations.fcitx5-probe.config;
    data = probe.local.profiles.alice.xdg.dataFile;
  in {
    frameworkSuites.fcitx5.testInputMethodWithoutHarnessDictionaries = {
      expr = {
        inherit (probe.i18n.inputMethod) enable type;
        quickPhrase = probe.i18n.inputMethod.fcitx5.quickPhraseFiles ? agent-harness-principles;
        karukan = data ? "karukan-im/user_dicts/agent-harness-principles.txt";
        mozc = data ? "fcitx5/agent-harness-mozc.tsv";
      };
      expected = {
        enable = true;
        type = "fcitx5";
        quickPhrase = false;
        karukan = false;
        mozc = false;
      };
    };
  };
}

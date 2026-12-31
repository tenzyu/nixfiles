{
  perSystem = {
    config,
    lib,
    ...
  }: let
    adapterFixture = config.frameworkTesting.adapterFixture;
    inherit (adapterFixture) active;
  in {
    frameworkSuites.configurations.testNativeHomeRoutes = {
      expr = let
        user =
          (active.extendModules {
            modules = [
              {
                local.users.alice.features = {
                  common.enable = true;
                  home-layout.enable = true;
                  firefox.enable = true;
                  zsh.enable = true;
                  android-mic.enable = true;
                };
                local.profiles.alice = {
                  xdg = {
                    configHome = "/fixture/alice/settings";
                    dataHome = "/fixture/alice/data";
                    stateHome = lib.mkForce "/fixture/alice/history";
                  };
                  home.sessionVariables.GOBIN = "/fixture/alice/go/custom-bin";
                  home.sessionVariables.GOMODCACHE = "/fixture/alice/go/custom-mod";
                };
              }
            ];
          }).config.local.profiles.alice;
        vars = user.home.sessionVariables;
      in {
        inherit (vars) CODEX_HOME CLAUDE_CONFIG_DIR GOPATH ANDROID_USER_HOME;
        firefox = user.local.firefox.configPath;
        inherit (vars) XDG_STATE_HOME HISTFILE;
        goBinInPath = builtins.elem vars.GOBIN user.home.sessionPath;
        codexService = user.systemd.user.sessionVariables.CODEX_HOME;
        goService = user.systemd.user.sessionVariables.GOMODCACHE;
      };
      expected = {
        CODEX_HOME = "/fixture/alice/data/codex";
        CLAUDE_CONFIG_DIR = "/fixture/alice/settings/claude";
        GOPATH = "/fixture/alice/data/go";
        ANDROID_USER_HOME = "/fixture/alice/data/android";
        firefox = "/fixture/alice/settings/mozilla/firefox";
        XDG_STATE_HOME = "/fixture/alice/history";
        HISTFILE = "/fixture/alice/history/bash/history";
        goBinInPath = true;
        codexService = "/fixture/alice/data/codex";
        goService = "/fixture/alice/go/custom-mod";
      };
    };
  };
}

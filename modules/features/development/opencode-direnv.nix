{self, ...}: {
  flake.wrappers.direnv = {wlib, ...}: {
    imports = [wlib.wrapperModules.direnv];
    nix-direnv.enable = true;
  };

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
        touch "$out"
      '';
  };
}

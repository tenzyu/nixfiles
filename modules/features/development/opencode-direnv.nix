let
  packagedPlugin = pkgs:
    pkgs.replaceVars ./_opencode-direnv/direnv.ts {
      direnv = pkgs.lib.getExe pkgs.direnv;
    };
in {
  flake.modules.homeManager.opencode-direnv = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.opencode-direnv.enable {
      programs.direnv = {
        enable = true;
        nix-direnv.enable = true;
      };
      xdg.configFile."opencode/plugins/direnv.ts".source = packagedPlugin pkgs;
    };
  };

  perSystem = {pkgs, ...}: {
    checks.opencode-direnv =
      pkgs.runCommand "check-opencode-direnv" {
        nativeBuildInputs = [pkgs.bun pkgs.direnv];
      } ''
        cp ${packagedPlugin pkgs} direnv.ts
        cp ${./_opencode-direnv/direnv.test.ts} direnv.test.ts
        bun test direnv.test.ts
        touch "$out"
      '';
  };
}

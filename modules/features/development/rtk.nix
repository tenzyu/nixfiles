{inputs, ...}: let
  settings = {
    hooks.exclude_commands = [
      "jq"
      "nix eval"
      "biome"
      "bunx biome"
      "bun x biome"
      "npm run lint"
      "pnpm lint"
      "pnpm run lint"
      "yarn lint"
      "bun lint"
      "bun run lint"
    ];
    # Record an explicit refusal so `rtk init` never prompts through a
    # read-only Home Manager link.
    telemetry = {
      enabled = false;
      consent_given = false;
      consent_version = 2;
    };
  };
in {
  flake.modules.homeManager.rtk = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.rtk.enable {
      home.packages = [pkgs.llm-agents.rtk];
      xdg.configFile."rtk/config.toml".source = (pkgs.formats.toml {}).generate "rtk.toml" settings;
    };
  };

  perSystem = {pkgs, ...}: {
    checks.rtk-rewrites =
      pkgs.runCommand "check-rtk-rewrites" {
        nativeBuildInputs = [pkgs.python3 inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.rtk];
      } ''
        python3 ${./_rtk/test_rewrites.py} ${(pkgs.formats.toml {}).generate "rtk.toml" settings}
        touch "$out"
      '';
  };
}

{lib, ...}: {
  flake.modules.nixos.codex-sandbox = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.codex-sandbox.enable {
      environment.systemPackages = [pkgs.bubblewrap];
    };
  };

  flake.modules.homeManager = lib.genAttrs ["codex" "opencode"] (name: {config, pkgs, ...}: {
    config = lib.mkIf config.local.features.${name}.enable {
      home.packages = [pkgs.llm-agents.${name}];
    };
  });
}

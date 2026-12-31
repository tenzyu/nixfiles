{
  # System-provided bwrap stays outside agent-writable paths and is visible
  # to both interactive Codex and the T3 user service via /run/current-system/sw/bin.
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

  flake.modules.user.codex = {
    config,
    lib,
    pkgs,
    ...
  }: {
    options.local.codex.package = lib.mkPackageOption pkgs "codex" {nullable = true;};

    config = lib.mkIf config.local.features.codex.enable {
      local.codex.package = lib.mkDefault pkgs.llm-agents.codex;
      home.packages = [config.local.codex.package];
    };
  };
}

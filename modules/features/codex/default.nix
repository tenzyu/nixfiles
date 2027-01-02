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
    helpers,
    lib,
    osConfig,
    pkgs,
    ...
  }: let
    inherit (config.local) features ai;
    codex = import ./_home.nix lib config;
    managedRtk = helpers.featureEnabled "codex-rtk" osConfig.local.features;
    client = ai.clients.codex;
    context = import ../_agent/_guide.nix lib ai client;
    reviewer = (pkgs.formats.toml {}).generate "diff-reviewer.toml" {
      name = "diff-reviewer";
      description = "Independent review of a Git change. Start fresh with the base, target and acceptance criteria only.";
      sandbox_mode = "read-only";
      developer_instructions = context.reviewer;
    };
  in {
    options.local.codex.package = lib.mkPackageOption pkgs ["llm-agents" "codex"] {nullable = true;};

    config = lib.mkIf features.codex.enable {
      local.codex.package = lib.mkDefault (import ./_package.nix {
        inherit lib pkgs ai client reviewer;
        inherit (context) guide;
      });
      home.packages = [config.local.codex.package];
      # Login shells and T3 explicitly select their own state, including shadow homes.
      home.sessionVariables.NIXFILES_CODEX_MANAGED = "1";
      systemd.user.sessionVariables.NIXFILES_CODEX_MANAGED = "1";

      local.ai.clients.codex = {
        enable = true;
        guidePath = "${codex.relative}/AGENTS.md";
        headroomAvailable = lib.mkDefault false;
        useRtk = lib.mkDefault managedRtk;
      };
      home.file =
        context.files
        // {
          "${codex.relative}/agents/diff-reviewer.toml".source = reviewer;
        };
    };
  };
}

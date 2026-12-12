{inputs, config, ...}: let
  endpoint = config.networking.hosts.neko7.endpoints.t3code;
in {
  perSystem = {system, lib, config, ...}: {
    packages = lib.optionalAttrs (system == "x86_64-linux") {
      neko7-t3-runtime = let
        pkgs = inputs.nixpkgs.legacyPackages.${system};
        agents = inputs.llm-agents.packages.${system};
        # Use a single pinned package set, without bundled alternate providers
        # shadowing the subscription-only Codex on our profile PATH.
        t3code = agents.t3code.override {providerPackages = [];};
      in pkgs.buildEnv {
        name = "neko7-t3-runtime";
        paths = [
          t3code config.packages.agent-codex config.packages.codex-quota
          agents.rtk pkgs.git pkgs.gh pkgs.direnv pkgs.coreutils pkgs.bash
        ];
        pathsToLink = ["/bin"];
      };
    };
  };

  flake.modules.homeManager.t3code-neko7 = {
    config,
    lib,
    ...
  }: let
    # This native Nix profile is updated independently of NixOS/HM. Keep
    # the incumbent unit identity, HOME, port and provider discovery.
    profile = "${config.xdg.stateHome}/nix/profiles/t3-runtime";
  in {
    config = lib.mkIf config.local.features.t3code-neko7.enable {
      home.sessionPath = ["${profile}/bin"];
      # Pin the upstream T3-specific skills without running its installer,
      # replacing unrelated skills, or choosing additional model providers.
      home.file = lib.mapAttrs' (name: _: {
        name = ".agents/skills/${name}";
        value.source = inputs.p3-stack.outPath + "/skills/${name}";
      }) (lib.filterAttrs
        (name: kind: kind == "directory" && builtins.pathExists (inputs.p3-stack.outPath + "/skills/${name}/SKILL.md"))
        (builtins.readDir (inputs.p3-stack.outPath + "/skills")));

      # A separate unit avoids overwriting T3's own t3code.service or the
      # existing, manually managed OpenCode service on neko7.
      systemd.user.services.t3code-neko7 = {
        Unit = {
          Description = "T3 Code control plane (neko7)";
          After = ["network-online.target"];
        };
        Service = {
          Type = "simple";
          WorkingDirectory = config.home.homeDirectory;
          ExecStart = "${profile}/bin/t3 serve";
          Environment = [
            "T3CODE_HOST=${endpoint.address}"
            "T3CODE_PORT=${toString endpoint.port}"
            "T3CODE_TELEMETRY_ENABLED=false"
            # Provider discovery happens in the non-interactive systemd
            # environment, not the user's interactive shell.
            "PATH=${profile}/bin:/run/current-system/sw/bin:/etc/profiles/per-user/${config.home.username}/bin"
          ];
          UMask = "0077";
          Restart = "on-failure";
          RestartSec = 5;
        };
        Install.WantedBy = ["default.target"];
      };
    };
  };
}

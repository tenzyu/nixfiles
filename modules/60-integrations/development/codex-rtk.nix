{
  lib,
  self,
  ...
}: let
  eligible = home:
    (home.local.features.codex.enable or false)
    && (home.local.features.rtk.enable or false);

  relativeToHome = homeDir: path:
    assert lib.assertMsg (lib.hasPrefix "${homeDir}/" path)
    "codex-rtk: CODEX_HOME ${path} must be under ${homeDir}";
      lib.removePrefix "${homeDir}/" path;

  guardedHook = pkgs: names:
    assert names != [];
      pkgs.writeShellScript "codex-rtk-hook" ''
        account="$(${pkgs.coreutils}/bin/id -un 2>/dev/null || true)"
        case "$account" in
          ${lib.concatMapStringsSep "|" lib.escapeShellArg names})
            exec ${pkgs.llm-agents.rtk}/bin/rtk hook codex
            ;;
        esac
        exit 0
      '';

  instructions = pkgs: rtkConfig:
    pkgs.runCommand "rtk-codex-instructions" {
      nativeBuildInputs = [pkgs.llm-agents.rtk];
    } ''
      export HOME="$TMPDIR/home"
      export CODEX_HOME="$TMPDIR/codex"
      export XDG_CONFIG_HOME="$TMPDIR/config"
      export XDG_DATA_HOME="$TMPDIR/data"
      export XDG_CACHE_HOME="$TMPDIR/cache"
      export XDG_STATE_HOME="$TMPDIR/state"
      mkdir -p "$HOME" "$CODEX_HOME" "$XDG_CONFIG_HOME/rtk" "$XDG_DATA_HOME" "$XDG_CACHE_HOME" "$XDG_STATE_HOME"
      ln -s ${rtkConfig} "$XDG_CONFIG_HOME/rtk/config.toml"
      unset CI GITHUB_ACTIONS GITLAB_CI JENKINS_URL BUILDKITE RTK_TELEMETRY_DISABLED
      rtk init -g --codex >/dev/null
      test -s "$CODEX_HOME/RTK.md"
      cp "$CODEX_HOME/RTK.md" "$out"
    '';
in {
  flake.modules.nixos.codex-rtk = {
    config,
    lib,
    pkgs,
    ...
  }: let
    names = builtins.attrNames (
      lib.filterAttrs (_: home: eligible home) config.home-manager.users
    );
    settings.hooks.PreToolUse = [
      {
        matcher = "Bash";
        hooks = [
          {
            type = "command";
            command = "${guardedHook pkgs names}";
          }
        ];
      }
    ];
  in {
    config = lib.mkIf (config.local.features.codex-rtk.enable && names != []) {
      environment.etc."codex/config.toml".source =
        (pkgs.formats.toml {}).generate "codex-system.toml" settings;
    };
  };

  flake.modules.homeManager.codex = {
    config,
    lib,
    osConfig ? null,
    pkgs,
    ...
  }: let
    homeDir = config.home.homeDirectory;
    codexHome = config.home.sessionVariables.CODEX_HOME or "${homeDir}/.codex";
    codexRel = relativeToHome homeDir codexHome;
    rtkConfig = config.xdg.configFile."rtk/config.toml".source;
    enabled =
      osConfig
      != null
      && (osConfig.local.features.codex-rtk.enable or false)
      && eligible config;
  in {
    config = lib.mkIf enabled {
      home.file."${codexRel}/AGENTS.md".text = "@${codexHome}/RTK.md\n";
      home.file."${codexRel}/RTK.md".source = instructions pkgs rtkConfig;
    };
  };

  perSystem = {
    pkgs,
    system,
    ...
  }: {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      codex-rtk = let
        host = self.nixosConfigurations.neko7;
        home = host.config.home-manager.users.tenzyu;
      in
        import ./_internal/codex-rtk-vm.nix {
          inherit pkgs;
          systemConfig = host.config.environment.etc."codex/config.toml".source;
          rtkConfig = home.xdg.configFile."rtk/config.toml".source;
          rtkMd = home.home.file.".codex/RTK.md".source;
          agentsText = home.home.file.".codex/AGENTS.md".text;
          codex = home.programs.codex.package;
          rtk = host.pkgs.llm-agents.rtk;
        };

      codex-rtk-artifacts = let
        host = self.nixosConfigurations.neko7.config;
        home = host.home-manager.users.tenzyu;
        systemConfig = host.environment.etc."codex/config.toml".source;
        rtkMd = home.home.file.".codex/RTK.md".source;
        expectedAgents = home.home.file.".codex/AGENTS.md".text;
        homeDir = home.home.homeDirectory;
      in
        pkgs.runCommand "check-codex-rtk-artifacts" {
          nativeBuildInputs = [pkgs.python3];
          inherit systemConfig rtkMd expectedAgents homeDir;
        } ''
          python3 - <<'PY'
          import os
          import tomllib

          with open(os.environ["systemConfig"], "rb") as handle:
              settings = tomllib.load(handle)
          groups = settings["hooks"]["PreToolUse"]
          assert len(groups) == 1, groups
          group = groups[0]
          assert group["matcher"] == "Bash", group
          assert len(group["hooks"]) == 1, group
          handler = group["hooks"][0]
          assert handler["type"] == "command", handler
          command = handler["command"]
          assert os.path.isabs(command), command
          assert os.path.basename(command).endswith("-codex-rtk-hook"), command
          assert os.access(command, os.X_OK), command
          with open(command, encoding="utf-8") as handle:
              script = handle.read()
          assert "id -un" in script and "rtk hook codex" in script, script
          assert "$USER" not in script, script

          with open(os.environ["rtkMd"], encoding="utf-8") as handle:
              instructions = handle.read()
          for needle in ("rtk-owned", "# Command output", "rtk bypass"):
              assert needle in instructions, (needle, instructions)

          expected = "@" + os.environ["homeDir"] + "/.codex/RTK.md\n"
          assert os.environ["expectedAgents"] == expected, os.environ["expectedAgents"]
          PY
          touch "$out"
        '';
    };
  };
}

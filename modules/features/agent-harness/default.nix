{
  lib,
  self,
  ...
}: let
  pipeline = import ./_pipeline.nix {inherit lib;};
  guideOf = import ./_guide.nix;
in {
  flake.modules.user.agent-harness = {
    config,
    pkgs,
    ...
  }: let
    caps = config.local.ai.capabilities;
    cfg = config.local.agentHarness;
    enabledClients = lib.filterAttrs (_: c: c.enable && c.guidePath != null) config.local.ai.clients;
    clientFiles =
      lib.mapAttrs' (_name: client: let
        text =
          guideOf {
            inherit lib;
            cce = caps.cce;
            graphify = caps.graphify;
            headroom =
              if client.useHeadroom != null
              then client.useHeadroom
              else caps.headroom;
            rtk =
              if client.useRtk != null
              then client.useRtk
              else caps.rtk;
            retrieve = client.retrieveHint;
          }
          + client.extraGuide;
      in {
        name = client.guidePath;
        value = lib.mkIf (text != "") {text = lib.mkAfter text;};
      })
      enabledClients;

    skillNames =
      if cfg.package != null && cfg.installSkills && builtins.pathExists "${cfg.package}/share/agent-harness/skills"
      then builtins.attrNames (builtins.readDir "${cfg.package}/share/agent-harness/skills")
      else [];
  in {
    options.local.agentHarness = {
      package = lib.mkOption {
        type = lib.types.nullOr lib.types.package;
        default = null;
        description = "Optional detached agent-harness package supplying the harness CLI and curated skills.";
      };
      installSkills = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Link curated skills from local.agentHarness.package into ~/.agents/skills.";
      };
      modelsText = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Optional declarative ~/.agents/models.toml content.";
      };
    };

    config = lib.mkIf config.local.features.agent-harness.enable {
      local.ai.capabilities.harness = true;
      home.packages =
        lib.optional (caps.cce && caps.graphify) pkgs.diff-blast
        ++ lib.optional (cfg.package != null) cfg.package;
      home.file =
        lib.optionalAttrs (enabledClients != {}) clientFiles
        // (lib.listToAttrs (map (name: {
            name = ".agents/skills/${name}";
            value.source = "${cfg.package}/share/agent-harness/skills/${name}";
          })
          skillNames))
        // lib.optionalAttrs (cfg.modelsText != null) {
          ".agents/models.toml".text = cfg.modelsText;
        };
    };
  };

  perSystem = {
    config,
    pkgs,
    system,
    ...
  }: let
    frameworkBase = config.frameworkTesting.frameworkBase;
    adapterProbe =
      (frameworkBase.extendModules {
        modules = [
          {
            flake.modules.user = {
              inherit (self.modules.user) agent-harness code-context-engine graphify rtk headroom;
            };
            configurations.nixos.harness-probe.module = {
              system.stateVersion = "26.11";
              local.users.alice.features = {
                agent-harness.enable = true;
                code-context-engine.enable = true;
                graphify.enable = true;
                rtk.enable = true;
                headroom.enable = true;
              };
              local.profiles.alice = {
                # Prove multi-instance Headroom for a second provider family.
                local.headroom.instances.anthropic-alt = {
                  port = 8789;
                  apiFamily = "anthropic";
                  upstreamUrl = "https://api.anthropic.com";
                };
                # Prove adding a new client takes a thin declarative adapter entry.
                local.ai.clients.mock = {
                  enable = true;
                  guidePath = ".mock-agent/AGENTS.md";
                  retrieveHint = "`headroom_retrieve HASH`";
                  extraGuide = "Keep mock output concise.\n";
                };
              };
            };
          }
        ];
      }).config.flake.nixosConfigurations.harness-probe.config;
    probeHome = adapterProbe.local.profiles.alice;
    mockGuide = probeHome.home.file.".mock-agent/AGENTS.md".text or "";
  in {
    frameworkSuites.agent-harness = {
      testThinClientAdapterGeneratesGuideAndCapabilities = {
        expr = {
          caps = probeHome.local.ai.capabilities;
          hasCce = lib.hasInfix "cce-search" mockGuide;
          hasGraphify = lib.hasInfix "graphify-search" mockGuide;
          hasBlast = lib.hasInfix "diff-blast" mockGuide;
          hasRetrieve = lib.hasInfix "headroom_retrieve HASH" mockGuide;
          hasExtra = lib.hasInfix "Keep mock output concise." mockGuide;
        };
        expected = {
          caps = {
            cce = true;
            graphify = true;
            harness = true;
            headroom = true;
            rtk = true;
          };
          hasCce = true;
          hasGraphify = true;
          hasBlast = true;
          hasRetrieve = true;
          hasExtra = true;
        };
      };

      testMultiInstanceHeadroomSeparatesUnitsAndApiFamilies = let
        secondService = probeHome.systemd.user.services.headroom-anthropic-alt.Service;
        secondExec = lib.concatStringsSep " " (lib.toList secondService.ExecStart);
        secondProxy = probeHome.local.ai.proxies.anthropic-alt;
      in {
        expr = {
          hasDefault = probeHome.systemd.user.services ? headroom;
          hasSecond = probeHome.systemd.user.services ? headroom-anthropic-alt;
          hasDefaultProxy = probeHome.local.ai.proxies ? default;
          hasSecondProxy = probeHome.local.ai.proxies ? anthropic-alt;
          secondProxyApiFamily = secondProxy.apiFamily;
          secondProxyUrl = secondProxy.url;
          secondProxyUnitName = secondProxy.unitName;
          secondProxyReadyFile = secondProxy.readyFile;
          secondUsesAnthropicFlag = lib.hasInfix "--anthropic-api-url https://api.anthropic.com" secondExec;
          secondUsesOwnPort = lib.hasInfix "--port 8789" secondExec;
          secondUsesOwnRuntimeDir = secondService.RuntimeDirectory == "headroom-anthropic-alt";
        };
        expected = {
          hasDefault = true;
          hasSecond = true;
          hasDefaultProxy = true;
          hasSecondProxy = true;
          secondProxyApiFamily = "anthropic";
          secondProxyUrl = "http://127.0.0.1:8789";
          secondProxyUnitName = "headroom-anthropic-alt";
          secondProxyReadyFile = "headroom-anthropic-alt/ready";
          secondUsesAnthropicFlag = true;
          secondUsesOwnPort = true;
          secondUsesOwnRuntimeDir = true;
        };
      };
    };

    checks = lib.optionalAttrs (system == "x86_64-linux") {
      agent-harness-core =
        pkgs.runCommand "check-agent-harness-core" {
          nativeBuildInputs = [pkgs.python3];
          dispatch = pipeline.dispatcher pkgs null;
        } ''
          export HOME="$TMPDIR" XDG_CACHE_HOME="$TMPDIR/cache" XDG_CONFIG_HOME="$TMPDIR/config"
          python3 - <<'PY'
          import json, os, subprocess
          from pathlib import Path

          dispatch = os.environ["dispatch"]

          def run_dispatch(cmd, extra_env=None, session="core-1"):
              payload = {
                  "hook_event_name": "PreToolUse",
                  "tool_name": "Bash",
                  "session_id": session,
                  "cwd": os.getcwd(),
                  "tool_input": {"command": cmd},
              }
              env = dict(os.environ, **(extra_env or {}))
              out = subprocess.check_output([dispatch], input=json.dumps(payload), text=True, env=env)
              return json.loads(out) if out.strip() else {}

          # 1. Telemetry captures normal tool invocations
          assert run_dispatch("git status") == {}
          events = [json.loads(line) for line in (Path(os.environ["XDG_CACHE_HOME"]) / "agent-hooks/events.jsonl").read_text().splitlines()]
          assert any(e.get("program") == "git" and e.get("decision") == "pass" for e in events), events

          def submit(text, session="role", **env):
              event = dict(hook_event_name="UserPromptSubmit", session_id=session, prompt=text)
              assert not subprocess.check_output([dispatch], input=json.dumps(event), text=True,
                                                 env=dict(os.environ, **env)).strip()

          def denied(result):
              assert result["hookSpecificOutput"]["permissionDecision"] == "deny", result

          # Separate processes share the user role only within the same session.
          state = Path(os.environ["XDG_CACHE_HOME"]) / "agent-hooks/role-state/role"
          for start, stop in [("$orchestrator", "$orchestrator-off"), ("[role:orchestrator]", "[role:default]")]:
              submit(start)
              assert state.read_text() == "orchestrator" and state.stat().st_mode & 0o777 == 0o600
              submit("continue")
              for command in ("pytest -q", "echo " + stop, "harness-route", "harness play dict -o output"):
                  denied(run_dispatch(command, session="role"))
              assert run_dispatch("harness route resolve --role scout", session="role") == {}
              assert run_dispatch("git status --short", session="role") == {}
              assert run_dispatch("pytest -q", session="worker") == {}
              for tool in ("Read", "apply_patch"):
                  event = dict(hook_event_name="PreToolUse", session_id="role", tool_name=tool,
                               tool_input={"limit": 1, "prompt": stop})
                  denied(json.loads(subprocess.check_output([dispatch], input=json.dumps(event), text=True)))
              submit(stop, AGENT_ROLE="orchestrator")
              assert not state.exists()
              assert run_dispatch("pytest -q", session="role") == {}
              denied(run_dispatch("pytest -q", {"AGENT_ROLE": "orchestrator"}, session="role"))

          # An alias and its canonical name share a single injection stamp.
          cards = Path("decks/principles")
          cards.mkdir(parents=True)
          canonical = "separate-before-serializing-shared-state"
          (cards.parent / "decks.toml").write_text(f'[principle_aliases]\nother = "{canonical}"\n')
          (cards / f"principle-{canonical}.md").write_text("Card body")
          env = {"HARNESS_PRINCIPLES_DIR": str(cards.resolve())}
          for alias in ("serialize-shared-state-mutations", "other"):
              result = run_dispatch(f"echo [p:{alias}]", env, session=alias)
              assert f"[p:{canonical}]" in result["hookSpecificOutput"]["additionalContext"]
              assert run_dispatch(f"echo [p:{canonical}]", env, session=alias) == {}

          # 4. Deck hook forces principle card into context once per session
          injected = run_dispatch("true", {"HARNESS_ARENA_CARD": "D"}, session="arena-1")
          ctx = injected["hookSpecificOutput"]["additionalContext"]
          assert "D Premise-Killer" in ctx and "principle-attack-the-premise" in ctx, ctx
          assert run_dispatch("true", {"HARNESS_ARENA_CARD": "D"}, session="arena-1") == {}
          PY
          touch "$out"
        '';
    };
  };
}

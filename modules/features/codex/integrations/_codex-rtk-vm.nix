{
  pkgs,
  systemConfig,
  requirements,
  rtkConfig,
  agentsText,
  reviewer,
  codex,
  rtk,
}: let
  python = pkgs.python3;
  appServerProbe = pkgs.writeText "codex-rtk-app-server-probe.py" ''
    import json
    import queue
    import subprocess
    import sys
    import threading
    import time

    codex = sys.argv[1]
    cwd = sys.argv[2]
    proc = subprocess.Popen(
        [codex, "app-server", "--stdio"],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=sys.stderr,
        text=True,
    )
    lines = queue.Queue()

    def reader():
        for line in proc.stdout:
            lines.put(line)
        lines.put(None)

    threading.Thread(target=reader, daemon=True).start()

    def send(message):
        proc.stdin.write(json.dumps(message) + "\n")
        proc.stdin.flush()

    def wait_for(request_id, timeout):
        deadline = time.monotonic() + timeout
        while True:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise RuntimeError("timed out waiting for request " + str(request_id))
            try:
                line = lines.get(timeout=remaining)
            except queue.Empty:
                raise RuntimeError("timed out waiting for request " + str(request_id))
            if line is None:
                raise RuntimeError("app-server exited before request " + str(request_id))
            try:
                message = json.loads(line)
            except json.JSONDecodeError:
                continue
            if message.get("id") == request_id:
                return message

    try:
        send({
            "jsonrpc": "2.0",
            "id": 1,
            "method": "initialize",
            "params": {
                "clientInfo": {
                    "name": "codex-rtk-fixture",
                    "title": "codex-rtk-fixture",
                    "version": "0.1.0",
                }
            },
        })
        wait_for(1, 60)
        send({"jsonrpc": "2.0", "method": "initialized", "params": {}})
        send({"jsonrpc": "2.0", "id": 3, "method": "config/read", "params": {}})
        features = wait_for(3, 60)["result"]["config"]["features"]
        send({"jsonrpc": "2.0", "id": 5, "method": "configRequirements/read", "params": {}})
        required = wait_for(5, 60)["result"]["requirements"]["featureRequirements"]
        for feature in ("apps", "plugins", "remote_plugin", "plugin_sharing"):
            assert features[feature] is False, features
            assert required[feature] is False, required
        send({"jsonrpc": "2.0", "id": 4, "method": "mcpServerStatus/list", "params": {}})
        servers = wait_for(4, 60)["result"]["data"]
        assert all(server["name"] != "codex_apps" for server in servers)
        send({
            "jsonrpc": "2.0",
            "id": 2,
            "method": "hooks/list",
            "params": {"cwds": [cwd]},
        })
        print(json.dumps(wait_for(2, 60)))
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=10)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()
  '';
  mockResponses = pkgs.writeText "codex-rtk-mock-responses.py" ''
    import json
    import os
    import threading
    from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

    output_dir = "/run/codex-rtk-mock"
    os.makedirs(output_dir, exist_ok=True)
    lock = threading.Lock()
    requests = []

    def record(body):
        with lock:
            index = len(requests)
            requests.append(body)
            with open(os.path.join(output_dir, "request-" + str(index) + ".json"), "w", encoding="utf-8") as handle:
                handle.write(body)
            with open(os.path.join(output_dir, "count"), "w", encoding="utf-8") as handle:
                handle.write(str(len(requests)))
            return index

    class Handler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def log_message(self, *args):
            pass

        def do_POST(self):
            length = int(self.headers.get("Content-Length", "0"))
            body = self.rfile.read(length).decode("utf-8", errors="replace")
            index = record(body)
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Cache-Control", "no-cache")
            self.send_header("Connection", "close")
            self.end_headers()
            commands = [
                "git status",
                "cat /tmp/build.log",
                "command -v cce-search graphify-search diff-blast harness rtk",
            ]
            if index < len(commands):
                item = {
                    "id": f"fc_{index}",
                    "type": "function_call",
                    "name": "exec_command",
                    "arguments": json.dumps({"cmd": commands[index]}),
                    "call_id": f"call_{index}",
                    "status": "completed",
                }
            else:
                item = {
                    "id": "msg_1",
                    "type": "message",
                    "role": "assistant",
                    "status": "completed",
                    "content": [
                        {"type": "output_text", "text": "Done.", "annotations": []}
                    ],
                }
            events = [
                (
                    "response.output_item.done",
                    {"type": "response.output_item.done", "output_index": 0, "item": item},
                ),
                (
                    "response.completed",
                    {
                        "type": "response.completed",
                        "response": {
                            "id": "resp_" + str(index + 1),
                            "status": "completed",
                            "output": [item],
                            "usage": {
                                "input_tokens": 1,
                                "output_tokens": 1,
                                "total_tokens": 2,
                            },
                        },
                    },
                ),
            ]
            for event, payload in events:
                self.wfile.write(
                    ("event: " + event + "\ndata: " + json.dumps(payload) + "\n\n").encode()
                )
                self.wfile.flush()

    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    with open(os.path.join(output_dir, "port"), "w", encoding="utf-8") as handle:
        handle.write(str(server.server_address[1]))
    server.serve_forever()
  '';
in
  pkgs.testers.runNixOSTest {
    name = "codex-rtk";
    nodes.machine = {pkgs, ...}: {
      system.stateVersion = "26.11";
      environment.systemPackages = [codex rtk pkgs.git pkgs.coreutils];
      environment.etc."codex/config.toml".source = systemConfig;
      environment.etc."codex/requirements.toml".source = requirements;
      environment.etc."codex-rtk/rtk-config.toml".source = rtkConfig;
      environment.etc."codex-rtk/AGENTS.md".text = agentsText;
      environment.etc."codex-rtk-test/app_server_probe.py".source = appServerProbe;
      environment.etc."codex-rtk-test/mock_responses.py".source = mockResponses;
      users.users.tenzyu = {
        isNormalUser = true;
        home = "/home/tenzyu";
      };
      users.users.outsider = {
        isNormalUser = true;
        home = "/home/outsider";
      };
      virtualisation = {
        memorySize = 2048;
        cores = 2;
      };
    };
    testScript = ''
      import json
      import shlex
      import textwrap
      import tomllib

      def account_env(user, codex_dir=".codex"):
          home = f"/home/{user}"
          return shlex.join([
              "env", "NIXFILES_CODEX_MANAGED=1", f"HOME={home}", f"CODEX_HOME={home}/{codex_dir}",
              f"XDG_CONFIG_HOME={home}/.config", f"XDG_DATA_HOME={home}/.local/share",
              f"XDG_CACHE_HOME={home}/.cache", f"XDG_STATE_HOME={home}/.local/state",
              f"XDG_RUNTIME_DIR={home}/.run", "PATH=/run/current-system/sw/bin",
          ]) + " "

      machine.wait_for_unit("multi-user.target")

      system_toml = tomllib.loads(machine.succeed("cat /etc/codex/config.toml"))
      groups = system_toml["hooks"]["PreToolUse"]
      assert len(groups) == 1, groups
      assert "matcher" not in groups[0], groups
      assert system_toml["hooks"]["UserPromptSubmit"] == groups
      guard = groups[0]["hooks"][0]["command"]
      assert guard.startswith("/nix/store/"), guard
      assert machine.succeed("readlink -f /etc/codex/config.toml").strip() == "${systemConfig}"
      assert machine.succeed("readlink -f /etc/codex/requirements.toml").strip() == "${requirements}"

      machine.succeed(textwrap.dedent("""
        install -d -m 0700 -o tenzyu -g users /home/tenzyu/.codex /home/tenzyu/.config /home/tenzyu/.config/rtk /home/tenzyu/.local /home/tenzyu/.local/share /home/tenzyu/work
        install -d -m 0700 -o tenzyu -g users /home/tenzyu/.run
        runuser -u tenzyu -- mkdir -p /home/tenzyu/.local/state/agent-harness
        ln -s ${import ../../agent-harness/_fixture.nix pkgs} /home/tenzyu/.local/state/agent-harness/selected
        install -d -m 0700 -o outsider -g users /home/outsider/.run
        install -m 0644 -o tenzyu -g users /etc/codex-rtk/AGENTS.md /home/tenzyu/.codex/AGENTS.md
        install -m 0644 -o tenzyu -g users /etc/codex-rtk/rtk-config.toml /home/tenzyu/.config/rtk/config.toml
        install -d -m 0700 -o tenzyu -g users /home/tenzyu/.codex/agents
        ln -s ${reviewer} /home/tenzyu/.codex/agents/diff-reviewer.toml
        cat > /home/tenzyu/.codex/hooks.json <<'EOF'
        {"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"echo user-hook"}]}]}}
        EOF
        chown tenzyu:users /home/tenzyu/.codex/hooks.json
        runuser -u tenzyu -- git -C /home/tenzyu/work init -q
      """))

      agents = machine.succeed("cat /home/tenzyu/.codex/AGENTS.md").strip()
      assert len(agents.splitlines()) == 4 and "RTK.md" not in agents, agents
      machine.succeed("test ! -e /home/tenzyu/.codex/RTK.md")
      for needle in ("cce-search", "graphify-search", "diff-blast", "headroom_retrieve", "rtk bypass", "automatically commit"):
          assert needle in agents, (needle, agents)

      feature_list = machine.succeed(
          "timeout 30 runuser -u tenzyu -- " + account_env("tenzyu")
          + "${codex}/bin/codex -c features.plugins=true features list"
      )
      assert any(line.split()[0:1] == ["plugins"] and line.split()[-1] == "false"
                 for line in feature_list.splitlines()), feature_list

      app_server = json.loads(machine.succeed(
          "timeout 90 runuser -u tenzyu -- " + account_env("tenzyu")
          + "${python}/bin/python3 /etc/codex-rtk-test/app_server_probe.py ${codex}/bin/codex /home/tenzyu/work"
      ))
      entries = app_server["result"]["data"]
      assert len(entries) == 1, entries
      hooks = entries[0]["hooks"]
      system_hooks = [hook for hook in hooks if hook["source"] == "system"]
      def check_managed(registered):
          assert len(registered) == 2, registered
          assert {h["eventName"] for h in registered} == {"preToolUse", "userPromptSubmit"}, registered
          for hook in registered:
              assert hook["command"] == guard, hook
              assert hook["enabled"] is True, hook
              assert hook["isManaged"] is True, hook
              assert hook["trustStatus"] == "managed", hook

      check_managed(system_hooks)
      user_hooks = [hook for hook in hooks if hook["source"] == "user"]
      assert len(user_hooks) == 1, hooks
      user_hook = user_hooks[0]
      assert user_hook["command"] == "echo user-hook", user_hook
      assert user_hook["enabled"] is True, user_hook
      assert user_hook["isManaged"] is False, user_hook
      assert user_hook["trustStatus"] == "untrusted", user_hook

      payload = json.dumps({
          "session_id": "fixture-session",
          "transcript_path": "/fixture/transcript.jsonl",
          "cwd": "/home/tenzyu/work",
          "hook_event_name": "PreToolUse",
          "model": "fixture-model",
          "permission_mode": "default",
          "tool_name": "Bash",
          "tool_input": {"command": "git status"},
          "tool_use_id": "fixture-tool-use",
      })
      def invoke(command):
          event = json.loads(payload)
          event["tool_input"]["command"] = command
          raw = machine.succeed(
              "printf '%s' " + shlex.quote(json.dumps(event)) + " | timeout 30 runuser -u tenzyu -- "
              + account_env("tenzyu") + shlex.quote(guard)
          )
          return json.loads(raw) if raw.strip() else {}

      store = "/nix/store/" + "0" * 32
      repeated = invoke(f"G={store}-git; D={store}-delta; git status")["hookSpecificOutput"]
      assert repeated["permissionDecision"] == "deny" and "nix shell" in repeated["permissionDecisionReason"]
      for cmd in ["nix-eval-jobs --flake .", "rg .", "grep -R . .", "cat -- run.jsonl", 'cd $P; cat "$d/doctor.log"; ls integration']:
          assert invoke(cmd)["hookSpecificOutput"]["permissionDecision"] == "deny"
      for cmd in ["echo nix-eval-jobs", "rg --files", "cat README.md", "cat run.log | tail -n 2", "rg . > out", "tail -n 40 run.log"]:
          assert invoke(cmd).get("hookSpecificOutput", {}).get("permissionDecision") != "deny"
      for cmd in ["git status --porcelain", "rg --json foo", "git diff | jq .", "cat data.json"]:
          assert not invoke(cmd), cmd
      machine.succeed("echo hello > /tmp/sample.py")
      assert not invoke("cat /tmp/sample.py")
      assert "additionalContext" in invoke("cat /tmp/sample.py")["hookSpecificOutput"]
      assert invoke("cat /tmp/sample.py")["hookSpecificOutput"]["permissionDecision"] == "deny"
      guarded = invoke("git status")
      specific = guarded["hookSpecificOutput"]
      assert specific["permissionDecision"] == "allow", guarded
      assert specific["updatedInput"]["command"] == "rtk git status", guarded

      outsider = machine.succeed(
          "printf '%s' " + shlex.quote(payload) + " | timeout 30 runuser -u outsider -- "
          + account_env("outsider") + "USER=tenzyu " + shlex.quote(guard)
      )
      assert outsider.strip() == "", repr(outsider)

      machine.succeed(
          "systemd-run --unit=codex-rtk-mock --collect ${python}/bin/python3 /etc/codex-rtk-test/mock_responses.py"
      )
      machine.wait_until_succeeds("test -s /run/codex-rtk-mock/port", timeout=30)
      port = machine.succeed("cat /run/codex-rtk-mock/port").strip()
      machine.succeed(
          "cat > /home/tenzyu/.codex/config.toml <<'EOF'\n"
          "model = \"mock-model\"\n"
          "model_provider = \"mock\"\n"
          "approval_policy = \"never\"\n"
          "sandbox_mode = \"danger-full-access\"\n"
          "\n"
          "[model_providers.mock]\n"
          "name = \"Mock\"\n"
          "base_url = \"http://127.0.0.1:" + port + "/v1\"\n"
          "wire_api = \"responses\"\n"
          "requires_openai_auth = false\n"
          "request_max_retries = 0\n"
          "stream_max_retries = 0\n"
          "EOF\n"
          "chown tenzyu:users /home/tenzyu/.codex/config.toml"
      )

      machine.succeed(textwrap.dedent("""
        install -d -m 0700 -o tenzyu -g users /home/tenzyu/.codex-shadow
        ln -s /home/tenzyu/.codex/config.toml /home/tenzyu/.codex-shadow/config.toml
        ln -s /home/tenzyu/.codex/hooks.json /home/tenzyu/.codex-shadow/hooks.json
        ln -s /home/tenzyu/.codex/AGENTS.md /home/tenzyu/.codex-shadow/AGENTS.md
      """))

      shadow_server = json.loads(machine.succeed(
          "timeout 90 runuser -u tenzyu -- " + account_env("tenzyu", ".codex-shadow")
          + "${python}/bin/python3 /etc/codex-rtk-test/app_server_probe.py ${codex}/bin/codex /home/tenzyu/work"
      ))
      shadow_entries = shadow_server["result"]["data"]
      assert len(shadow_entries) == 1, shadow_entries
      shadow_hooks = shadow_entries[0]["hooks"]
      shadow_system = [hook for hook in shadow_hooks if hook["source"] == "system"]
      check_managed(shadow_system)
      shadow_user = [hook for hook in shadow_hooks if hook["source"] == "user"]
      assert len(shadow_user) == 1, shadow_hooks
      assert shadow_user[0]["isManaged"] is False, shadow_user
      assert shadow_user[0]["trustStatus"] == "untrusted", shadow_user

      machine.succeed("echo LOG_BODY_MUST_STAY_LOCAL > /tmp/build.log")
      exec_output = machine.succeed(
          "timeout 120 runuser -u tenzyu -- " + account_env("tenzyu") + "RTK_HOOK_AUDIT=1 "
          + "${codex}/bin/codex exec --skip-git-repo-check -C /home/tenzyu/work "
          + shlex.quote("run git status")
          + " < /dev/null"
      )
      assert "Done." in exec_output, exec_output

      machine.wait_until_succeeds("test \"$(cat /run/codex-rtk-mock/count)\" = 4", timeout=30)
      count = machine.succeed("cat /run/codex-rtk-mock/count").strip()
      assert count == "4", count
      first_request = machine.succeed("cat /run/codex-rtk-mock/request-0.json")
      assert "diff-reviewer" in first_request, [t.get("name") for t in json.loads(first_request)["tools"]]
      for line in agents.splitlines():
          assert json.dumps(line, ensure_ascii=False)[1:-1] in first_request, line
      second_request = json.loads(machine.succeed("cat /run/codex-rtk-mock/request-1.json"))
      outputs = [
          item["output"]
          for item in second_request["input"]
          if item.get("type") == "function_call_output"
      ]
      assert any("clean \u2014 nothing to commit" in output for output in outputs), outputs

      log_request = machine.succeed("cat /run/codex-rtk-mock/request-2.json")
      assert "Select log lines" in log_request and "LOG_BODY_MUST_STAY_LOCAL" not in log_request

      tools_request = json.loads(machine.succeed("cat /run/codex-rtk-mock/request-3.json"))
      tool_output = [item["output"] for item in tools_request["input"] if item.get("type") == "function_call_output"][-1]
      for tool in ("cce-search", "graphify-search", "diff-blast", "harness", "rtk"):
          assert "/bin/" + tool in tool_output, tool_output

      audit = machine.succeed("cat /home/tenzyu/.local/share/rtk/hook-audit.log")
      rewrites = [
          line for line in audit.splitlines()
          if "rewrite | git status | rtk git status" in line
      ]
      assert len(rewrites) == 1, audit
    '';
  }

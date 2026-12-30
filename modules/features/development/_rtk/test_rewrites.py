"""RTK preserves Biome/lint exclusions and initializes Codex without writing."""

import fcntl
import json
import os
import pty
import select
import struct
import subprocess
import sys
import tempfile
import termios
import time

CONFIG = sys.argv[1]
CI_VARS = (
    "CI",
    "GITHUB_ACTIONS",
    "GITLAB_CI",
    "JENKINS_URL",
    "BUILDKITE",
    "RTK_TELEMETRY_DISABLED",
)
EXCLUDED = (
    "jq . foo.json",
    "nix eval .#x",
    "biome --version",
    "npx biome check .",
    "bunx biome check .",
    "bun x biome check .",
    "pnpm exec biome check .",
    "pnpm dlx biome check .",
    "npm exec biome check .",
    "yarn biome check .",
    "/nix/store/example/bin/biome check .",
    "npm run lint",
    "pnpm lint",
    "pnpm run lint",
    "yarn lint",
    "bun lint",
    "bun run lint",
)


def clean_env(**overrides):
    env = {k: v for k, v in os.environ.items() if k not in CI_VARS}
    env.update(overrides)
    return env


def assert_rewrites(env):
    for command in EXCLUDED:
        result = subprocess.run(["rtk", "rewrite", command], capture_output=True, text=True, env=env)
        assert result.returncode == 1 and not result.stdout, (command, result)
    result = subprocess.run(["rtk", "rewrite", "git status && biome check ."], capture_output=True, text=True, env=env)
    assert result.returncode in (0, 3), result
    assert result.stdout.strip() == "rtk git status && biome check .", result


def codex_payload(command="git status", **overrides):
    payload = {
        "session_id": "fixture-session",
        "transcript_path": "/fixture/transcript.jsonl",
        "cwd": "/fixture",
        "hook_event_name": "PreToolUse",
        "model": "fixture-model",
        "permission_mode": "default",
        "tool_name": "Bash",
        "tool_input": {"command": command},
        "tool_use_id": "fixture-tool-use",
    }
    payload.update(overrides)
    return payload


def run_codex_hook(env, payload):
    result = subprocess.run(
        ["rtk", "hook", "codex"],
        input=json.dumps(payload),
        capture_output=True,
        text=True,
        env=env,
    )
    assert result.returncode == 0, result
    return result.stdout


def assert_no_rewrite(env, payload, label):
    output = run_codex_hook(env, payload)
    assert output.strip() == "", (label, output)
    assert "updatedInput" not in output, (label, output)


def init_environment(root):
    paths = {
        "HOME": os.path.join(root, "home"),
        "CODEX_HOME": os.path.join(root, "codex"),
        "XDG_CONFIG_HOME": os.path.join(root, "config"),
        "XDG_DATA_HOME": os.path.join(root, "data"),
        "XDG_CACHE_HOME": os.path.join(root, "cache"),
        "XDG_STATE_HOME": os.path.join(root, "state"),
    }
    for path in paths.values():
        os.makedirs(path, exist_ok=True)
    os.makedirs(os.path.join(paths["XDG_CONFIG_HOME"], "rtk"), exist_ok=True)
    return clean_env(TERM="xterm", **paths), paths


def run_pty(argv, env, answer=None, timeout=30):
    master, slave = pty.openpty()
    fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 80, 0, 0))
    proc = subprocess.Popen(argv, stdin=slave, stdout=slave, stderr=slave, env=env, close_fds=True)
    os.close(slave)
    output = bytearray()
    deadline = time.monotonic() + timeout
    answer_stage = 0
    enter_at = None
    try:
        while True:
            now = time.monotonic()
            if now >= deadline:
                raise AssertionError(
                    f"timed out waiting for {argv}: {output.decode(errors='replace')[-2000:]}"
                )
            if enter_at is not None and now >= enter_at:
                os.write(master, b"\r")
                answer_stage = 2
                enter_at = None
            ready, _, _ = select.select([master], [], [], min(0.1, max(0.0, deadline - now)))
            eof = False
            if ready:
                try:
                    chunk = os.read(master, 4096)
                except OSError:
                    chunk = b""
                if chunk:
                    output.extend(chunk)
                    if answer is not None and answer_stage == 0 and b"Enable anonymous telemetry?" in output:
                        os.write(master, answer)
                        answer_stage = 1
                        enter_at = time.monotonic() + 0.3
                else:
                    eof = True
            if eof:
                try:
                    proc.wait(timeout=max(0.1, deadline - time.monotonic()))
                except subprocess.TimeoutExpired:
                    raise AssertionError(
                        f"timed out waiting for {argv}: {output.decode(errors='replace')[-2000:]}"
                    )
                break
            if proc.poll() is not None and not ready:
                break
    except BaseException:
        proc.kill()
        proc.wait()
        raise
    finally:
        os.close(master)
    return proc.wait(timeout=5), output.decode(errors="replace")


def test_rewrites():
    root = tempfile.mkdtemp(prefix="rtk-rewrites-")
    config_dir = os.path.join(root, "config")
    home = os.path.join(root, "home")
    os.makedirs(os.path.join(config_dir, "rtk"))
    os.makedirs(home)
    os.symlink(CONFIG, os.path.join(config_dir, "rtk", "config.toml"))
    env = clean_env(XDG_CONFIG_HOME=config_dir, HOME=home)
    assert_rewrites(env)

    rewritten = json.loads(run_codex_hook(env, codex_payload("git status")))
    specific = rewritten["hookSpecificOutput"]
    assert specific["permissionDecision"] == "allow", rewritten
    assert specific["updatedInput"]["command"] == "rtk git status", rewritten

    assert_no_rewrite(env, codex_payload("biome check ."), "excluded biome")
    assert_no_rewrite(env, codex_payload("pnpm lint"), "excluded pnpm lint")
    assert_no_rewrite(env, codex_payload("rtk git status"), "already wrapped")
    assert_no_rewrite(
        env,
        codex_payload("git status", permission_mode="danger-full-access"),
        "unsupported permission mode",
    )
    assert_no_rewrite(
        env,
        codex_payload("git status", tool_name="Read", tool_input={"file_path": "/fixture/file"}),
        "non-Bash tool",
    )
    assert_no_rewrite(
        env,
        codex_payload("git status", hook_event_name="PostToolUse"),
        "non-PreToolUse event",
    )
    print("Codex hook rewrites bare git status and preserves exclusions.")


def test_read_only_init():
    root = tempfile.mkdtemp(prefix="rtk-init-")
    env, paths = init_environment(root)
    codex_home = paths["CODEX_HOME"]
    config_link = os.path.join(paths["XDG_CONFIG_HOME"], "rtk", "config.toml")
    os.symlink(CONFIG, config_link)

    agents_path = os.path.join(codex_home, "AGENTS.md")
    with open(agents_path, "w") as handle:
        handle.write("# Foreign instructions\n\nKeep this.\n")
    hooks_path = os.path.join(codex_home, "hooks.json")
    with open(hooks_path, "w") as handle:
        json.dump(
            {
                "hooks": {
                    "PreToolUse": [
                        {
                            "matcher": "Bash",
                            "hooks": [{"type": "command", "command": "echo foreign"}],
                        }
                    ]
                }
            },
            handle,
            indent=2,
        )

    original_config = open(CONFIG, "rb").read()
    for attempt in (1, 2):
        code, output = run_pty(["rtk", "init", "-g", "--codex"], env)
        assert code == 0, (attempt, code, output)
        assert "Enable anonymous telemetry?" not in output, output
        assert "Failed to save telemetry consent" not in output, output

    assert os.readlink(config_link) == CONFIG
    assert open(CONFIG, "rb").read() == original_config

    hooks = json.load(open(hooks_path))
    groups = hooks["hooks"]["PreToolUse"]
    rtk_hooks = [
        handler
        for group in groups
        for handler in group["hooks"]
        if handler.get("command") == "rtk hook codex"
    ]
    assert len(rtk_hooks) == 1, hooks
    assert any(
        handler.get("command") == "echo foreign"
        for group in groups
        for handler in group["hooks"]
    ), hooks

    agents = open(agents_path).read()
    reference = f"@{codex_home}/RTK.md"
    assert sum(line == reference for line in agents.splitlines()) == 1, agents
    assert "# Foreign instructions" in agents and "Keep this." in agents, agents

    instructions = open(os.path.join(codex_home, "RTK.md")).read()
    for needle in ("rtk-owned", "# Command output", "rtk bypass"):
        assert needle in instructions, (needle, instructions)

    assert_rewrites(env)
    print("Codex init is idempotent against a read-only symlinked config.")


def test_telemetry_prompt_control():
    root = tempfile.mkdtemp(prefix="rtk-control-")
    env, paths = init_environment(root)
    store = os.path.join(root, "rtk.toml")
    with open(store, "w") as handle:
        handle.write('[hooks]\nexclude_commands = ["biome", "pnpm lint"]\n')
    os.chmod(store, 0o444)
    os.symlink(store, os.path.join(paths["XDG_CONFIG_HOME"], "rtk", "config.toml"))

    code, output = run_pty(["rtk", "init", "-g", "--codex"], env, answer=b"n")
    assert "Enable anonymous telemetry?" in output, output
    assert "Failed to save telemetry consent" in output, output
    assert code != 0, (code, output)
    print("Codex init still prompts and fails without telemetry refusal.")


test_rewrites()
test_read_only_init()
test_telemetry_prompt_control()

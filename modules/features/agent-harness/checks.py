import fcntl
import json
import os
import subprocess
import tempfile
from pathlib import Path
from unittest.mock import patch


blocked = [
    "nix-eval-jobs --flake .", "X=1 nix-eval-jobs --json | jq .",
    "true && /opt/bin/nix-eval-jobs > out", "echo $(nix-eval-jobs --help)",
    "env FOO=bar command -- nix-eval-jobs", "timeout 60s nix-eval-jobs",
    "nix shell nixpkgs#nix-eval-jobs --command nix-eval-jobs --flake .",
    "nix --offline shell nixpkgs#nix-eval-jobs -c nix-eval-jobs",
    "nix run nixpkgs#nix-eval-jobs -- --flake .", "rtk bypass nix-eval-jobs",
    "systemd-run --user --scope -p MemoryMax=15G nix-eval-jobs",
    "bash -lc 'true && nix-eval-jobs --flake . | jq .'",
    "sudo -n /usr/bin/nix-eval-jobs", "rtk proxy env nix-eval-jobs",
    "iets nix-eval-jobs --flake .", "'nix-eval-'jobs --flake .",
]
allowed = [
    "echo nix-eval-jobs", "printf '%s' 'nix-eval-jobs --flake .'",
    "rg nix-eval-jobs justfile", "command -v nix-eval-jobs",
    "nix shell nixpkgs#nix-eval-jobs -c echo nix-eval-jobs",
    "nix eval .#nix-eval-jobs", "my-nix-eval-jobs --help",
    "sh -c 'echo nix-eval-jobs'", "bash -c 'rg nix-eval-jobs .'",
    "git log --grep=nix-eval-jobs", "true # nix-eval-jobs",
]


def check_guide(guide, retrieve_marker):
    lines = guide.splitlines()
    assert len(lines) == 4 and "RTK.md" not in guide, guide
    assert "cce-search" in lines[0] and "graphify-search" in lines[1], guide
    for marker in ("diff-blast", "rtk bypass", "targeted read", retrieve_marker):
        assert marker in lines[2], guide
    for marker in ("After successful verification", "automatically commit only your own task changes",
                   "Conventional Commits", "explicit no-commit requests", "Push only on explicit request"):
        assert marker in lines[3], guide


def check_guard(invoke):
    for cmd in blocked:
        result = invoke(cmd)
        assert "deny" in result, (cmd, result)
        reason = result["deny"]
        assert all(s in reason for s in ("GC_DONT_GC=1", "OOM", "just eval-checks", "just check", "nix eval"))
    for cmd in allowed:
        assert "deny" not in invoke(cmd), cmd
    print(f"Evaluator guard: {len(blocked)} blocked, {len(allowed)} allowed")


def check_patch(invoke):
    with tempfile.TemporaryDirectory() as root:
        def git(*args):
            return subprocess.run(["git", *args], cwd=root, capture_output=True)

        git("init", "-q").check_returncode()
        path = Path(root) / "fixture.py"
        path.write_text("pass\n")
        git("add", "fixture.py").check_returncode()
        lines = [f"def method_{i}(): return {i}\n" for i in range(800)]
        lines[393] = "def middle_sentinel(): return 393\n"
        path.write_text("".join(lines))
        for option in ("--exit-code", "--invalid-fixture-option"):
            args = ["diff", option]
            expected = git(*args)
            command = "git " + " ".join(args)
            decision = invoke(command)
            assert not decision, (command, decision)
            actual = subprocess.run(command.split(), cwd=root, capture_output=True)
            assert (actual.stdout, actual.stderr, actual.returncode) == (
                expected.stdout, expected.stderr, expected.returncode)
            if option == "--exit-code":
                assert b"middle_sentinel" in actual.stdout and actual.returncode == 1
            else:
                assert actual.stderr and actual.returncode > 1


def check_pipeline(invoke, state_name):
    check_guard(invoke)
    check_patch(invoke)
    for cmd in ["git status", "ls -la", "rg foo", "git log --format=%H"]:
        result = invoke(cmd)
        assert result.get("rewrite") == "rtk " + cmd, (cmd, result)
    for cmd in [
        "gh pr list --json number,title", "gh pr list --json number | jq .", "rg --json foo",
        "jq . foo.json", "nix eval .#x", "nix eval --json .#x", "git diff | jq .", "cat foo.json",
        "git status --porcelain", "cat foo.json | jq .", "cargo check --message-format=json",
        "gh api /repos/x/y --jq .name", "git status && nix eval --json .#x", "rtk git status",
        "cce-search foo", "graphify update .", "git status --porcelain=v2", "cat 'my data.json'",
        "git status | jq -r .", "git diff", "git diff --staged", "git -C src diff HEAD",
        "git --no-pager show HEAD", "git log -p", "git diff --no-index a b", "git format-patch -1",
        "git diff && git status", "git diff 2> errors",
    ]:
        result = invoke(cmd)
        assert not result, (cmd, result)
    for cmd in [
        "git diff && git add -A", "git diff | nix-eval-jobs",
        "cat foo.log", "rg .", 'rg ".*"', "grep -R . .", "git add -A",
        'git commit --no-verify -m "x"', "git push --force origin main",
        "git -C repo push origin +HEAD:refs/heads/master", "git add --all && jq .",
        "git commit -n", "git push -f origin master | cat",
    ]:
        result = invoke(cmd)
        assert "deny" in result, (cmd, result)
    for cmd in ["rg . > out", "git add -- -A", "git push --force-with-lease origin main"]:
        assert "deny" not in invoke(cmd)
    path = Path("example.py")
    path.write_text("a")
    cmd = "cat example.py"
    assert not invoke(cmd)
    soft = invoke(cmd)
    assert soft["advice"] and "\n" not in soft["advice"]
    assert "deny" in invoke(cmd)
    assert not invoke("true")
    assert "advice" in invoke(cmd)
    assert not invoke(cmd, "other")
    path.write_text("bc")
    assert not invoke(cmd)
    assert not invoke("sed -n '1,2p' example.py")
    home = Path(os.environ["XDG_CACHE_HOME"]) / "agent-hooks"
    state = home / "state" / state_name
    data = json.loads(state.read_text())
    data["records"][str(path.resolve())]["time"] -= 901
    state.write_text(json.dumps(data))
    assert not invoke(cmd)
    for i in range(10):
        invoke("true")
    assert not invoke(cmd)
    state.write_text("broken")
    assert not invoke(cmd)
    os.environ["AGENT_HOOKS_OBSERVE_ONLY"] = "1"
    assert not invoke(cmd) and not invoke(cmd)
    last = json.loads((home / "audit.jsonl").read_text().splitlines()[-1])
    assert last["observe"] and last["decision"] == "deny"
    del os.environ["AGENT_HOOKS_OBSERVE_ONLY"]
    Path(".git").mkdir(exist_ok=True)
    os.utime(path, (0, 0))
    path.chmod(0o700)
    for tool in ("cce-search", "graphify-search", "none"):
        tools = Path.cwd() / tool
        tools.mkdir()
        if tool != "none":
            (tools / tool).symlink_to(path.resolve())
        with patch.dict(os.environ, PATH=str(tools)):
            assert not invoke(cmd, tool)
            advice = invoke(cmd, tool)["advice"]
            assert "sed -n '1,60p' -- FILE" in advice, advice
            assert ("cce-search" in advice) == (tool == "cce-search"), advice
            assert "graphify-search" not in advice, advice
            if tool == "none":
                for _ in range(3):
                    assert invoke("rg --files", tool).keys() <= {"rewrite"}
                continue
            assert not invoke("rg --files", tool)
            advice = invoke("rg --files", tool)["advice"]
            assert "rg --files -g '*.py'" in advice, advice
            assert ("graphify-search" in advice) == (tool == "graphify-search"), advice
            assert "cce-search" not in advice, advice
            assert "deny" in invoke("rg --files", tool)

    with patch.dict(os.environ, PATH=str(Path.cwd() / "cce-search")):
        # Prime a repeat that would normally get advice. Keep the lock until
        # the hook returns, with invoke's subprocess timeout guarding deadlock.
        assert not invoke("rg --files")
        before = state.read_bytes()
        with state.with_suffix(".lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            assert not invoke("rg --files")
            assert state.read_bytes() == before
        assert "advice" in invoke("rg --files")

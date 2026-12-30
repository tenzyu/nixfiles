"""Behavioral cases shared by harness-specific hook tests."""
import fcntl
import json
import os
from pathlib import Path


# Payloads only. The evaluator is never launched.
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


def check_guard(invoke):
    for cmd in blocked:
        result = invoke(cmd)
        assert "deny" in result, (cmd, result)
        reason = result["deny"]
        assert all(s in reason for s in ("GC_DONT_GC=1", "OOM", "just eval-checks", "just check", "nix eval"))
    for cmd in allowed:
        assert "deny" not in invoke(cmd), cmd
    print(f"Evaluator guard: {len(blocked)} blocked, {len(allowed)} allowed")


def check_pipeline(invoke, state_name):
    check_guard(invoke)
    for cmd in ["git status", "ls -la", "rg foo", "git log --format=%H"]:
        result = invoke(cmd)
        print(cmd, result, flush=True)
        assert result["rewrite"] == "rtk " + cmd
    for cmd in [
        "gh pr list --json number,title", "gh pr list --json number | jq .", "rg --json foo",
        "jq . foo.json", "nix eval .#x", "nix eval --json .#x", "git diff | jq .", "cat foo.json",
        "git status --porcelain", "cat foo.json | jq .", "cargo check --message-format=json",
        "gh api /repos/x/y --jq .name", "git status && nix eval --json .#x", "rtk git status",
        "cce-search foo", "graphify update .", "git status --porcelain=v2", "cat 'my data.json'",
        "git status | jq -r .",
    ]:
        result = invoke(cmd)
        print(cmd, result, flush=True)
        assert not result
    for cmd in [
        "cat foo.log", "rg .", 'rg ".*"', "grep -R . .", "git add -A",
        'git commit --no-verify -m "x"', "git push --force origin main",
        "git -C repo push origin +HEAD:refs/heads/master", "git add --all && jq .",
        "git commit -n", "git push -f origin master | cat",
    ]:
        result = invoke(cmd)
        print(cmd, result, flush=True)
        assert "deny" in result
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
    path.chmod(0o700)
    Path("cce-search").symlink_to(path)
    os.environ["PATH"] += ":" + os.getcwd()
    assert not invoke("rg --files")
    assert "advice" in invoke("rg --files")
    assert "deny" in invoke("rg --files")

    # Contended state must time out without an RTK rewrite or a denial.
    with state.with_suffix(".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        assert not invoke("rg --files")

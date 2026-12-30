import json
import os
from pathlib import Path
import subprocess

payload = dict(session_id="fixture", cwd=os.getcwd(), hook_event_name="PreToolUse",
               tool_name="Bash", tool_use_id="call", permission_mode="default",
               transcript_path="/fixture/transcript.jsonl", model="fixture")


def invoke(cmd, hook="pipeline"):
    raw = subprocess.check_output([os.environ[hook]], text=True, timeout=5,
                                  input=json.dumps(dict(payload, tool_input={"command": cmd})))
    return json.loads(raw)["hookSpecificOutput"] if raw.strip() else {}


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
for hook in ("pipeline", "noRtk"):
    for cmd in blocked:
        result = invoke(cmd, hook)
        assert result["permissionDecision"] == "deny", (cmd, result)
        reason = result["permissionDecisionReason"]
        assert all(s in reason for s in ("GC_DONT_GC=1", "OOM", "just eval-checks", "just check", "nix eval"))
    for cmd in allowed:
        assert invoke(cmd, hook).get("permissionDecision") != "deny", cmd
print(f"Evaluator guard: {len(blocked)} blocked, {len(allowed)} allowed, with and without RTK")

for cmd in ["git status", "ls -la", "rg foo", "git log --format=%H"]:
    result = invoke(cmd)
    print(cmd, result, flush=True)
    assert result["updatedInput"]["command"] == "rtk " + cmd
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
    assert not result.get("updatedInput") and result.get("permissionDecision") != "deny"
for cmd in [
    "cat foo.log", "rg .", 'rg ".*"', "grep -R . .", "git add -A",
    'git commit --no-verify -m "x"', "git push --force origin main",
    "git -C repo push origin +HEAD:refs/heads/master", "git add --all && jq .",
    "git commit -n", "git push -f origin master | cat",
]:
    result = invoke(cmd)
    print(cmd, result, flush=True)
    assert result["permissionDecision"] == "deny"
for cmd in ["rg . > out", "git add -- -A", "git push --force-with-lease origin main"]:
    assert invoke(cmd).get("permissionDecision") != "deny"
assert not invoke("git status", "noRtk")
assert invoke("git add -A", "noRtk")["permissionDecision"] == "deny"

path = Path("example.py")
path.write_text("a")
cmd = "cat example.py"
assert not invoke(cmd)
soft = invoke(cmd)
assert set(soft) == {"hookEventName", "additionalContext"} and "\n" not in soft["additionalContext"]
assert invoke(cmd)["permissionDecision"] == "deny"
assert not invoke("true")
assert "additionalContext" in invoke(cmd)
payload["session_id"] = "other"
assert not invoke(cmd)
payload["session_id"] = "fixture"
path.write_text("bc")
assert not invoke(cmd)
assert not invoke("sed -n '1,2p' example.py")
home = Path(os.environ["XDG_CACHE_HOME"]) / "agent-hooks"
state = home / "state/fixture.json"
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
assert "additionalContext" in invoke("rg --files")
assert invoke("rg --files")["permissionDecision"] == "deny"

# Contended state must time out without an RTK rewrite or a denial.
import fcntl
with state.with_suffix(".lock").open("a") as lock:
    fcntl.flock(lock, fcntl.LOCK_EX)
    assert not invoke("rg --files")

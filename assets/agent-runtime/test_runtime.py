"""Offline regression checks for quota projection, admission, and RTK policy."""
import importlib.util
import json
from pathlib import Path
import sys
import tempfile

ROOT = Path(__file__).parent


def load(name):
    spec = importlib.util.spec_from_file_location(name, ROOT / (name + ".py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


quota = load("quota")
hook = load("rtk_guard")
account = {"type": "chatgpt", "planType": "business", "email": "private@example.test"}
limit = {
    "limitId": "codex",
    "primary": {"usedPercent": 10, "windowDurationMins": 300, "resetsAt": 100},
    "secondary": {"usedPercent": 20, "windowDurationMins": 10080, "resetsAt": 200},
    "credits": {"hasCredits": False, "balance": "private"},
}
limits = {"rateLimits": limit, "ordinaryUsageAllowed": True,
          "accountId": "private-account", "rateLimitResetCredits": {"credits": ["private"]}}
data = quota.project_usage(account, limits)
assert "private" not in json.dumps(data), data
assert quota.admission(data, 5) is None
for used in (95, 100, None, -1, 101, True):
    data["buckets"]["codex"]["primary"]["usedPercent"] = used
    assert quota.admission(data, 5), used
data = quota.project_usage(account, limits)
data["ordinaryUsageAllowed"] = None
assert quota.admission(data, 5)
data = quota.project_usage(account, limits)
data["buckets"]["codex"]["hasCredits"] = True
assert quota.admission(data, 5)
data = quota.project_usage(account, limits)
data["buckets"]["gpt-6.3-astra"] = dict(data["buckets"]["codex"])
data["buckets"]["gpt-6.3-astra"]["rateLimitReachedType"] = "rate_limit_reached"
assert quota.admission(data, 5)
assert quota.admission({"ordinaryUsageAllowed": True, "buckets": {}}, 5)
for command in ("git status", "git status --short --branch", "git diff --stat",
                "git log --oneline -n 10"):
    assert hook.eligible(command), command
for command in ("git push", "git commit", "git diff --output=/tmp/x",
                "git status; git push", "git status && git push",
                "git status > /tmp/x", "git log --format=%h",
                "git -c core.sshCommand=evil status", "cargo test",
                "biome check .", "git status\nrm -rf ."):
    assert not hook.eligible(command), command

# Exercise real stdio request/response flow against a credential-free fake app server.
with tempfile.TemporaryDirectory() as tmp:
    fixture = Path(tmp) / "codex"
    fixture.write_text("#!" + sys.executable + "\n" + """
import json, sys
for line in sys.stdin:
    m = json.loads(line)
    if "id" not in m:
        continue
    method = m["method"]
    if method == "initialize":
        result = {}
    elif method == "account/read":
        result = {"account": {"type": "chatgpt", "planType": "business", "email": "secret"}}
    elif method == "account/rateLimits/read":
        result = {"ordinaryUsageAllowed": True, "rateLimits": {
            "limitId": "codex", "primary": {"usedPercent": 12, "windowDurationMins": 300, "resetsAt": 100}}}
    else:
        raise RuntimeError("unexpected request")
    print(json.dumps({"method": "unrelated/event", "params": {"private": "secret"}}), flush=True)
    print(json.dumps({"id": m["id"], "result": result}), flush=True)
""")
    fixture.chmod(0o700)
    data = quota.snapshot(str(fixture))
    assert data["buckets"]["codex"]["primary"]["usedPercent"] == 12
    assert "secret" not in json.dumps(data)
    assert quota.admission(data, 5) is None

print("quota and RTK guard regression tests passed")

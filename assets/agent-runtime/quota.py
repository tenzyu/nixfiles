"""Read Codex account usage without starting a model turn or recording credentials."""

import argparse
import json
import os
from pathlib import Path
import queue
import subprocess
import sys
import threading
import time

MODEL = "gpt-6.3-astra"
BUSINESS_PLANS = {"business", "team", "self_serve_business_prolite", "self_serve_business_usage_based"}


def snapshot(codex):
    """Use the documented NDJSON app-server protocol; never log raw replies."""
    with subprocess.Popen(
        [codex, "-c", 'forced_login_method="chatgpt"', "-c",
         'model_provider="openai"', "app-server"],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
        text=True, bufsize=1,
    ) as proc:
        messages = queue.Queue()

        def read():
            try:
                for line in proc.stdout:
                    try:
                        messages.put(json.loads(line))
                    except ValueError:
                        continue
            finally:
                messages.put(None)

        threading.Thread(target=read, daemon=True).start()

        def send(message):
            proc.stdin.write(json.dumps(message) + "\n")
            proc.stdin.flush()

        def request(identifier, method, params):
            send({"id": identifier, "method": method, "params": params})
            deadline = time.monotonic() + 30
            while True:
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    raise RuntimeError("app-server request timed out")
                try:
                    reply = messages.get(timeout=remaining)
                except queue.Empty:
                    raise RuntimeError("app-server request timed out") from None
                if reply is None:
                    raise RuntimeError("app-server exited")
                if not isinstance(reply, dict) or reply.get("id") != identifier:
                    continue
                if "error" in reply or "result" not in reply:
                    raise RuntimeError(f"app-server rejected {method}")
                return reply["result"]

        try:
            request(1, "initialize", {"clientInfo": {
                "name": "nixfiles_quota", "title": "nixfiles quota", "version": "1.0"
            }})
            send({"method": "initialized"})
            account = request(2, "account/read", {"refreshToken": False}).get("account")
            if not account or account.get("type") != "chatgpt":
                raise RuntimeError("ChatGPT login required; refusing API authentication")
            if account.get("planType") not in BUSINESS_PLANS:
                raise RuntimeError("Business workspace login required")
            limits = request(3, "account/rateLimits/read", {"excludeResetCreditDetails": True})
            return project_usage(account, limits)
        finally:
            proc.stdin.close()
            try:
                proc.wait(timeout=3)
            except subprocess.TimeoutExpired:
                proc.terminate()
                try:
                    proc.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait()


def project_usage(account, limits):
    """Keep only the metering fields needed for local, before/after comparisons."""
    buckets = dict(limits.get("rateLimitsByLimitId") or {})
    legacy = limits.get("rateLimits")
    if legacy:
        buckets.setdefault(legacy.get("limitId") or "codex", legacy)

    def window(value):
        if not value:
            return None
        return {key: value.get(key) for key in (
            "usedPercent", "windowDurationMins", "resetsAt")}

    return {
        "capturedAt": int(time.time()),
        "planType": account.get("planType"),
        "ordinaryUsageAllowed": limits.get("ordinaryUsageAllowed"),
        "buckets": {
            key: {
                "normalModelSlug": value.get("normalModelSlug"),
                "primary": window(value.get("primary")),
                "secondary": window(value.get("secondary")),
                "spendControlReached": value.get("spendControlReached"),
                "rateLimitReachedType": value.get("rateLimitReachedType"),
                "hasCredits": (value.get("credits") or {}).get("hasCredits"),
                "unlimitedCredits": (value.get("credits") or {}).get("unlimited"),
            } for key, value in buckets.items()
        },
    }


def admission(data, reserve):
    """Conservative admission advisory, not a backend billing guarantee."""
    if data.get("ordinaryUsageAllowed") is not True:
        return "backend has not confirmed ordinary usage"
    buckets = data["buckets"]
    relevant = {key: item for key, item in buckets.items()
                if key == "codex" or item["normalModelSlug"] == MODEL or MODEL in key}
    if "codex" not in relevant:
        return "shared Codex bucket unavailable"
    for key, item in relevant.items():
        if item["spendControlReached"] or item["rateLimitReachedType"]:
            return f"{key}: limit reached"
        if item["hasCredits"] or item["unlimitedCredits"]:
            return f"{key}: paid-credit availability present; verify spending controls"
        windows = [w for w in (item["primary"], item["secondary"]) if w is not None]
        if not windows:
            return f"{key}: usage windows unavailable"
        for w in windows:
            used = w["usedPercent"]
            if type(used) is not int or not 0 <= used <= 100:
                return f"{key}: invalid or missing usedPercent"
            if used >= 100 - reserve:
                return f"{key}: usage reserve reached ({used}%)"
    return None


def record(data):
    root = Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local/state")) / "codex-quota"
    root.mkdir(mode=0o700, parents=True, exist_ok=True)
    # Append only the redacted projection, never raw app-server messages.
    fd = os.open(root / "snapshots.jsonl",
                 os.O_WRONLY | os.O_CREAT | os.O_APPEND | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, "a") as output:
        output.write(json.dumps(data, separators=(",", ":")) + "\n")


def main(codex, argv):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["snapshot", "check"])
    parser.add_argument("--record", action="store_true")
    parser.add_argument("--reserve", type=int, default=5,
                        help="percentage points to leave unused (default 5)")
    args = parser.parse_args(argv)
    if not 0 <= args.reserve < 100:
        parser.error("--reserve must be 0..99")
    try:
        data = snapshot(codex)
        if args.record:
            record(data)
        print(json.dumps(data, indent=2))
        if args.action == "check":
            reason = admission(data, args.reserve)
            if reason:
                print(f"Admission denied: {reason}", file=sys.stderr)
                return 2
        return 0
    except (OSError, ValueError, KeyError, TypeError, RuntimeError):
        # A backend error may contain account metadata; don't echo it.
        print("Quota read failed; no model turn started. Check CLI login and availability.",
              file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1], sys.argv[2:]))

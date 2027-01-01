from http.client import HTTPConnection
import ipaddress
import json
import os
from pathlib import Path
import re
import subprocess
import time

MAX_NAR_BYTES = 4_000_000_000
STORE_PATH = re.compile(r"/nix/store/[0-9abcdfghijklmnpqrsvwxyz]{32}-[A-Za-z0-9+._?=-]+")
READ_OPTIONS = [
    "--option", "narinfo-cache-negative-ttl", "0",
    "--option", "narinfo-cache-positive-ttl", "0",
    "--option", "connect-timeout", "15",
    "--option", "download-attempts", "2",
    "--option", "require-sigs", "true",
]


def require(condition, message):
    if not condition:
        raise ValueError(message)


def run(*args, timeout=300):
    return subprocess.run(args, check=True, text=True, stdout=subprocess.PIPE,
                          timeout=timeout).stdout.strip()


def store_path(path):
    require(isinstance(path, str) and STORE_PATH.fullmatch(path)
            and not path.endswith(".drv"), f"Not an output path: {path}")
    return path


def path_info(paths, *, store=None):
    options = ["--store", store] if store else []
    result = json.loads(run("nix", "path-info", "--json", "--json-format", "1",
                            *READ_OPTIONS, *options, *paths))
    require(isinstance(result, dict) and set(paths) <= result.keys(),
            "Incomplete path-info response")
    return result


def identity(info):
    return info["narHash"], info["narSize"], frozenset(info["references"])


def verify_same(expected, actual, key):
    require(set(expected) == set(actual), "Remote closure membership differs")
    prefix = key.split(":", 1)[0] + ":"
    for path, info in expected.items():
        remote = actual[path]
        require(identity(info) == identity(remote), f"Remote identity differs: {path}")
        require(any(s.startswith(prefix) for s in remote.get("signatures", [])),
                f"Missing expected signature: {path}")


def check_context(env, commit):
    require(env.get("GITHUB_REPOSITORY") == "tenzyu/nixfiles"
            and env.get("GITHUB_REF") == "refs/heads/main"
            and env.get("GITHUB_EVENT_NAME") in {"push", "workflow_dispatch"}
            and env.get("GITHUB_SHA") == commit,
            "Private cache access requires exact trusted main run")


def load_plan():
    return json.loads(run(
        "nix", "eval", "--json", "--no-update-lock-file", "--no-write-lock-file",
        "--option", "allow-import-from-derivation", "false",
        ".#checks.x86_64-linux.cache-producer.plan", timeout=600))


def request(address, port, method, path, body=None):
    connection = HTTPConnection(address, port, timeout=10)
    try:
        connection.request(method, path, body=body,
                           headers={"Content-Type": "application/json"} if body else {})
        response = connection.getresponse()
        data = response.read(256) if response.status == 200 else b""
        return response.status, data.decode(errors="replace").strip()
    finally:
        connection.close()


def notify(address, port, host, rev):
    status, _ = request(address, port, "POST", "/main", json.dumps({"rev": rev}).encode())
    legacy = status == 400  # The previous hook accepts Content-Length: 0 only.
    if legacy:
        print(f"::warning::{host} uses the legacy main hook. Confirm the producer revision.")
        status, _ = request(address, port, "POST", "/main", b"")
    require(status == 202, f"{host} notification failed (HTTP {status}). Run just kernel notify on {host}.")

    def check_revision():
        if legacy:
            current = run("git", "ls-remote", "--exit-code", "--refs",
                          "https://github.com/tenzyu/nixfiles.git", "refs/heads/main", timeout=60).split()[0]
        else:
            status, current = request(address, port, "GET", f"/main/{rev}")
            if status == 202:
                return
            require(status == 200, f"{host} revision lookup failed (HTTP {status})")
            require(current != f"failed {rev}", f"{host} producer failed for {rev}. Check neko5-kernel.service.")
        require(current == rev, f"{host} moved past {rev} to {current}. Retry the private relay on current main.")

    return check_revision


def producer_key(key_name):
    key = os.environ.get("NEKO7_CACHE_KEY", "")
    require(re.fullmatch(re.escape(key_name) + r":[A-Za-z0-9+/]{43}=", key),
            "Set NEKO7_CACHE_KEY to the verified public key from just cache key")
    return key


def receive_outputs(paths, store, key, *, destination=None, wait_seconds=0, check_revision=None):
    deadline = time.monotonic() + wait_seconds
    while True:
        try:
            remote = path_info(paths, store=store)
            break
        except subprocess.CalledProcessError:
            if time.monotonic() >= deadline:
                raise
            if check_revision:
                check_revision()
            print(f"Awaiting {paths} on {store}", flush=True)
            time.sleep(60)
    run("nix", "store", "verify", "--store", store, "--no-contents",
        "--sigs-needed", "1", "--option", "trusted-public-keys", key,
        *READ_OPTIONS, *paths)
    total = sum(info["narSize"] for info in remote.values())
    require(total <= MAX_NAR_BYTES, f"Selected outputs exceed byte budget: {total}")
    options = ["--to", destination] if destination else []
    run("nix", "copy", "--from", store, *options, "--option", "trusted-public-keys", key,
        *READ_OPTIONS, *paths, timeout=1200)
    verify_same(path_info(paths, store=destination), remote, key)


def main():
    check_context(os.environ, run("git", "rev-parse", "HEAD"))
    plan = load_plan()
    host = plan["producer"]["host"]
    key = producer_key(plan["producer"]["keyName"])
    address = run("tailscale", "ip", "-4", host)
    require(ipaddress.ip_address(address) in ipaddress.ip_network("100.64.0.0/10"),
            f"Expected {host} tailnet IPv4 address")
    check_revision = notify(address, plan["notifyPort"], host, os.environ["GITHUB_SHA"])
    config = Path(plan["config"]).read_text().splitlines()
    for symbol in ("SCHED_ALT", "SCHED_PDS", "SCHED_PDS_SLEEP_CREDIT"):
        require(f"CONFIG_{symbol}=y" in config, f"Missing CONFIG_{symbol}=y")
    paths = [store_path(path) for path in plan["outputs"].values()]
    require(paths and len(set(paths)) == len(paths), "Expected distinct runtime outputs")
    receive_outputs(paths, f"http://{address}:{plan['cachePort']}", key,
                    wait_seconds=4 * 3600, check_revision=check_revision)


if __name__ == "__main__":
    main()

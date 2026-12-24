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


class Rejected(ValueError):
    pass


def require(condition, message):
    if not condition:
        raise Rejected(message)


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


def verify_signatures(store, key, paths):
    if paths:
        run("nix", "store", "verify", "--store", store, "--no-contents",
            "--sigs-needed", "1", "--option", "trusted-public-keys", key,
            *READ_OPTIONS, *paths)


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


def verify_kernel(kernel):
    require(kernel["isZen"] and kernel["license"] == "GPL-2.0-only",
            "Unreviewed kernel family or license")
    config = Path(kernel["config"]).read_text().splitlines()
    for symbol in ("SCHED_ALT", "SCHED_PDS", "SCHED_PDS_SLEEP_CREDIT"):
        require(f"CONFIG_{symbol}=y" in config, f"Missing CONFIG_{symbol}=y")
    roots = [store_path(kernel[name]) for name in ("out", "modules")]
    require(len(set(roots)) == 2 and all(Path(root).is_dir() for root in roots),
            "Expected distinct realised kernel and module outputs")


def selected_kernel():
    return json.loads(run(
        "nix", "eval", "--json", "--no-update-lock-file", "--no-write-lock-file",
        "--option", "allow-import-from-derivation", "false",
        ".#nixosConfigurations.neko5.config.boot.kernelPackages.kernel",
        "--apply", """k: { inherit (k) isZen; license = k.meta.license.spdxId;
                           config = k.configfile.outPath; out = k.out.outPath;
                           modules = k.modules.outPath; }""", timeout=600))


def producer_key():
    key = os.environ.get("NEKO7_CACHE_KEY", "")
    require(re.fullmatch(r"neko7-cache-1:[A-Za-z0-9+/]{43}=", key),
            "Set NEKO7_CACHE_KEY to the verified public key from just cache-key")
    return key


def receive_outputs(paths, store, key, *, destination=None):
    remote = path_info(paths, store=store)
    verify_signatures(store, key, paths)
    total = sum(info["narSize"] for info in remote.values())
    require(total <= MAX_NAR_BYTES, f"Selected outputs exceed byte budget: {total}")
    options = ["--to", destination] if destination else []
    run("nix", "copy", "--from", store, *options, "--option", "trusted-public-keys", key,
        *READ_OPTIONS, *paths, timeout=1200)
    verify_same(path_info(paths, store=destination), remote, key)


def selected_packages():
    options = ["--json", "--no-update-lock-file", "--no-write-lock-file",
               "--option", "allow-import-from-derivation", "false"]
    jay = json.loads(run("nix", "eval", *options,
                         ".#nixosConfigurations.neko5.config.local.jay.package.outPath"))
    rom = json.loads(run("nix", "eval", *options, ".#operator-rom",
                         "--apply", "r: [ r.outPath r.monitor.outPath ]"))
    return [store_path(path) for path in [jay, *rom]]


def main():
    check_context(os.environ, run("git", "rev-parse", "HEAD"))
    key = producer_key()
    address = run("tailscale", "ip", "-4", "neko7")
    require(ipaddress.ip_address(address) in ipaddress.ip_network("100.64.0.0/10"),
            "Expected neko7 tailnet IPv4 address")
    store = f"http://{address}:5000"
    kernel = selected_kernel()
    paths = [store_path(kernel[name]) for name in ("out", "modules")] + selected_packages()
    deadline = time.monotonic() + 4 * 3600
    while True:
        try:
            path_info(paths, store=store)
            break
        except subprocess.CalledProcessError:
            require(time.monotonic() < deadline, f"Timed out waiting for {paths}")
            print(f"Awaiting {paths} on neko7", flush=True)
            time.sleep(60)
    receive_outputs(paths, store, key)
    verify_kernel(kernel)


if __name__ == "__main__":
    main()

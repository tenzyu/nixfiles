"""Publish admitted runtime closures with independent, realised verification gates."""
import argparse
import base64
import binascii
import ipaddress
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import time

POLICY = Path(__file__).resolve().parents[2] / "modules/50-features/nix/_internal/shared-caches.json"
CACHE_NAME = "tenzyu"
UPSTREAM = "https://cache.nixos.org"
UPSTREAM_KEY = "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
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


def path_info(paths, *, store=None, recursive=False):
    paths = list(paths)
    if not paths:
        return {}
    options = ["--store", store] if store else []
    result = json.loads(run("nix", "path-info", "--json", "--json-format", "1",
                            *READ_OPTIONS, *options,
                            *(["--recursive"] if recursive else []), *paths))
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


def derivation_requisites(drv):
    return set(run("nix-store", "-qR", drv, timeout=300).splitlines())


def gate_passed(gate, requisites, valid):
    return gate["drv"] in requisites and valid(store_path(gate["path"]))


def select_candidate(candidate, requisites, valid):
    root = candidate["root"]
    members = candidate["members"]
    gate = candidate["gate"]
    path = store_path(root["path"])
    if not candidate["eligible"]:
        return None, "public package origin or declared license outside policy"
    if root["drv"] not in requisites:
        return None, "outside focused validation DAG"
    if not gate_passed(gate, requisites, valid):
        return None, "package verification gate not realised in focused validation DAG"
    if not valid(path):
        return None, "not realised (no build requested)"
    custom = {store_path(member["path"]) for member in members}
    require(path in custom, "Root is not an admitted custom member")
    require(gate["path"] not in custom, "Package output cannot be its own verification gate")
    gate_requisites = derivation_requisites(gate["drv"])
    require(all(member["drv"] in gate_requisites and member["drv"] in requisites
                for member in members),
            "Custom member outside package verification DAG")
    return (path, custom), None


def audit_closure(roots, custom):
    local = path_info(roots, recursive=True)
    require(custom <= local.keys(), "Admitted member missing from runtime closure")
    for path, info in local.items():
        store_path(path)
        require(set(info["references"]) <= local.keys(), f"Incomplete closure: {path}")
        require(type(info["narSize"]) is int and info["narSize"] >= 0,
                f"Invalid NAR size: {path}")
    upstream = {p: i for p, i in local.items() if p not in custom}
    # A missing upstream object is not an invitation to publish it.
    remote = path_info(sorted(upstream), store=UPSTREAM)
    verify_same(upstream, remote, UPSTREAM_KEY)
    verify_signatures(UPSTREAM, UPSTREAM_KEY, sorted(upstream))
    return local


def budget(closure, custom):
    total = sum(info["narSize"] for info in closure.values())
    require(total <= MAX_NAR_BYTES, f"Uncompressed closure exceeds budget: {total}")
    return {"objects": len(closure), "narBytes": total,
            "customObjects": len(custom),
            "customNarBytes": sum(closure[p]["narSize"] for p in custom)}


def valid(path):
    return subprocess.run(["nix-store", "--check-validity", path],
                          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                          timeout=30).returncode == 0


def cache_policy():
    return json.loads(POLICY.read_text())[CACHE_NAME]


def registry():
    return json.loads(run(
        "nix", "eval", "--json", "--no-update-lock-file", "--no-write-lock-file",
        "--option", "allow-import-from-derivation", "false", "--max-jobs", "0", "--builders", "",
        ".#checks.x86_64-linux.validation",
        "--apply", "v: { validationDrv = v.drvPath; policyGate = v.publicationPolicyGate; roots = v.publicationRoots; }",
        timeout=600))


def source_commit():
    return run("git", "rev-parse", "HEAD")


def prepare():
    started = time.monotonic()
    data = registry()
    # The aggregate may have failed on an unrelated check. The canonical DAG
    # still determines which exact gates were scheduled; valid gate outputs,
    # not the aggregate output, establish successful package verification.
    requisites = derivation_requisites(data["validationDrv"])
    require(gate_passed(data["policyGate"], requisites, valid),
            "Publication policy verification gate not realised in focused validation DAG")
    roots, custom, closure, excluded, sources = [], set(), {}, {}, {}
    for name, candidate in sorted(data["roots"].items()):
        try:
            selected, reason = select_candidate(candidate, requisites, valid)
            if selected is None:
                excluded[name] = reason
                continue
            path, members = selected
            local = audit_closure([path], members)
            for shared in local.keys() & closure.keys():
                require(identity(local[shared]) == identity(closure[shared]),
                        f"Conflicting local identity: {shared}")
            roots.append(path)
            custom.update(members)
            closure.update(local)
            sources[name] = {"output": path, "members": sorted(members),
                             "gate": candidate["gate"], **candidate["source"]}
        except (Rejected, subprocess.SubprocessError) as error:
            excluded[name] = str(error)
    metrics = budget(closure, custom)
    plan = {"commit": source_commit(), "validationDrv": data["validationDrv"],
            "policyGate": data["policyGate"],
            "roots": roots, "custom": sorted(custom), "closure": closure,
            "excluded": excluded, "metrics": metrics, "sources": sources}
    for name, reason in excluded.items():
        print(f"Not admitted: {name}: {reason}")
    print(json.dumps({"commit": plan["commit"], "roots": roots, "sources": sources, "metrics": metrics,
                      "admissionSeconds": round(time.monotonic() - started, 3)},
                     sort_keys=True))
    return plan


def write_plan(path, plan):
    # Only the final complete file becomes visible to the next step.
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as temp:
        json.dump(plan, temp, sort_keys=True)
        temp.write("\n")
        temporary = Path(temp.name)
    temporary.replace(path)


def check_context(env, commit):
    require(env.get("GITHUB_REPOSITORY") == "tenzyu/nixfiles"
            and env.get("GITHUB_REF") == "refs/heads/main"
            and env.get("GITHUB_EVENT_NAME") in {"push", "workflow_dispatch"}
            and env.get("GITHUB_SHA") == commit,
            "Publication requires exact trusted main run")


def check_plan(plan):
    require(plan["commit"] == source_commit(), "Publication plan revision differs")
    roots = plan["roots"]
    custom = set(plan["custom"])
    closure = plan["closure"]
    require(roots and set(roots) <= custom <= closure.keys(),
            "Empty or malformed publication plan")
    for path in closure:
        store_path(path)
    require(budget(closure, custom) == plan["metrics"], "Publication budget differs")
    return roots


def check_public_identity(policy):
    url = f"https://cachix.org/api/v1/cache/{CACHE_NAME}"
    remote = json.loads(run("curl", "--fail", "--silent", "--show-error", "--max-time", "15", url))
    require(remote.get("name") == CACHE_NAME and remote.get("githubUsername") == "tenzyu"
            and remote.get("isPublic") is True and remote.get("uri") == policy["url"]
            and policy["key"] in remote.get("publicSigningKeys", []),
            "Cachix account or pinned public key differs")


def kernel_roots(kernel):
    require(kernel["isZen"] and kernel["license"] == "GPL-2.0-only",
            "Unreviewed kernel family or license")
    config = Path(kernel["config"]).read_text().splitlines()
    for symbol in ("SCHED_ALT", "SCHED_PDS", "SCHED_PDS_SLEEP_CREDIT"):
        require(f"CONFIG_{symbol}=y" in config, f"Missing CONFIG_{symbol}=y")
    roots = [store_path(kernel[name]) for name in ("out", "modules")]
    require(len(set(roots)) == 2 and all(map(valid, roots)),
            "Expected distinct realised kernel and module outputs")
    return roots


def check_seed(path):
    root = Path(path)
    require(root.is_dir() and not root.is_symlink(), "Invalid kernel cache root")
    objects = size = 0
    for entry in root.rglob("*"):
        suffix = entry.relative_to(root).as_posix()
        require(not entry.is_symlink(), "Symlink in kernel cache")
        if entry.is_dir():
            require(re.fullmatch(r"[0-9a-f]{2}", suffix), "Unexpected kernel cache directory")
        else:
            require(entry.is_file(), "Unexpected kernel cache entry")
            size += entry.stat().st_size
            require(size <= 1024 ** 3, "Kernel object cache exceeds 1 GiB")
            require(re.fullmatch(r"[0-9a-f]{2}/[0-9a-f]{38}", suffix),
                    "Unexpected kernel cache file")
            try:
                with entry.open("rb") as stream:
                    prefix = stream.read(28)
                    header = (prefix[1:] if prefix.startswith(b"\xff")
                              else base64.b64decode(prefix, validate=True))
            except binascii.Error as error:
                raise Rejected("Malformed kernel cache encoding") from error
            require(header.startswith(b"\xcc\xac"), "Expected a ccache entry")
            objects += 1
    require(objects > 0, "Empty kernel cache")


def selected_kernel():
    return json.loads(run(
        "nix", "eval", "--json", "--no-update-lock-file", "--no-write-lock-file",
        "--option", "allow-import-from-derivation", "false",
        ".#nixosConfigurations.neko5.config.boot.kernelPackages.kernel",
        "--apply", """k: { inherit (k) isZen drvPath; license = k.meta.license.spdxId;
                           config = k.configfile.outPath; out = k.out.outPath;
                           modules = k.modules.outPath; seed = k.kcache.outPath; }""", timeout=600))


def producer_key():
    key = os.environ.get("NEKO7_CACHE_KEY", "")
    require(re.fullmatch(r"neko7-cache-1:[A-Za-z0-9+/]{43}=", key),
            "Set NEKO7_CACHE_KEY to the verified public key from just cache-key")
    return key


def receive_outputs(paths, store, key, *, destination=None):
    remote = path_info(paths, store=store)
    verify_signatures(store, key, paths)
    budget(remote, set(paths))
    options = ["--to", destination] if destination else []
    run("nix", "copy", "--from", store, *options, "--option", "trusted-public-keys", key,
        *READ_OPTIONS, *paths, timeout=1200)
    verify_same(path_info(paths, store=destination), remote, key)


def receive_kernel(*, seed=False):
    check_context(os.environ, source_commit())
    key = producer_key()
    kernel = selected_kernel()
    names = ("seed",) if seed else ("out", "modules")
    paths = [store_path(kernel[name]) for name in names]
    address = run("tailscale", "ip", "-4", "neko7")
    require(ipaddress.ip_address(address) in ipaddress.ip_network("100.64.0.0/10"),
            "Expected neko7 tailnet IPv4 address")
    store = f"http://{address}:5000"
    deadline = time.monotonic() + (600 if seed else 4 * 3600)
    while True:
        try:
            path_info(paths, store=store)
            break
        except subprocess.CalledProcessError:
            require(time.monotonic() < deadline, f"Timed out waiting for {paths}")
            print(f"Awaiting {kernel['drvPath']} on neko7", flush=True)
            time.sleep(60)
    receive_outputs(paths, store, key)


def prepare_kernel(*, seed=False):
    kernel = selected_kernel()
    roots = kernel_roots(kernel)
    if not seed:
        # Exercise NixOS module closure and initrd assembly before publishing.
        run("nix", "build", "--no-link", "--no-update-lock-file", "--no-write-lock-file",
            "--option", "allow-import-from-derivation", "false", "--max-jobs", "1",
            "--cores", "2", "--builders", "", ".#nixosConfigurations.neko5.config.system.build.initialRamdisk",
            timeout=1200)
    if seed:
        path = store_path(kernel["seed"])
        if not valid(path):
            print("No locally built kernel object cache")
            return {"commit": source_commit(), "roots": [], "excluded": {}}
        check_seed(path)
        roots = [path]
    closure = audit_closure(roots, set(roots))
    if seed:
        require(len(closure) == 1 and not closure[path]["references"],
                "Kernel cache must be self-contained")
    plan = {"commit": source_commit(), "kernel": kernel, "roots": roots,
            "custom": roots, "closure": closure, "excluded": {},
            "metrics": budget(closure, roots)}
    print(json.dumps({"kernel": kernel, "metrics": plan["metrics"]}))
    return plan


def publish(plan_path, client, *, kernel=False, seed=False):
    # The admission result is used in memory, not supplied by a caller as a
    # mutable plan. Only the Cachix child receives the write credential.
    token = os.environ.pop("CACHIX_AUTH_TOKEN", "")
    check_context(os.environ, source_commit())
    plan = prepare_kernel(seed=seed) if kernel or seed else prepare()
    write_plan(plan_path, plan)
    if not plan["roots"]:
        return plan
    roots = check_plan(plan)
    policy = cache_policy()
    if (kernel or seed) and verified_remote(plan, policy, allow_missing=True):
        print("Signed kernel outputs already available; skipping upload")
        return plan
    require(bool(token), "Cache write credential is not available")
    check_public_identity(policy)
    # Refuse to sign corrupted local output even when its registered metadata is valid.
    pin = ["--option", "extra-trusted-public-keys", producer_key()] if kernel or seed else []
    run("nix", "store", "verify", "--option", "require-sigs", "true", *pin, *plan["custom"])
    started = time.monotonic()
    subprocess.run([client, "push", "--omit-deriver", CACHE_NAME, *roots],
                   env={**os.environ, "CACHIX_AUTH_TOKEN": token}, check=True, timeout=600)
    print(f"Publication wall time: {time.monotonic() - started:.3f}s")
    return plan


def verified_remote(plan, policy, *, allow_missing=False):
    custom = {p: plan["closure"][p] for p in plan["custom"]}
    try:
        remote = path_info(sorted(custom), store=policy["url"])
    except subprocess.CalledProcessError:
        if allow_missing:
            return None
        raise
    verify_same(custom, remote, policy["key"])
    verify_signatures(policy["url"], policy["key"], sorted(custom))
    return remote


def verify(plan):
    roots = check_plan(plan)
    policy = cache_policy()
    remote = verified_remote(plan, policy)
    keys = f'{UPSTREAM_KEY} {policy["key"]}'
    seconds = cold_consume(plan, [UPSTREAM, policy["url"]], keys)
    print(json.dumps({"coldSeconds": round(seconds, 3),
                      "customCompressedBytes": sum(i["downloadSize"] for i in remote.values()),
                      "compiled": 0, "roots": roots}))


def cold_consume(plan, caches, keys):
    roots = plan["roots"]
    started = time.monotonic()
    with tempfile.TemporaryDirectory(prefix="nixfiles-cold-cache-") as directory:
        store = f"local?root={directory}"
        require(not any((Path(directory) / path.lstrip("/")).exists() for path in roots),
                "Cold consumer already contains an output")
        actual = run("nix", "build", "--store", store, "--max-jobs", "0",
                     "--builders", "", "--no-link", "--print-out-paths",
                     "--option", "build-users-group", "",
                     "--option", "substituters", " ".join(caches),
                     "--option", "trusted-public-keys", keys,
                     *READ_OPTIONS, *roots, timeout=600).splitlines()
        require(set(actual) == set(roots), "Cold consumer output identity differs")
        actual_info = path_info(roots, store=store, recursive=True)
        require(set(actual_info) == set(plan["closure"]), "Cold closure differs")
        for path, info in plan["closure"].items():
            require(identity(info) == identity(actual_info[path]), f"Cold identity differs: {path}")
    return time.monotonic() - started


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("receive-kernel").add_argument("--seed", action="store_true")
    for name in ("prepare", "publish", "verify"):
        command = commands.add_parser(name)
        command.add_argument("plan", type=Path)
        if name == "publish":
            command.add_argument("client")
            targets = command.add_mutually_exclusive_group()
            targets.add_argument("--kernel", action="store_true")
            targets.add_argument("--seed", action="store_true")
    args = parser.parse_args()
    if args.command == "receive-kernel":
        receive_kernel(seed=args.seed)
        return
    if args.command == "verify":
        verify(json.loads(args.plan.read_text()))
        return
    if args.command == "prepare":
        plan = prepare()
        write_plan(args.plan, plan)
    else:
        plan = publish(args.plan, args.client, kernel=args.kernel, seed=args.seed)
    if output := os.environ.get("GITHUB_OUTPUT"):
        with open(output, "a") as stream:
            print(f'count={len(plan["roots"])}', file=stream)
            print(f'excluded={len(plan["excluded"])}', file=stream)


if __name__ == "__main__":
    try:
        main()
    except (Rejected, OSError, subprocess.SubprocessError, KeyError) as error:
        raise SystemExit(f"Cache delivery rejected: {error}") from None

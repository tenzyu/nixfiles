"""Release discovery and guarded package updates. Never activate or merge."""
import argparse
import base64
import concurrent.futures
import datetime
import json
import os
from pathlib import Path
import re
import subprocess
import urllib.parse
import urllib.request

ROOT = Path(__file__).resolve().parents[2]
POLICY = json.loads((Path(__file__).with_name("package-sources.json")).read_text())
SYSTEM = "x86_64-linux"
VERSION = re.compile(r"[0-9]+(?:\.[0-9]+){1,3}")
NAME = re.compile(r"[a-z0-9][a-z0-9-]*")
DIGEST = re.compile(r"sha256:[0-9a-f]{64}")


def run(*argv):
    return subprocess.check_output(argv, cwd=ROOT, text=True).strip()


def nix_eval(path, *args, raw=False):
    return run("nix", "eval", "--no-accept-flake-config",
               "--option", "allow-import-from-derivation", "false",
               "--raw" if raw else "--json", path, *args)


def version_key(version):
    if not VERSION.fullmatch(version):
        raise ValueError(f"unsupported stable version: {version!r}")
    return tuple(int(v) for v in version.split("."))


def tag_version(tag, policy):
    prefix = policy["prefix"]
    if not isinstance(tag, str) or not tag.startswith(prefix):
        raise ValueError(f"unexpected release tag: {tag!r}")
    version = tag[len(prefix):]
    version_key(version)
    return version


def api(path):
    # Only send the read-only workflow token to the GitHub API.
    headers = {"Accept": "application/vnd.github+json",
               "X-GitHub-Api-Version": "2022-11-28",
               "User-Agent": "nixfiles-release-updater"}
    if token := os.getenv("GH_TOKEN"):
        headers["Authorization"] = f"Bearer {token}"
    req = urllib.request.Request(f"https://api.github.com/{path}", headers=headers)
    with urllib.request.urlopen(req, timeout=30) as response:
        return json.load(response)


def release_url(policy, version):
    tag = policy["prefix"] + version
    asset = policy["asset"].format(version=version)
    return f"https://github.com/{policy['repo']}/releases/download/{tag}/{asset}"


def choose(name, policy, old, release):
    """Select strictly newer stable releases with the exact declared artifact."""
    if release.get("draft") or release.get("prerelease"):
        return None
    new = tag_version(release["tag_name"], policy)
    if version_key(new) <= version_key(old):
        return None
    result = {"name": name, "old": old, "version": new}
    if policy["kind"] == "binary":
        asset = policy["asset"].format(version=new)
        matches = [a for a in release["assets"] if a["name"] == asset]
        if len(matches) != 1:
            raise ValueError(f"release {new} does not have exactly one {asset}")
        published = matches[0]
        if published.get("browser_download_url") != release_url(policy, new):
            raise ValueError("unexpected release asset URL")
        digest = published.get("digest")
        if digest:
            if not DIGEST.fullmatch(digest):
                raise ValueError("unsupported published asset digest")
            result["digest"] = digest
    return result


def branch(target):
    return f"automation/package-{target['name']}-{target['version']}"


def checked_target(target):
    name = target["name"]
    if not NAME.fullmatch(name) or name not in POLICY:
        raise ValueError("unknown package")
    if version_key(target["version"]) <= version_key(target["old"]):
        raise ValueError("not a version increase")
    if "digest" in target and not DIGEST.fullmatch(target["digest"]):
        raise ValueError("invalid digest")
    return POLICY[name]


def local_versions():
    names = list(POLICY)
    expr = (
        "p: builtins.listToAttrs (map (n: {name=n; value=p."
        + "${n}.version;}) " + ("[" + " ".join(json.dumps(n) for n in names) + "]") + ")"
    )
    return json.loads(nix_eval(f".#packages.{SYSTEM}", "--apply", expr))


def discover_one(name, old):
    policy = POLICY[name]
    release = api(f"repos/{policy['repo']}/releases/latest")
    target = choose(name, policy, old, release)
    if target and (repo := os.getenv("GITHUB_REPOSITORY")):
        owner = repo.split("/")[0]
        query = urllib.parse.urlencode({"state": "all", "head": f"{owner}:{branch(target)}",
                                        "per_page": "1"})
        if api(f"repos/{repo}/pulls?{query}"):
            return None
    return target


def nixpkgs_candidates():
    """A name match is evidence for review, not authority to replace a package."""
    names = list(POLICY)
    expr = (
        "p: builtins.listToAttrs (map (n: {name=n; value="
        "if !(builtins.hasAttr n p) then null else let r = builtins.tryEval "
        "(builtins.deepSeq {version=p.${n}.version or \"unknown\"; "
        "homepage=p.${n}.meta.homepage or \"\";} "
        "{version=p.${n}.version or \"unknown\"; homepage=p.${n}.meta.homepage or \"\";}); "
        "in if r.success then r.value else {version=\"evaluation failed\";homepage=\"\";};}) "
        + ("[" + " ".join(json.dumps(n) for n in names) + "]") + ")"
    )
    upstream = json.loads(nix_eval(
        f"tarball+https://channels.nixos.org/nixpkgs-unstable/nixexprs.tar.xz#legacyPackages.{SYSTEM}",
        "--apply", expr))
    return [{"name": name, "repo": POLICY[name]["repo"], **value}
            for name, value in upstream.items() if value is not None]


def plan(check_nixpkgs):
    versions = local_versions()
    candidates, errors = [], []
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        futures = {pool.submit(discover_one, n, v): n for n, v in versions.items()}
        for future in concurrent.futures.as_completed(futures):
            try:
                if target := future.result():
                    candidates.append(target)
            except Exception as exc:
                errors.append(f"{futures[future]}: {exc}")
    matches = []
    if check_nixpkgs:
        try:
            matches = nixpkgs_candidates()
        except Exception as exc:
            errors.append(f"nixpkgs inclusion check: {exc}")
    return {"updates": sorted(candidates, key=lambda x: x["name"]),
            "nixpkgs": matches, "errors": sorted(errors), "versions": versions}


def lock_graph(lock, root_input):
    """Compare dependency meaning, not incidental flake.lock node names."""
    nodes = lock["nodes"]
    root = lock["root"]
    def resolve(start, edge, seen=()):
        if isinstance(edge, str):
            return edge
        key = (start, tuple(edge))
        if key in seen:
            raise ValueError("cyclic follows")
        node = root
        for segment in edge:
            node = resolve(node, nodes[node]["inputs"][segment], seen + (key,))
        return node
    def visit(node, stack=()):
        if node in stack:
            return ("cycle", stack.index(node))
        data = nodes[node]
        return {"locked": data.get("locked"), "original": data.get("original"),
                "inputs": {name: visit(resolve(node, edge), stack + (node,))
                           for name, edge in data.get("inputs", {}).items()}}
    return visit(resolve(root, nodes[root]["inputs"][root_input]))


def unchanged_inputs(before, after, changed):
    old = set(before["nodes"][before["root"]]["inputs"])
    new = set(after["nodes"][after["root"]]["inputs"])
    return old == new and all(lock_graph(before, n) == lock_graph(after, n)
                              for n in old - {changed})


def allowed_paths(target):
    policy = checked_target(target)
    if policy["kind"] == "flake":
        return {"flake.nix", "flake.lock"}
    paths = {f"pkgs/{target['name']}/package.nix"}
    if policy.get("moduleInput"):
        paths |= {"flake.nix", "flake.lock"}
    return paths


def assert_diff(target):
    files = set(run("git", "diff", "--name-only", "HEAD").splitlines())
    if files != allowed_paths(target):
        raise ValueError(f"unexpected changed paths: {sorted(files)}")
    run("git", "diff", "--check", "HEAD")


def replace_hash(text, old_hash, new_hash):
    if not all(re.fullmatch(r"sha256-[A-Za-z0-9+/]{43}=", value)
               for value in (old_hash, new_hash)):
        raise ValueError("expected SHA-256 SRI hashes")
    old = f'hash = "{old_hash}";'
    if text.count(old) != 1:
        raise ValueError("expected one exact source hash")
    return text.replace(old, f'hash = "{new_hash}";')


def apply(target):
    policy = checked_target(target)
    name, old, version = (target[k] for k in ("name", "old", "version"))
    if run("git", "status", "--porcelain"):
        raise ValueError("update requires an isolated clean checkout")
    if local_versions()[name] != old:
        raise ValueError("candidate is stale")
    if policy["kind"] != "flake":
        # Native release assets have flat byte hashes; source trees may use
        # recursive hashes and specialized fetchers. Do not deliberately
        # fail a derivation merely to discover a release file's hash.
        command = ["nix", "shell", "--inputs-from", ".", "nixpkgs-unstable#nix-update",
                   "-c", "nix-update", "--flake", "--version", version,
                   "--override-filename", f"pkgs/{name}/package.nix"]
        if policy["kind"] == "binary":
            old_hash = nix_eval(f".#{name}.src.outputHash", raw=True)
            run(*command, "--no-src", name)
            actual = nix_eval(f".#{name}.src.url", raw=True)
            if actual != release_url(policy, version):
                raise ValueError(f"unexpected updated URL: {actual}")
            expected = None
            if "digest" in target:
                expected = "sha256-" + base64.b64encode(
                    bytes.fromhex(target["digest"].split(":")[1])).decode()
            prefetch = ["nix", "store", "prefetch-file", "--json", "--hash-type", "sha256"]
            if expected:
                prefetch += ["--expected-hash", expected]
            new_hash = json.loads(run(*prefetch, actual))["hash"]
            if expected and new_hash != expected:
                raise ValueError("download hash disagrees with release digest")
            package = ROOT / "pkgs" / name / "package.nix"
            package.write_text(replace_hash(package.read_text(), old_hash, new_hash))
            if nix_eval(f".#{name}.src.outputHash", raw=True) != new_hash:
                raise ValueError("evaluated source hash did not change as expected")
        else:
            # Let nix-update handle the actual source fetcher, including its
            # recursive NAR hash. Never substitute a flat release-file digest.
            run(*command, name)
    if policy["kind"] == "flake" or policy.get("moduleInput"):
        flake = ROOT / "flake.nix"
        lock = ROOT / "flake.lock"
        text = flake.read_text()
        base = f'{name}.url = "github:{policy["repo"]}/{policy["prefix"]}'
        before = json.loads(lock.read_text())
        needle = base + old + '";'
        if text.count(needle) != 1:
            raise ValueError("pinned input URL changed")
        flake.write_text(text.replace(needle, base + version + '";'))
        run("nix", "flake", "update", name, "--no-accept-flake-config")
        if not unchanged_inputs(before, json.loads(lock.read_text()), name):
            raise ValueError("unrelated lock graph changed")
    if nix_eval(f".#{name}.version", raw=True) != version:
        raise ValueError("evaluated version did not advance")
    assert_diff(target)


def validate_policy():
    local = {p.parent.name for p in (ROOT / "pkgs").glob("*/package.nix")}
    expected = {name for name, p in POLICY.items() if p["kind"] != "flake"}
    if local != expected:
        raise ValueError(f"untracked local packages: {sorted(local ^ expected)}")
    for name, policy in POLICY.items():
        if not NAME.fullmatch(name) or policy["kind"] not in {"binary", "source", "flake"}:
            raise ValueError(f"invalid policy: {name}")


def main():
    parser = argparse.ArgumentParser()
    subs = parser.add_subparsers(dest="command", required=True)
    p = subs.add_parser("plan")
    p.add_argument("--check-nixpkgs", action="store_true")
    p.add_argument("--weekly", action="store_true")
    a = subs.add_parser("apply")
    a.add_argument("target")
    v = subs.add_parser("verify-patch")
    v.add_argument("target")
    subs.add_parser("policy")
    args = parser.parse_args()
    validate_policy()
    if args.command == "plan":
        print(json.dumps(plan(args.check_nixpkgs or
                              (args.weekly and datetime.datetime.now(datetime.timezone.utc).weekday() == 0))))
    elif args.command == "apply":
        apply(json.loads(args.target))
    elif args.command == "verify-patch":
        assert_diff(json.loads(args.target))


if __name__ == "__main__":
    main()

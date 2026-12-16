"""Observe native build failures and recover only declared GitHub release files."""
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile

DRV = re.compile(r"/nix/store/[0-9a-z]{32}-[A-Za-z0-9+._?=-]+\.drv")
RELEASE = re.compile(
    r"https://github\.com/([A-Za-z0-9_-]+/[A-Za-z0-9_][A-Za-z0-9_.-]*)"
    r"/releases/download/([A-Za-z0-9_][A-Za-z0-9_.+-]*)/([A-Za-z0-9_][A-Za-z0-9_.+-]*)"
)
DENIED = "curl: (22) The requested URL returned error: 403"


def observe(lines):
    builds, denied = {}, set()
    last_failure = None
    for line in lines:
        if DENIED not in line and "Cannot build" not in line and '"action":"start"' not in line and '"action":"stop"' not in line:
            continue
        if line.startswith("@nix "):
            try:
                event = json.loads(line[5:])
            except ValueError:
                continue
            activity = event.get("id")
            fields = event.get("fields") or []
            if event.get("action") == "start" and event.get("type") == 105 and fields:
                builds[activity] = fields[0]
            elif event.get("action") == "stop":
                builds.pop(activity, None)
            elif activity in builds and DENIED in str(fields):
                denied.add(builds[activity])
            last_failure = None
            line = event.get("msg", "")
        # Nix also reports failed builders with the last log lines in one message.
        if "Cannot build" in line:
            last_failure = DRV.search(line)
        if DENIED in line and last_failure:
            denied.add(last_failure.group())
    return sorted(path for path in denied if DRV.fullmatch(path))


def release(drv):
    output = drv["outputs"].get("out", {})
    digest = output.get("hash", "")
    attrs = drv.get("structuredAttrs") or drv["env"]
    urls = attrs.get("urls", [])
    if isinstance(urls, str):
        urls = urls.split()
    if (output.get("method") != "flat" or not re.fullmatch(r"sha256-[\w+/]{43}=", digest)
            or len(urls) != 1 or len(drv["outputs"]) != 1):
        return None
    match = RELEASE.fullmatch(urls[0])
    if not match:
        return None
    return match.groups(), digest, drv["name"], drv["env"]["out"]


def read(*args):
    return subprocess.check_output(args, text=True).strip()


def fetch(spec):
    (repo, tag, asset), digest, name, expected = spec
    if subprocess.run(["nix-store", "--check-validity", expected], stderr=subprocess.DEVNULL).returncode:
        def prefetch(url):
            result = read("nix", "store", "prefetch-file", "--json", "--name", name,
                          "--expected-hash", digest, url)
            return json.loads(result)["storePath"]

        try:
            path = prefetch(f"https://github.com/{repo}/releases/download/{tag}/{asset}")
        except subprocess.CalledProcessError:
            with tempfile.TemporaryDirectory() as temp:
                file = Path(temp) / "asset"
                subprocess.run(["gh", "release", "download", tag, "--repo", "github.com/" + repo,
                                "--pattern", asset, "--output", str(file)], check=True, timeout=600)
                path = prefetch(file.as_uri())
        if path != expected:
            raise ValueError("Unexpected fixed-output path")
    return expected


def recover(root, failures):
    if not failures:
        return
    required = set(read("nix-store", "-qR", root).splitlines())
    for path in sorted(required.intersection(failures)):
        data = json.loads(read("nix", "derivation", "show", path))
        drv = data["derivations"][Path(path).name]
        spec = release(drv)
        if spec and read("nix-store", "-q", "--outputs", path) == spec[-1]:
            print(fetch(spec))


if __name__ == "__main__":
    if sys.argv[1] == "observe":
        def forward():
            for line in sys.stdin.buffer:
                sys.stderr.buffer.write(line)
                sys.stderr.buffer.flush()
                yield line.decode(errors="replace")
        Path(sys.argv[2]).write_text(json.dumps(observe(forward())))
    else:
        try:
            recover(sys.argv[2], json.loads(Path(sys.argv[3]).read_text()))
        except (OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
            sys.exit(f"Release recovery failed: {error}")

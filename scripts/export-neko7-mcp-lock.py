#!/usr/bin/env python3
"""Export the exact npx dependency graph from the admitted local runtime.
Run as neko7-mcp, not root. Writes only validated JSON to stdout."""
import json
import pathlib
import re
import sys
from urllib.parse import urlsplit

home = pathlib.Path("/var/lib/neko7-mcp")
wanted = {
    "supergateway": "4.3.1",
    "@wonderwhy-er/desktop-commander": "0.3.4",
}
matches = []
for path in sorted((home / ".npm/_npx").glob("*/package-lock.json")):
    lock = json.loads(path.read_text())
    packages = lock.get("packages", {})
    if all(packages.get("node_modules/" + name, {}).get("version") == version
           for name, version in wanted.items()):
        matches.append((path, lock))
if len(matches) != 1:
    sys.exit(f"Expected exactly one matching npx lock; found {len(matches)}")
path, lock = matches[0]
if lock.get("lockfileVersion") != 3:
    sys.exit("Expected npm lockfileVersion 3")
packages = lock["packages"]
if packages[""].get("dependencies") != wanted:
    # npx may use semver ranges for its root dependencies; the resolved
    # graph is retained, but the root requirements become exact versions.
    if set(packages[""].get("dependencies", {})) != set(wanted):
        sys.exit("Unexpected root dependencies")
    packages[""]["dependencies"] = wanted
for name, entry in packages.items():
    if not name:
        continue
    url = urlsplit(entry.get("resolved", ""))
    if (url.scheme != "https" or url.netloc != "registry.npmjs.org"
            or url.query or url.fragment or entry.get("link")
            or not re.fullmatch(r"sha(?:512|384|256|1)-[A-Za-z0-9+/]+={0,2}",
                                entry.get("integrity", ""))):
        sys.exit(f"Unapproved dependency source or integrity: {name}")
print(json.dumps(lock, indent=2, ensure_ascii=True))
print(f"Validated {len(packages)-1} registry packages from {path.parent.name}",
      file=sys.stderr)

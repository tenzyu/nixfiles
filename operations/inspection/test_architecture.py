"""Check literal dependencies and evaluated check provenance on the Git flake."""

import json
from pathlib import Path
import sys

from audit_graph import audit, layer
from feature_graph import inputs


def violations(links):
    report = audit(links)
    for group in report["cycles"]:
        yield f"Mutually dependent files: {group}"
    for source, target in report["crossLayer"]:
        if (layer(source) == "modules/features" and layer(target) in {
            "modules/hosts", "modules/checks", "modules/framework"
        }) or (layer(source) == "operations" and layer(target) == "modules/hosts"):
            yield f"Pass the evaluated input instead of reading {source} -> {target}"


def check(root, inventory):
    files = set(inventory["files"])
    links = (
        dict(source="file:" + source, relation=relation, target=kind + ":" + target)
        for source, relation, kind, target, _ in inputs(root, files, files)
    )
    errors = list(violations(links))
    for check, paths in inventory["owners"].items():
        if check not in inventory["declarations"] or not paths or not files.issuperset(paths):
            errors.append(f"Missing registration or owner for {check}: {paths}")
    for check in inventory["forwarded"]:
        if check not in inventory["owners"]:
            errors.append(f"Lost forwarded check owner: {check}")
    for check, source in inventory["packageOwners"].items():
        paths = inventory["owners"].get(check, [])
        if paths != [source]:
            errors.append(f"Wrong package test owner for {check}: expected {source}, found {paths}")
    if errors:
        raise SystemExit("\n".join(errors))


if __name__ == "__main__":
    check(Path(sys.argv[1]), json.loads(Path(sys.argv[2]).read_text()))

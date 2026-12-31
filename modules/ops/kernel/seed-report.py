"""Compare retained ccache keys. Seed samples cannot count all compiler calls."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import re
import subprocess

from seed import decode


def inspect(path):
    key = path.parent.name + path.name
    if not re.fullmatch("[0-9a-f]{40}", key) or path.is_symlink():
        raise ValueError(path)
    data = decode(path.read_bytes())
    if data.startswith(b"\xcc\xac\x01\x00"):  # ccache entry format 1, result
        return key, None
    text = subprocess.run(["ccache", "--inspect", "-"], input=data,
                          stdout=subprocess.PIPE, check=True).stdout
    keys = re.findall(rb"^    Key: ([0-9a-f]{40})$", text, re.M)
    if not keys:
        raise ValueError(f"Unsupported ccache manifest: {path}")
    return key, keys[-1].decode()


def inventory(root, workers):
    with ThreadPoolExecutor(workers) as pool:
        entries = dict(pool.map(inspect, root.glob("*/*")))
    results = {k for k, v in entries.items() if v is None}
    if not results:
        raise ValueError(f"No result entries in {root}")
    return results, {k: v for k, v in entries.items() if v is not None}


def compare(before, after):
    old, previous = before
    new, current = after
    added = new - old
    missing = added & set(previous.values())
    changed = {v for k, v in current.items() if k in previous and previous[k] != v}
    return {
        "shared_results": len(old & new),
        "new_results": len(added),
        "previous_manifest_without_result": len(missing),
        "same_manifest_different_result": len((added - missing) & changed),
        "unclassified_new_results": len(added - missing - changed),
        "current_manifest_without_result": len(set(current.values()) - new),
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("before", type=Path)
    parser.add_argument("after", type=Path)
    parser.add_argument("-j", type=int, default=4)
    args = parser.parse_args()
    print(json.dumps(compare(inventory(args.before, args.j),
                             inventory(args.after, args.j)), indent=2))

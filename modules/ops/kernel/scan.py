"""Read-only inventory of the booted kernel. No module loading or network."""
from collections import defaultdict
from datetime import datetime
from fnmatch import fnmatchcase
import json
import hashlib
import os
from pathlib import Path
import re
import tempfile

from inventory import inventory


def name(path):
    return Path(path).name.partition(".ko")[0].replace("-", "_")


def history():
    config = Path(os.getenv("XDG_CONFIG_HOME") or Path.home() / ".config")
    data = Path(os.getenv("XDG_DATA_HOME") or Path.home() / ".local/share")
    modules = set()
    for db in (config / "modprobed.db", data / "modprobed-db/modprobed.db"):
        try:
            lines = db.read_text().splitlines()
        except FileNotFoundError:
            continue
        if not lines or any(not re.fullmatch(r"[A-Za-z0-9_-]+", m) for m in lines):
            raise ValueError(f"Invalid module history: {db}")
        modules.update(map(name, lines))
    return sorted(modules)


def module_tree(release):
    for root in ("/run/booted-system/kernel-modules", "/"):
        tree = Path(root) / "public/lib/modules" / release
        if all((tree / f"modules.{ext}").is_file() for ext in ("dep", "alias", "builtin")):
            return tree
    raise SystemExit(f"No module indexes for the running kernel {release}")


def scan(tree, buses, data):
    deps, paths = defaultdict(set), {}
    for line in (tree / "modules.dep").read_text().splitlines():
        path, required = line.split(":", 1)
        paths[name(path)] = path
        deps[name(path)].update(map(name, required.split()))
    builtins = {name(p) for p in (tree / "modules.builtin").read_text().splitlines()}
    softdeps = defaultdict(set)
    soft = tree / "modules.softdep"
    if soft.is_file():
        for line in soft.read_text().splitlines():
            fields = line.partition("#")[0].split()
            if len(fields) >= 3 and fields[0] == "softdep":
                softdeps[name(fields[1])].update(x for x in fields[2:] if not x.endswith(":"))

    # Match locally. Raw aliases may include device-specific identifiers.
    rules = defaultdict(list)
    for line in (tree / "modules.alias").read_text().splitlines():
        fields = line.split()
        if len(fields) == 3 and fields[0] == "alias":
            pattern, module = fields[1:]
            prefix = pattern.partition(":")[0]
            key = prefix if ":" in pattern and prefix.isalnum() else "*"
            rules[key].append((pattern, name(module)))

    def resolve(value):
        return {m for key in {value.partition(":")[0], "*"}
                for pat, m in rules[key] if fnmatchcase(value, pat)}

    for mod, aliases in softdeps.items():
        for alias in aliases:
            deps[mod].update(resolve(alias) or {name(alias)})

    evidence = {}
    failed = 0
    for bus in sorted(buses.iterdir()):
        for device in sorted((bus / "devices").glob("*")):
            try:
                driver = device / "driver"
                module = driver / "module"
                bound = name(module.resolve(strict=True)) if module.exists() else None
                alias = device / "modalias"
                value = alias.read_text().strip() if alias.is_file() else ""
            except (OSError, UnicodeError):
                failed += 1
                continue
            if not value and not bound:
                continue
            matches = resolve(value) if value else set()
            # Keep PCI and USB product IDs, never bus addresses or serials.
            ids = re.match(r"^(?:pci:v0000([a-f0-9]{4})d0000([a-f0-9]{4})|usb:v([a-f0-9]{4})p([a-f0-9]{4}))", value, re.I)
            product = ":".join(x.lower() for x in ids.groups() if x) if ids else None
            group = (bus.name, product, bound, tuple(sorted(matches)))
            evidence[group] = evidence.get(group, 0) + 1

    observed = set(data["loaded"]) | set(data.get("history", []))
    roots = set(observed)
    devices = []
    for (bus, product, bound, matches), count in evidence.items():
        if bound:
            roots.add(bound)
            observed.add(bound)
        roots.update(matches)
        devices.append(dict(bus=bus, product=product, bound=bound, matches=matches, count=count))
    def closure(seeds):
        keep = set(seeds)
        pending = list(seeds)
        while pending:
            for dep in deps[pending.pop()] - keep:
                keep.add(dep)
                pending.append(dep)
        return keep

    used = closure(observed)
    keep = closure(roots)
    groups = defaultdict(list)
    for mod in sorted(paths.keys() - keep):
        parts = Path(paths[mod]).parent.parts
        groups["/".join(parts[1:3]) or "other"].append(mod)
    return dict(data, schema=1, shipped=len(paths), builtin_count=len(builtins),
                aliases=devices, read_errors=failed,
                dependencies={m: sorted(deps[m]) for m in sorted(keep) if deps[m]},
                observed_closure=sorted(used), alias_only_closure=sorted(keep - used),
                unknown=sorted(keep - paths.keys() - builtins),
                unobserved_by_subsystem=dict(groups))


if __name__ == "__main__":
    if os.uname().nodename.split(".")[0] != "neko5":
        raise SystemExit("Run on neko5, not the builder")
    data = inventory()
    tree = module_tree(data["kernel"])
    data["module_index_sha256"] = hashlib.sha256((tree / "modules.dep").read_bytes()).hexdigest()
    kernel = Path("/run/booted-system/kernel")
    if kernel.exists():
        data["booted_kernel"] = kernel.resolve().parent.name
    data["history"] = history()
    result = scan(tree, Path("/sys/bus"), data)
    prefix = datetime.now().strftime("neko5-scan-%Y%m%d-%H%M%S-")
    with tempfile.NamedTemporaryFile("w", dir=Path.home(), prefix=prefix, suffix=".json", delete=False) as out:
        json.dump(result, out, sort_keys=True, separators=(",", ":"))
    print(f'{result["kernel"]}: {len(result["loaded"])} loaded, {result["shipped"]} indexed, {result["read_errors"]} read errors')
    print(out.name)

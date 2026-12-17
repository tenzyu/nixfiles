"""Compare Kbuild output-tree reuse against rebuilding the identical changed config."""
import hashlib
import json
import os
import re
import resource
import subprocess
import sys
import threading
import time
from collections import Counter
from pathlib import Path


def instrument(path):
    # Match entire recipes so rustdoc and single-module targets stay distinct.
    recipes = {
        "rust": "$(build)=rust",
        "objects": "$(build)=$@ need-builtin=1 need-modorder=1 $(single-goals)",
        **{name: f"-f $(srctree)/scripts/Makefile.{name}" for name in
           ("vmlinux_a", "vmlinux_o", "modpost", "vmlinux", "modfinal")},
    }
    source = path.read_text()
    for name, command in recipes.items():
        recipe = f"\t$(Q)$(MAKE) {command}\n"
        if source.count(recipe) != (2 if name in ("modpost", "modfinal") else 1):
            raise ValueError(f"Review Kbuild recipe: {name}")
        source = source.replace(recipe, f"\t@echo KPROBE begin {name}\n"
                                + recipe + f"\t@echo KPROBE end {name}\n")
    path.write_text(source)


def change(config):
    old = b"\nCONFIG_PANIC_TIMEOUT=0\n"
    if config.count(old) != 1:
        raise ValueError("Expected CONFIG_PANIC_TIMEOUT=0")
    return config.replace(old, b"\nCONFIG_PANIC_TIMEOUT=1\n")


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def artifacts(root):
    # modules.order selects live modules, excluding stale files left in O=.
    modules = [Path(name).with_suffix(".ko") for name in
               (root / "modules.order").read_text().splitlines()]
    if not modules or len(modules) != len(set(modules)):
        raise ValueError("Invalid module list")
    paths = ["arch/x86/boot/bzImage", "System.map", "modules.order",
             "Module.symvers", "kernel/panic.o", "kernel/configs.o", *modules]
    return {str(name): digest(root / name) for name in paths}


def compare(left, right):
    different = sorted(k for k in left.keys() | right.keys() if left.get(k) != right.get(k))
    if different:
        raise ValueError(f"Outputs differ ({len(different)}): {different[:10]}")


def sample(group, stop, profile):
    # Linux /proc stat fields 3 and 5. Count tasks observed, not elapsed CPU.
    while not stop.wait(0.1):
        running = 0
        for entry in Path("/proc").iterdir():
            if not entry.name.isdecimal():
                continue
            try:
                name, fields = (entry / "stat").read_text(errors="replace").rsplit(")", 1)
            except (OSError, ValueError):
                continue
            stat = fields.split()
            if stat[2] != str(group):
                continue
            # rustc's leader often sleeps while its worker threads run.
            states = [stat[0]]
            if int(stat[17]) > 1:
                try:
                    states = [(task / "stat").read_bytes().rsplit(b")", 1)[1].split()[0].decode()
                              for task in (entry / "task").iterdir()]
                except OSError:
                    pass
            for state in states:
                if state in ("R", "D"):
                    profile[state][name.partition("(")[2]] += 1
                    running += state == "R"
        profile["runnable_histogram"][running] += 1


def stats(ccache):
    pairs = subprocess.check_output([ccache, "--print-stats"], text=True)
    return {k: int(v) for k, v in map(str.split, pairs.splitlines()) if k in {
        "direct_cache_hit", "preprocessed_cache_hit", "cache_miss",
        "remote_storage_hit", "remote_storage_error"}}


def measure(label, command, ccache):
    print(f"Kbuild {label}", file=sys.stderr, flush=True)
    counts, reasons, milestones, objects = Counter(), Counter(), [], []
    starts, spans, triggers = {}, {}, Counter()
    before = stats(ccache)
    profile = {key: Counter() for key in ("R", "D", "runnable_histogram")}
    stop = threading.Event()
    usage = resource.getrusage(resource.RUSAGE_CHILDREN)
    start = time.monotonic()
    with subprocess.Popen(command, stdout=subprocess.PIPE, text=True, errors="replace",
                          start_new_session=True) as proc:
        if label == "fresh_a":
            sampler = threading.Thread(target=sample, args=(proc.pid, stop, profile), daemon=True)
            sampler.start()
        for line in proc.stdout:
            if line.startswith("KPROBE "):
                _, edge, name = line.split()
                now = time.monotonic() - start
                if edge == "begin":
                    starts[name] = now
                else:
                    begin = starts.pop(name)
                    spans.setdefault(name, []).append([begin, now])
                continue
            match = re.match(r"^\s+([A-Z][A-Z0-9_]+)\s+(?:(?:\[M\]|PL|L|P)\s+)?(\S+)", line)
            if not match:
                continue
            action, target = match.groups()
            counts[action] += 1
            if " - due to" in line:
                reason = line.split(" - due to", 1)[1].strip()
                if label == "incremental_b" and reason.startswith(":"):
                    triggers.update("/".join(Path(item).parts[-3:]) for item in reason[1:].split())
                reasons["newer prerequisite" if reason.startswith(":") else reason] += 1
            if action == "CC" and label in ("noop_a", "incremental_b"):
                objects.append(target)
            if target.endswith(".ko"):
                continue
            if action in ("RUSTC", "BINDGEN", "MODPOST", "KSYMS", "BTF", "SORTTAB", "SYSMAP", "ZSTD",
                          "GZIP", "XZ", "LZ4", "BUILD") or (
                    action == "LD" and "vmlinux" in target):
                milestones.append([round(time.monotonic() - start, 3), action, target])
        status = proc.wait()
    elapsed = time.monotonic() - start
    after = resource.getrusage(resource.RUSAGE_CHILDREN)
    stop.set()
    if status:
        raise subprocess.CalledProcessError(status, command)
    delta = {k: v - before[k] for k, v in stats(ccache).items()}
    if starts or not {"rust", "objects"} <= spans.keys():
        raise ValueError(f"Incomplete Kbuild markers: {spans}")
    if delta["remote_storage_error"] or (not counts and label != "noop_a"):
        raise ValueError("Remote errors or missing Kbuild diagnostics")
    cpu = after.ru_utime - usage.ru_utime + after.ru_stime - usage.ru_stime
    result = {"seconds": elapsed, "cpu_seconds": cpu, "mean_cores": cpu / elapsed,
              "spans": spans, "ccache": delta, "actions": counts, "reasons": reasons, "events": milestones}
    if label == "fresh_a":
        sampler.join()
        if not delta["remote_storage_hit"]:
            raise ValueError(f"Missing warm seed evidence: {delta}")
        result["samples"] = profile
    if objects:
        result["cc_targets"] = sorted(objects)[:32]
    if triggers:
        result["newer_inputs"] = triggers.most_common(20)
    return result


def main(ccache, reference, *args):
    if os.environ.get("LC_CTYPE", "") != os.environ["KBUILD_PARENT_CTYPE"]:
        raise ValueError("Python changed LC_CTYPE before Kbuild, invalidating ccache keys")
    split = args.index("--build")
    configure = ["make", *args[:split]]
    build = ["make", "V=2", *args[split + 1:]]
    root = Path(os.environ["buildRoot"])
    config = root / ".config"
    a = config.read_bytes()
    b = change(a)
    report = {"reference": reference, "cores": int(os.environ["NIX_BUILD_CORES"]),
              "change": "CONFIG_PANIC_TIMEOUT=0 -> 1", "load": os.getloadavg()}

    def run(label, expected):
        report[label] = measure(label, build, ccache)
        if config.read_bytes() != expected:
            raise ValueError(f"{label}: unexpected normalized config")
        return artifacts(root)

    baseline = run("fresh_a", a)
    compare(baseline, run("noop_a", a))
    for label in ("incremental_b", "fresh_b"):
        if label == "fresh_b":
            # Keep absolute paths identical. Never follow or write the input symlink.
            root.rename(root.with_name("retained-b"))
            root.mkdir()
        os.environ["CCACHE_DIR"] = str(root.parent / ("ccache-" + label))
        config.unlink(missing_ok=True)
        config.write_bytes(b)
        setup = {}
        for target in ("olddefconfig", "include/config/kernel.release"):
            start = time.monotonic()
            subprocess.run([*configure, target], stdout=sys.stderr, check=True)
            setup[target] = time.monotonic() - start
        current = run(label, b)
        report[label]["config_seconds"] = sum(setup.values())
        report[label]["config_steps"] = setup
        if label == "incremental_b":
            for name in ("kernel/panic.o", "kernel/configs.o", "arch/x86/boot/bzImage"):
                if baseline[name] == current[name]:
                    raise ValueError(f"Expected changed output: {name}")
            incremental = current
        else:
            compare(incremental, current)
    report["modules_checked"] = sum(k.endswith(".ko") for k in current)
    report["bzImage_sha256"] = current["arch/x86/boot/bzImage"]
    print(json.dumps(report, indent=2, sort_keys=True))


if __name__ == "__main__":
    if sys.argv[1:] == ["--instrument"]:
        instrument(Path("Makefile"))
    else:
        main(*sys.argv[1:])

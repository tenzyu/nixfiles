"""Transport ccache's flat file backend without Nix store references."""
import base64
import hashlib
import json
import os
from pathlib import Path
import re
import sys
import tempfile
import time


WIRE_LIMIT = 1 << 30


# Nix scans for bare 32-character store hashes even in compressed data.
# Break every 31-byte run, including runs already followed by a NUL.
RUN = rb"[0-9abcdfghijklmnpqrsvwxyz]{31}"
BINARY = b"\xff"


def encode(data):
    return BINARY + re.sub(RUN, rb"\g<0>" + b"\0", data)


def decode(data):
    if data.startswith(BINARY):
        return re.sub(b"(" + RUN + b")\0", rb"\1", data[1:])
    return base64.b64decode(data.replace(b"\n", b""), validate=True)


def transfer(source, destination, pack, limit=WIRE_LIMIT):
    # Newest entries first. Bound the actual wire representation, including
    # encoding overhead, rather than trimming the private compiler cache.
    entries = sorted(source.glob("*/*"), key=lambda p: p.stat().st_mtime_ns, reverse=True)
    size = count = 0
    for path in entries:
        name = path.relative_to(source).as_posix()
        if not re.fullmatch(r"[a-f0-9]{2}/[a-f0-9]{38}", name) or path.is_symlink():
            raise ValueError(name)
        # Imported entries start at epoch. ccache touches hits and writes misses.
        if pack and path.stat().st_mtime_ns == 0:
            continue
        data = path.read_bytes()
        if pack:
            data = encode(data)
            if size + len(data) > limit:
                continue
        else:
            data = decode(data)
        target = destination / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
        if not pack:
            os.utime(target, ns=(0, 0))
        size += len(data)
        count += 1
    if not count:
        raise ValueError("empty kernel cache")
    print(f"kernel cache: entries={count}/{len(entries)} bytes={size}")
    return count


def inherit(source, destination):
    # Commit a complete import or start cold. Never reuse a partial decode.
    if source.is_dir():
        try:
            with tempfile.TemporaryDirectory(dir=destination.parent) as tmp:
                staged = Path(tmp) / "objects"
                transfer(source, staged, False)
                staged.rename(destination)
                return
        except (OSError, ValueError) as error:
            print(f"Skipping kernel seed: {error}", file=sys.stderr)
    destination.mkdir()
    print("kernel cache: cold start")


def local_entries(root):
    # ccache 4.14 uses the same 160-bit key with variable directory depth.
    for path in root.rglob("*"):
        parts = path.relative_to(root).parts
        key = "".join(parts)
        if (all(len(p) == 1 for p in parts[:-1])
                and re.fullmatch("[0-9a-f]{40}", key) and path.is_file()
                and not path.is_symlink()):
            yield key[:2] + "/" + key[2:], path


def digest(data):
    return hashlib.sha256(data).hexdigest()


def atomic(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as tmp:
        tmp.write(data)
        os.fchmod(tmp.fileno(), 0o444)
    os.replace(tmp.name, path)


def index(root):
    try:
        records = json.loads((root / "index").read_text())
        if isinstance(records, dict):
            return {key: pair for key, pair in records.items()
                    if isinstance(pair, list) and len(pair) == 2}
        return {}
    except (OSError, ValueError):
        return {}


def promote(wire, root, budget=2 << 30):
    # Called only by the producer after signed NAR verification. Keep files
    # independently replaceable so concurrent readers see whole entries.
    start = time.monotonic()
    with tempfile.TemporaryDirectory(dir=root.parent) as tmp:
        staged = Path(tmp)
        known = index(root)
        incoming = stage(wire, root / "raw", known, staged)
        decoded = 0
        for name in incoming:
            target = root / "raw" / name
            if (staged / name).exists():
                target.parent.mkdir(parents=True, exist_ok=True)
                os.replace(staged / name, target)
                decoded += 1
            os.utime(target)
    used = retain(root, known | incoming, budget)
    print(f"promote decoded={decoded}/{len(incoming)} retained={used} seconds={time.monotonic()-start:.3f}")


def stage(wire, raw, known, staged):
    if wire.is_symlink() or not wire.is_dir():
        raise ValueError("invalid seed root")
    incoming = {}
    size = 0
    for path in wire.rglob("*"):
        name = path.relative_to(wire).as_posix()
        if path.is_symlink():
            raise ValueError(name)
        if path.is_dir() and re.fullmatch("[a-f0-9]{2}", name):
            continue
        if not path.is_file() or not re.fullmatch("[a-f0-9]{2}/[a-f0-9]{38}", name):
            raise ValueError(name)
        size += path.stat().st_size
        if size > WIRE_LIMIT:
            raise ValueError("oversize seed")
        encoded = path.read_bytes()
        checksum = digest(encoded)
        target = raw / name
        if (name in known and known[name][0] == checksum and target.is_file()
                and digest(target.read_bytes()) == known[name][1]):
            incoming[name] = known[name]
        else:
            data = decode(encoded)
            if not data.startswith(b"\xcc\xac"):
                raise ValueError(name)
            atomic(staged / name, data)
            incoming[name] = [checksum, digest(data)]
    if not incoming:
        raise ValueError("empty seed")
    return incoming


def retain(root, known, budget):
    raw = root / "raw"
    retained = {}
    used = 0
    for path in sorted(raw.glob("*/*"), key=lambda p: p.stat().st_mtime_ns, reverse=True):
        name = path.relative_to(raw).as_posix()
        length = path.stat().st_size
        if used + length > budget or name not in known:
            path.unlink()
        else:
            retained[name] = known[name]
            used += length
    atomic(root / "index", json.dumps(retained).encode())
    return used


def export(local, destination, shared, wire, limit=WIRE_LIMIT):
    start = time.monotonic()
    known = index(shared)
    size = eligible = reused = count = 0
    # The shared backend already holds previous hits. Spend the wire budget
    # on absent keys first, then refresh recent hits for standalone consumers.
    entries = sorted(local_entries(local),
                     key=lambda e: (e[0] in known, -e[1].stat().st_mtime_ns, e[0]))
    new = 0
    for name, path in entries:
        length = path.stat().st_size
        eligible += length
        if size + length + len(BINARY) > limit:
            continue
        data = path.read_bytes()
        encoded = None
        if name in known and digest(data) == known[name][1]:
            try:
                previous = (wire / name).read_bytes()
                if previous.startswith(BINARY) and digest(previous) == known[name][0]:
                    encoded = previous
                    reused += 1
            except OSError:
                pass
        if encoded is None:
            encoded = encode(data)
        if size + len(encoded) <= limit:
            new += name not in known
            target = destination / name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(encoded)
            size += len(encoded)
            count += 1
    if not count:
        raise ValueError("empty local cache")
    print(f"export entries={count}/{len(entries)} eligible_raw={eligible} bytes={size} "
          f"new_keys={new} reused={reused} seconds={time.monotonic()-start:.3f}")


if __name__ == "__main__":
    mode, src, dst, *extra = sys.argv[1:]
    if mode == "promote":
        promote(Path(src), Path(dst))
    elif mode == "export":
        export(Path(src), Path(dst), *map(Path, extra))
    elif mode == "inherit":
        inherit(Path(src), Path(dst))
    elif mode in ("pack", "unpack"):
        transfer(Path(src), Path(dst), mode == "pack")
    else:
        raise SystemExit("unknown seed operation")

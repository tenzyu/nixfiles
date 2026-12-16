"""Transport ccache's flat file backend without Nix store references."""
import base64
from pathlib import Path
import re
import sys


def transfer(source, destination, pack, limit=1 << 30):
    # Newest entries first. Bound the actual wire representation, including
    # encoding overhead, rather than trimming the private compiler cache.
    entries = sorted(source.glob("*/*"), key=lambda p: p.stat().st_mtime_ns, reverse=True)
    size = count = 0
    for path in entries:
        name = path.relative_to(source).as_posix()
        if not re.fullmatch(r"[a-f0-9]{2}/[a-f0-9]{38}", name) or path.is_symlink():
            raise ValueError(name)
        data = path.read_bytes()
        if pack:
            # Nix scans for bare 32-byte hashes, including inside binary objects.
            data = re.sub(rb".{28}", rb"\g<0>\n", base64.b64encode(data))
            if size + len(data) > limit:
                continue
        else:
            data = base64.b64decode(data.replace(b"\n", b""), validate=True)
        target = destination / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
        size += len(data)
        count += 1
    if not count:
        raise ValueError("empty kernel cache")
    print(f"kernel cache: entries={count}/{len(entries)} bytes={size}")
    return count


if __name__ == "__main__":
    mode, src, dst = sys.argv[1:]
    if mode not in ("pack", "unpack"):
        raise SystemExit("expected pack or unpack")
    transfer(Path(src), Path(dst), mode == "pack")

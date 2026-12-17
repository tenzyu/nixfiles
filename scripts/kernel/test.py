import base64
import io
from pathlib import Path
import tempfile
import unittest
from unittest.mock import call, patch

from inventory import missing_modules, read_snapshot
from latency import hold
from seed import decode, encode, export, inherit, promote, transfer


class KernelTests(unittest.TestCase):
    def test_seed_roundtrip_breaks_store_references_and_caps_encoded_bytes(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            entry = Path("ab") / ("c" * 38)
            raw = root / "raw"
            (raw / "ab").mkdir(parents=True)
            payload = b"/nix/store/" + b"1" * 32 + b"-linux-dev\x00"
            (raw / entry).write_bytes(payload)
            (raw / "ab" / ("d" * 38)).write_bytes(b"x" * 128)
            wire = root / "wire"
            self.assertEqual(transfer(raw, wire, True, limit=100), 1)
            self.assertNotIn(b"1" * 32, (wire / entry).read_bytes())
            transfer(wire, root / "decoded", False)
            self.assertEqual((root / "decoded" / entry).read_bytes(), payload)
            with self.assertRaises(ValueError):
                transfer(raw, root / "empty", True, limit=1)

    def test_binary_seed_breaks_reference_runs_and_reads_signed_base64(self):
        for n in (0, 30, 31, 32, 62, 63, 128, 4096):
            data = b"\xcc\xac" + b"a" * n + b"\x00" * 3 + bytes(range(256))
            wire = encode(data)
            self.assertNotRegex(wire, rb"[0-9abcdfghijklmnpqrsvwxyz]{32}")
            self.assertEqual(decode(wire), data)
            self.assertEqual(decode(base64.encodebytes(data)), data)

    def test_generation_keeps_only_hits_and_new_objects(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            old = root / "old"
            (old / "ab").mkdir(parents=True)
            hit, stale, miss = [Path("ab") / (c * 38) for c in "abc"]
            for entry in (hit, stale):
                (old / entry).write_bytes(b"previous")
            transfer(old, root / "wire", True)
            current = root / "current"
            inherit(root / "wire", current)
            (current / hit).touch()
            (current / miss).write_bytes(b"new")
            transfer(current, root / "next", True)
            inherit(root / "next", root / "restored")
            self.assertEqual((root / "restored" / hit).read_bytes(), b"previous")
            self.assertEqual((root / "restored" / miss).read_bytes(), b"new")
            self.assertFalse((root / "restored" / stale).exists())
            (root / "wire" / hit).write_bytes(b"!!!")
            for source in ("wire", "missing"):
                empty = root / ("cold-" + source)
                inherit(root / source, empty)
                self.assertEqual(list(empty.iterdir()), [])

    def test_wire_budget_prefers_missing_keys_over_newer_shared_hits(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            local, shared = root / "local", root / "shared"
            before, after = root / "before", root / "after"
            old, new = [Path("ab") / (c * 38) for c in "ab"]
            (before / "ab").mkdir(parents=True)
            payload = bytes.fromhex("ccac00")
            (before / old).write_bytes(encode(payload))
            promote(before, shared)
            for entry in (new, old):
                key = "".join(entry.parts)
                path = local / key[0] / key[1:]
                path.parent.mkdir(exist_ok=True, parents=True)
                path.write_bytes(payload)
            export(local, after, shared, before, limit=len(encode(payload)))
            self.assertEqual((after / new).read_bytes(), encode(payload))
            self.assertFalse((after / old).exists())
            promote(after, shared)
            for entry in (old, new):
                self.assertEqual((shared / "raw" / entry).read_bytes(), payload)

    def test_only_complete_seeds_refresh_the_bounded_backend(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            wire, shared = root / "wire", root / "shared"
            (wire / "ab").mkdir(parents=True)
            a, b = [Path("ab") / (c * 38) for c in "ab"]
            payload = bytes.fromhex("ccac00")
            (wire / a).write_bytes(encode(payload))
            promote(wire, shared)
            raw = shared / "raw"
            inode = (raw / a).stat().st_ino
            promote(wire, shared)
            self.assertEqual((raw / a).stat().st_ino, inode)
            self.assertFalse((raw / a).stat().st_mode & 0o222)
            (wire / a).write_bytes(encode(payload + b"x"))
            (wire / b).write_bytes(b"!!!")
            with self.assertRaises(ValueError):
                promote(wire, shared)
            self.assertEqual((raw / a).read_bytes(), payload)
            (wire / a).unlink()
            (wire / b).write_bytes(encode(payload))
            with patch("seed.atomic", side_effect=PermissionError):
                with self.assertRaises(PermissionError):
                    promote(wire, shared)
            self.assertFalse((raw / b).exists())
            promote(wire, shared, budget=len(payload))
            self.assertFalse((raw / a).exists())
            self.assertTrue((raw / b).exists())

    def test_inventory_union_includes_builtins_and_compressed_drivers(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "kernel").mkdir()
            (root / "kernel/kvm-intel.ko.xz").touch()
            (root / "modules.builtin").write_text("kernel/fs/ext4/ext4.ko\n")
            (root / "kernel/i915.ko.zst").touch()
            manifest = root / "neko5.modules"
            manifest.write_text("kvm_intel\next4\nwacom\ni915\n")
            observed = root / "resume.json"
            observed.write_text('{"loaded": ["uvcvideo"]}')
            snapshots = [read_snapshot(manifest), read_snapshot(observed)]
            self.assertEqual(missing_modules(root, snapshots), ["uvcvideo", "wacom"])

    def test_interrupt_restores_original_qos_owner(self):
        with patch("latency.platform.node", return_value="neko5"), \
             patch("latency.subprocess.run") as run, \
             patch("builtins.open", return_value=io.BytesIO(bytes(8))) as device, \
             patch("latency.signal.pause", side_effect=KeyboardInterrupt):
            with self.assertRaises(KeyboardInterrupt):
                hold(20)
            service = "neko5-cpu-latency.service"
            self.assertEqual(run.call_args_list, [
                call(["systemctl", "is-active", "--quiet", service], check=True),
                call(["systemctl", "stop", service], check=True),
                call(["systemctl", "start", service], check=True),
            ])
            self.assertTrue(device.return_value.closed)


if __name__ == "__main__":
    unittest.main()

import io
from pathlib import Path
import tempfile
import unittest
from unittest.mock import call, patch

from inventory import missing_modules, read_snapshot
from latency import hold
from seed import inherit, transfer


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
            self.assertLess(max(map(len, (wire / entry).read_bytes().splitlines())), 32)
            transfer(wire, root / "decoded", False)
            self.assertEqual((root / "decoded" / entry).read_bytes(), payload)
            with self.assertRaises(ValueError):
                transfer(raw, root / "empty", True, limit=1)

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

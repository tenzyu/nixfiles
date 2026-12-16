import io
from pathlib import Path
import tempfile
import unittest
from unittest.mock import call, patch

from inventory import missing_modules
from latency import hold
from seed import transfer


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

    def test_inventory_union_includes_builtins_and_compressed_drivers(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "kernel").mkdir()
            (root / "kernel/kvm-intel.ko.xz").touch()
            (root / "modules.builtin").write_text("kernel/fs/ext4/ext4.ko\n")
            snapshots = [{"loaded": ["kvm_intel", "ext4", "wacom"]}, {"loaded": ["uvcvideo"]}]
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

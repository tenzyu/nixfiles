import io
from pathlib import Path
import tempfile
import unittest
from unittest.mock import call, patch

from inventory import missing_modules
from latency import hold


class KernelTests(unittest.TestCase):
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

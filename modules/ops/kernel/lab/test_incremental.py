from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

from incremental import artifacts, change, compare, main, measure


class IncrementalTests(unittest.TestCase):
    @patch.dict("os.environ", KBUILD_PARENT_CTYPE="", LC_CTYPE="C.UTF-8")
    def test_incremental_rejects_locale_drift_before_build(self):
        with self.assertRaisesRegex(ValueError, "LC_CTYPE"):
            main("ccache", "reference", "--build")

    def test_incremental_requires_exact_input(self):
        config = b"CONFIG_TEST=y\nCONFIG_PANIC_TIMEOUT=0\n"
        self.assertEqual(change(config), b"CONFIG_TEST=y\nCONFIG_PANIC_TIMEOUT=1\n")
        for invalid in (b"", config + config, change(config)):
            with self.assertRaises(ValueError):
                change(invalid)

    @patch("incremental.stats", return_value={"remote_storage_error": 0})
    def test_incremental_markers_and_dependencies(self, _stats):
        messages = """KPROBE begin rust
  RUSTC L rust/kernel.o - due to: rust/bindings.o
KPROBE end rust
KPROBE begin objects
  CC [M]  mm/memfd.o - due to: include/config/PANIC_TIMEOUT
KPROBE end objects"""

        def replay(log):
            return measure("incremental_b", [sys.executable, "-c", f"print({log!r})"], "unused")

        result = replay(messages)
        self.assertEqual(result["cc_targets"], ["mm/memfd.o"])
        self.assertEqual(result["events"][0][1:], ["RUSTC", "rust/kernel.o"])
        self.assertIn(("include/config/PANIC_TIMEOUT", 1), result["newer_inputs"])
        with self.assertRaisesRegex(ValueError, "Incomplete"):
            replay(messages.split("KPROBE end objects")[0])

    def test_incremental_checks_live_modules_and_image(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "modules.order").write_text("drivers/test.o\n")
            for name in ("drivers/test.ko", "System.map", "Module.symvers", "kernel/panic.o",
                         "kernel/configs.o", "arch/x86/boot/bzImage"):
                path = root / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(b"initial")
            expected = artifacts(root)
            (root / "drivers/stale.ko").touch()
            compare(expected, artifacts(root))
            (root / "drivers/test.ko").write_bytes(b"changed")
            with self.assertRaisesRegex(ValueError, "drivers/test.ko"):
                compare(expected, artifacts(root))
            (root / "modules.order").write_text("")
            with self.assertRaises(ValueError):
                artifacts(root)


if __name__ == "__main__":
    unittest.main()

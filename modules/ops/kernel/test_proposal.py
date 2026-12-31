import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import proposal
from scan import history, scan


class ProposalTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.manifest = self.root / "keep.modules"
        self.manifest.write_text("old\n")
        self.report = self.root / "scan.json"
        self.data = dict(schema=1, read_errors=0, loaded=["driver"], history=["rare"],
                         module_index_sha256="a" * 64, booted_kernel="expected",
                         aliases=[], unknown=[], observed_closure=["driver", "dep", "rare"],
                         alias_only_closure=["candidate"], pci=[],
                         usb=[dict(ids=["1", "2"], drivers=["driver"])])

    def invoke(self, *args):
        self.report.write_text(json.dumps(self.data))
        with patch.object(proposal, "MANIFEST", self.manifest), patch(
                "sys.argv", ["proposal", *args, str(self.report)]):
            return proposal.main()

    def test_union_preserves_history_without_promoting_alias(self):
        self.invoke("plan")
        self.assertEqual(self.manifest.read_text(), "old\n")
        self.invoke("merge")
        self.invoke("merge")
        self.assertEqual(self.manifest.read_text(), "dep\ndriver\nold\nrare\n")

    def test_reject_incomplete_and_unresolved(self):
        for fields in [dict(read_errors=1), dict(unknown=["rare"]), dict(history=["../bad"])]:
            with patch.dict(self.data, fields), self.assertRaises(ValueError):
                self.invoke("merge")
        self.assertEqual(self.manifest.read_text(), "old\n")

    def test_history_locations_and_corruption(self):
        with patch.dict("os.environ", XDG_CONFIG_HOME=str(self.root), XDG_DATA_HOME=str(self.root)):
            self.assertEqual(history(), [])
            (self.root / "modprobed.db").write_text("old-driver\n")
            db = self.root / "modprobed-db/modprobed.db"
            db.parent.mkdir()
            db.write_text("other\nold_driver\n")
            self.assertEqual(history(), ["old_driver", "other"])
            for bad in ["", "../oops", "good\nbad name"]:
                db.write_text(bad)
                with self.assertRaises(ValueError):
                    history()

    @patch.object(proposal, "target", return_value=dict(kernel="expected", probes=[]))
    def test_history_loss_blocks_merge_and_verify(self, target):
        old = self.root / "old.json"
        old.write_text(json.dumps(self.data))
        del self.data["history"]
        self.assertEqual(self.invoke("verify", str(old)), 1)
        with self.assertRaises(ValueError):
            self.invoke("merge", str(old))
        self.assertEqual(self.manifest.read_text(), "old\n")

    @patch.object(proposal.socket, "socket")
    def test_missing_cmac_blocks_verification(self, socket):
        old = self.root / "old.json"
        old.write_text(json.dumps(self.data))
        bind = socket.return_value.__enter__.return_value.bind
        bind.side_effect = OSError("algorithm unavailable")
        with patch.object(proposal, "target", return_value=dict(
                kernel="expected", probes=[["hash", "cmac(aes)"]])), self.assertRaises(OSError):
            self.invoke("verify", str(old))
        bind.assert_called_once_with(("hash", "cmac(aes)"))

    @patch.object(proposal, "target")
    def test_wrong_kernel_and_lost_binding(self, target):
        old = self.root / "old.json"
        old.write_text(json.dumps(self.data))
        for expected, code in [("expected", 0), ("other", 1)]:
            target.return_value = dict(kernel=expected, probes=[])
            self.assertEqual(self.invoke("verify", str(old)), code)
        target.return_value = dict(kernel="expected", probes=[])
        self.data["usb"] = []
        self.assertEqual(self.invoke("verify", str(old)), 1)

    def test_alias_is_separate_from_hard_and_soft_dependencies(self):
        dev = self.root / "bus/usb/devices/x"
        dev.mkdir(parents=True)
        (dev / "modalias").write_text("usb:v1234p5678")
        for ext, text in dict(dep="driver.ko: dep.ko\ndep.ko:\ncandidate.ko:\n",
                              builtin="soft.ko\n", softdep="softdep driver pre: soft\n",
                              alias="alias usb:v1234* candidate\n").items():
            (self.root / ("modules." + ext)).write_text(text)
        data = scan(self.root, self.root / "bus", {"loaded": ["driver"]})
        self.assertEqual(data["observed_closure"], ["dep", "driver", "soft"])
        self.assertEqual(data["alias_only_closure"], ["candidate"])


if __name__ == "__main__":
    unittest.main()

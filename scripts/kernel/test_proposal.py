import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import proposal
from scan import scan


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

    def test_wrong_kernel_and_lost_binding(self):
        old = self.root / "old.json"
        old.write_text(json.dumps(self.data))
        for expected, code in [("expected", 0), ("other", 1)]:
            self.assertEqual(self.invoke("verify", "--expected", expected, str(old)), code)
        self.data["usb"] = []
        self.assertEqual(self.invoke("verify", "--expected", "expected", str(old)), 1)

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

"""Exercise the same inventory and parser as the repository architecture gate."""

from pathlib import Path
import sys
import tempfile
import unittest

from audit_graph import audit
from layers import Layers
from test_architecture import check


class LayerPolicy(unittest.TestCase):
    def verify(self, sources):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for path, text in sources.items():
                file = root / path
                file.parent.mkdir(parents=True, exist_ok=True)
                file.write_text(text)
            check(root, list(sources), policy)

    def test_rejects_even_disconnected_files(self):
        with self.assertRaisesRegex(SystemExit, "Unmapped Nix file"):
            self.verify({"modules/unclassified/stub.nix": "{}"})

    def test_host_and_impure_access(self):
        for path, expr, error in [
            ("public/lib/a.nix", "self.nixosConfigurations.neko5", "L0 -> L4"),
            ("modules/framework/a.nix", "self.nixosConfigurations", "L1 -> L4"),
            ("modules/features/a.nix", 'self.nixosConfigurations."${host}"', "L2 -> L4"),
            ("modules/ops/new/a.nix", "self.nixosConfigurations.neko7", "L3 -> L4"),
            ("modules/checks/a.nix", 'builtins.getFlake "."', "unreviewed builtins.getFlake"),
            ("modules/ops/kernel/lab/new.nix", "{ inherit (builtins) getFlake; }", "unreviewed"),
        ]:
            with self.subTest(path=path), self.assertRaisesRegex(SystemExit, error):
                self.verify({path: expr})

    def test_feature_and_module_edges(self):
        for expr in ["osConfig.local.features.peer.enable", "self.modules.nixos.peer",
                     "{ inherit (self.modules.user) peer; }"]:
            with self.subTest(expr=expr), self.assertRaisesRegex(SystemExit, "Layer inversion"):
                self.verify({
                    "modules/framework/a.nix": expr,
                    "modules/features/b.nix": "{ flake.modules.nixos.peer = {}; flake.modules.user.peer = {}; }",
                })

    def test_reviewed_contracts(self):
        self.verify({
            "flake.nix": "{}",
            "modules/default.nix": "{}",
            "modules/features/a.nix": '# self.nixosConfigurations\n"builtins.getFlake"',
            "modules/checks/a.nix": "self.nixosConfigurations.neko5",
            "modules/workloads/t3-runtime.nix": "self.nixosConfigurations.${hostName}",
            "modules/ops/kernel/lab/_cost.nix": 'builtins.getFlake "."',
        })

    def test_report_distinguishes_layers_from_packages(self):
        links = [dict(source="file:public/pkgs/a.nix", relation="references", target="file:public/lib/b.nix"),
                 dict(source="file:modules/checks/a.nix", relation="imports_from", target="file:public/lib/b.nix")]
        self.assertEqual(audit(links, Layers(policy))["crossLayer"],
                         [("modules/checks/a.nix", "public/lib/b.nix")])


if __name__ == "__main__":
    policy = Path(sys.argv.pop(1))
    unittest.main()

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
                     "{ inherit (self.modules.user) peer; }",
                     'helpers.subfeatureEnabled "peer" "app" config']:
            with self.subTest(expr=expr), self.assertRaisesRegex(SystemExit, "Layer inversion"):
                self.verify({
                    "modules/framework/a.nix": expr,
                    "modules/features/b.nix": "{ flake.modules.nixos.peer = {}; flake.modules.user.peer = {}; }",
                })

    def test_ast_module_args_and_formals(self):
        for provider in [
            "{ _module.args.customArg = 1; }",
            "{ _module.args = { customArg = 1; }; }",
            "{ _module.args = { inherit customArg; }; }",
            "{ _module.args = { inherit (x) customArg; }; }",
            "{ _module = { args.customArg = 1; }; }",
            "{ _module = { args = { customArg = 1; }; }; }",
        ]:
            with self.subTest(provider=provider), self.assertRaisesRegex(SystemExit, "Layer inversion"):
                self.verify({
                    "modules/framework/a.nix": "args @ { /* comment */ customArg ? { nested = 1; }, ... }: customArg",
                    "modules/features/b.nix": provider,
                })

        # Comments and string literals must not trigger false module_arg or featureEnabled edges.
        self.verify({
            "modules/framework/a.nix": '# { customArg }: helpers.featureEnabled "peer" config.local.features\n"customArg"',
            "modules/features/b.nix": "{ _module.args.customArg = 1; flake.modules.nixos.peer = {}; }",
        })

    def test_nl01_raw_peer_feature_ref(self):
        for expr in [
            "{ flake.modules.user.alpha = {config, ...}: config.local.features.beta.enable; }",
            "{ flake.modules.user.alpha = {osConfig, ...}: osConfig.local.features.beta.enable; }",
            "{ flake.modules.user.alpha = {config, ...}: config.local.features.beta.enable or false; }",
            "{ flake.modules.user.alpha = {config, ...}: let inherit (config.local.features.beta) enable; in enable; }",
        ]:
            with self.subTest(expr=expr), self.assertRaisesRegex(SystemExit, "NL-01"):
                self.verify({
                    "modules/features/alpha.nix": expr,
                    "modules/features/beta.nix": "{ flake.modules.user.beta = {}; }",
                })

        # Self-guards, private helpers of the same feature, helpers.featureEnabled, bindings,
        # dynamic feature keys, hosts (L4), and checks (L5) are permitted.
        self.verify({
            "modules/features/alpha/default.nix": "{ flake.modules.nixos.alpha = {config, ...}: { imports = [./_part.nix]; enable = config.local.features.alpha.enable; }; }",
            "modules/features/alpha/_part.nix": "{config, helpers, ...}: { self = config.local.features.alpha.enable; peer = helpers.featureEnabled \"beta\" config.local.features; dyn = config.local.features.\"game-${x}\".enable; local.features.beta.enable = true; }",
            "modules/features/beta.nix": "{ flake.modules.nixos.beta = {}; }",
            "modules/hosts/neko5/configuration.nix": "{config, ...}: config.local.features.beta.enable",
            "modules/checks/a.nix": "{config, ...}: config.local.features.beta.enable",
        })

        # A private helper still cannot read a peer feature's raw .enable.
        with self.assertRaisesRegex(SystemExit, "NL-01"):
            self.verify({
                "modules/features/alpha/default.nix": "{ flake.modules.nixos.alpha = { imports = [./_part.nix]; }; }",
                "modules/features/alpha/_part.nix": "{config, ...}: config.local.features.beta.enable",
                "modules/features/beta.nix": "{ flake.modules.nixos.beta = {}; }",
            })

    def test_nl02_loose_nix_option_types(self):
        for expr in [
            "{ options.x = lib.mkOption { type = lib.types.anything; }; }",
            "{ options.x = lib.mkOption { type = types.attrs; }; }",
            "{ options.x = lib.mkOption { type = lib.types.nullOr lib.types.raw; }; }",
            "{ options.x = lib.mkOption { type = lib.types.unspecified; }; }",
            "{ options.x = with lib.types; lib.mkOption { type = attrs; }; }",
            "{ inherit (lib.types) raw; }",
        ]:
            with self.subTest(expr=expr), self.assertRaisesRegex(SystemExit, "NL-02"):
                self.verify({"modules/features/new.nix": expr})

        # Constrained types, shadowed variables, comments/strings, and ratcheted files within limit pass.
        self.verify({
            "modules/features/new.nix": (
                '# lib.types.anything\n"types.raw"\n'
                "{ options.x = lib.mkOption { type = lib.types.attrsOf lib.types.str; }; "
                "f = with lib.types; attrs: attrs; }"
            ),
            "modules/framework/flake-parts.nix": "{ options.x = lib.mkOption { type = lib.types.listOf lib.types.attrs; }; }",
        })

        # Exceeding a ratcheted file's limit fails.
        with self.assertRaisesRegex(SystemExit, "NL-02"):
            self.verify({
                "modules/framework/flake-parts.nix": (
                    "{ a = lib.types.attrs; b = lib.types.raw; }"
                ),
            })

    def test_nl03_forbid_unreviewed_mkforce(self):
        for path, expr in [
            ("modules/features/new.nix", "{ a = lib.mkForce true; }"),
            ("modules/features/new.nix", "{ a = mkForce true; }"),
            ("modules/framework/new.nix", "{ a = lib.mkOverride 50 true; }"),
            ("modules/ops/new/default.nix", "{ a = mkOverride 50 true; }"),
            ("modules/workloads/new.nix", "{ a = lib.mkForce false; }"),
        ]:
            with self.subTest(path=path, expr=expr), self.assertRaisesRegex(SystemExit, "NL-03"):
                self.verify({path: expr})

        # Hosts (L4), checks (L5), comments/strings, and ratcheted files within limit pass.
        self.verify({
            "modules/features/new.nix": '# lib.mkForce true\n"mkOverride 50"\n{}',
            "modules/features/nh.nix": "{ env = lib.mkForce {}; }",
            "modules/hosts/neko5/configuration.nix": "{ a = lib.mkForce true; }",
            "modules/checks/a.nix": "{ a = lib.mkForce true; }",
        })

        # Exceeding a ratcheted file's limit fails.
        with self.assertRaisesRegex(SystemExit, "NL-03"):
            self.verify({
                "modules/features/nh.nix": "{ a = lib.mkForce {}; b = lib.mkForce {}; }",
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

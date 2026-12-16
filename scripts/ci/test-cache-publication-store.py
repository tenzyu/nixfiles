"""Exercise the real Nix cache protocol without a production credential or upload.

Requires the selected operator-rom output to be realised already. Run on neko7
outside a Nix derivation; independent local stores use temporary directories.
"""
import argparse
import importlib.util
import json
from pathlib import Path
import subprocess
import tempfile
import time
from unittest.mock import patch

spec = importlib.util.spec_from_file_location(
    "publication", Path(__file__).with_name("cache-publication.py"))
pub = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pub)


def keypair(name, secret):
    secret.write_text(pub.run("nix", "key", "generate-secret", "--key-name", name) + "\n")
    secret.chmod(0o600)
    return subprocess.check_output(["nix", "key", "convert-secret-to-public"],
                                   input=secret.read_bytes()).decode().strip()


def expect_failure(action, reason):
    try:
        action()
    except subprocess.CalledProcessError:
        print(f"PASS: {reason}", flush=True)
    else:
        raise AssertionError(f"Unexpected success: {reason}")


def partial_scenarios():
    return json.loads(pub.run(
        "nix", "eval", "--impure", "--json", "--expr",
        'let f = builtins.getFlake (toString ./.); in '
        'import ./scripts/ci/test-cache-publication-gates.nix '
        '{pkgs = f.inputs.nixpkgs.legacyPackages.x86_64-linux;}'))


def verify_partial_case(name, case):
    data = case["registry"]
    assert not pub.valid(case["validation"]["path"]), name
    # Both package outputs are realised, regardless of which check failed.
    assert all(pub.valid(c["root"]["path"]) for c in data["roots"].values()), name
    with patch.object(pub, "registry", return_value=data):
        if case["expected"] is None:
            assert not pub.valid(data["policyGate"]["path"]), name
            try:
                pub.prepare()
            except pub.Rejected as error:
                assert "Publication policy verification gate" in str(error), error
                print(f"PASS: {name} blocks all publication", flush=True)
            else:
                raise AssertionError("Failed policy admitted publication")
        else:
            plan = pub.prepare()
            assert sorted(plan["sources"]) == sorted(case["expected"]), plan
            assert sorted(plan["excluded"]) == sorted(set(data["roots"]) - set(case["expected"]))
            assert all(pub.valid(c["gate"]["path"]) == (n in case["expected"])
                       for n, c in data["roots"].items()), name
            print(f"PASS: {name}: admitted {case['expected']}; aggregate failed", flush=True)


def test_partial_validation():
    # Drive genuine Nix failures, then run the production admission logic
    # against the exact fixture identities. No token or remote cache is used.
    scenarios = partial_scenarios()
    for name in ("unrelated", "failedPackage", "failedPolicy"):
        case = scenarios[name]
        build = subprocess.run(
            ["nix", "build", "--keep-going", "--no-link", "--builders", "",
             "--option", "allow-import-from-derivation", "false",
             case["validation"]["drv"] + "^out"], timeout=300)
        assert build.returncode != 0, name
        verify_partial_case(name, case)


def test_signed_protocol():
    roots = json.loads(pub.run("nix", "eval", "--json",
                               ".#checks.x86_64-linux.validation.publicationRoots"))
    candidate = roots["operator-rom"]
    root = candidate["root"]["path"]
    custom = sorted(member["path"] for member in candidate["members"])
    assert pub.valid(root), "Use an already-realised operator-rom output"
    closure = pub.path_info([root], recursive=True)
    plan = {"roots": [root], "custom": custom, "closure": closure}
    with tempfile.TemporaryDirectory(prefix="nixfiles-cache-fixture-") as directory:
        work = Path(directory)
        cache = work / "cache"
        cache.mkdir()
        secret = work / "secret"
        key = keypair("nixfiles-fixture-1", secret)
        wrong = keypair("wrong-fixture-1", work / "wrong-secret")
        uri = f"file://{cache}"
        export = [ "nix", "copy", "--to", f"{uri}?secret-key={secret}", root ]
        started = time.monotonic()
        pub.run(*export)
        print(f"Export seconds: {time.monotonic() - started:.3f}", flush=True)
        signed = pub.path_info(custom, store=uri)
        pub.verify_same({p: closure[p] for p in custom}, signed, key)
        pub.verify_signatures(uri, key, custom)
        with tempfile.TemporaryDirectory() as local:
            destination = f"local?root={local}"
            expect_failure(lambda: pub.receive_outputs(custom, uri, wrong, destination=destination),
                           "wrong producer key rejected")
            pub.receive_outputs(custom, uri, key, destination=destination)
            print("PASS: signed producer import to empty store", flush=True)
        snapshot = {p.relative_to(cache): p.stat().st_size for p in cache.rglob("*") if p.is_file()}
        pub.run(*export)
        assert snapshot == {p.relative_to(cache): p.stat().st_size for p in cache.rglob("*") if p.is_file()}
        print("PASS: repeat copy is idempotent", flush=True)
        print(f"Compressed custom bytes: {sum(i['downloadSize'] for i in signed.values())}", flush=True)
        print(f"Cold consumption seconds: {pub.cold_consume(plan, [uri], key):.3f}", flush=True)
        expect_failure(lambda: pub.cold_consume(plan, [uri], wrong), "wrong key rejected")
        dependency = next(p for p in custom if p != root)
        metadata = cache / (Path(dependency).name.split("-", 1)[0] + ".narinfo")
        nar = cache / next(line.removeprefix("URL: ") for line in metadata.read_text().splitlines()
                           if line.startswith("URL: "))
        with nar.open("r+b") as stream:
            first = stream.read(1)
            stream.seek(0)
            stream.write(bytes([first[0] ^ 255]))
        expect_failure(lambda: pub.cold_consume(plan, [uri], key), "corrupt NAR rejected")
        metadata.unlink()
        expect_failure(lambda: pub.cold_consume(plan, [uri], key), "missing runtime dependency rejected")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", nargs="?", default="protocol",
                        choices=["protocol", "partial-gates", "verify-partial-gates"])
    mode = parser.parse_args().mode
    if mode == "partial-gates":
        test_partial_validation()
    elif mode == "verify-partial-gates":
        for name, case in partial_scenarios().items():
            verify_partial_case(name, case)
    else:
        test_signed_protocol()


if __name__ == "__main__":
    main()

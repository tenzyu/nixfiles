"""Exercise the real Nix cache protocol without a production credential or upload.

Requires the selected operator-rom output to be realised already. Run on neko7
outside a Nix derivation; independent local stores use temporary directories.
"""
import importlib.util
import json
from pathlib import Path
import subprocess
import tempfile
import time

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


def main():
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


if __name__ == "__main__":
    main()

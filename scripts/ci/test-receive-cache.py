from pathlib import Path
import subprocess
import tempfile

import receive_cache as cache_client


def keypair(name, secret):
    secret.write_text(cache_client.run("nix", "key", "generate-secret", "--key-name", name) + "\n")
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


def test_signed_protocol():
    _, root, monitor = cache_client.selected_packages()
    custom = [root, monitor]
    assert Path(root).is_dir(), "Build operator-rom first"
    with tempfile.TemporaryDirectory(prefix="nixfiles-cache-fixture-") as directory:
        work = Path(directory)
        cache = work / "cache"
        cache.mkdir()
        secret = work / "secret"
        key = keypair("nixfiles-fixture-1", secret)
        wrong = keypair("wrong-fixture-1", work / "wrong-secret")
        uri = f"file://{cache}"
        cache_client.run("nix", "copy", "--to", f"{uri}?secret-key={secret}", root)
        closure = cache_client.path_info(custom)
        signed = cache_client.path_info(custom, store=uri)
        cache_client.verify_same({p: closure[p] for p in custom}, signed, key)
        cache_client.verify_signatures(uri, key, custom)
        with tempfile.TemporaryDirectory() as local:
            destination = f"local?root={local}"
            expect_failure(lambda: cache_client.receive_outputs(custom, uri, wrong, destination=destination),
                           "wrong producer key rejected")
            cache_client.receive_outputs(custom, uri, key, destination=destination)
            print("PASS: signed producer import to empty store", flush=True)

        def cold_copy():
            with tempfile.TemporaryDirectory() as local:
                cache_client.receive_outputs(custom, uri, key, destination=f"local?root={local}")

        metadata = cache / (Path(monitor).name.split("-", 1)[0] + ".narinfo")
        nar = cache / next(line.removeprefix("URL: ") for line in metadata.read_text().splitlines()
                           if line.startswith("URL: "))
        with nar.open("r+b") as stream:
            first = stream.read(1)
            stream.seek(0)
            stream.write(bytes([first[0] ^ 255]))
        expect_failure(cold_copy, "corrupt NAR rejected")
        metadata.unlink()
        expect_failure(cold_copy, "missing runtime dependency rejected")


if __name__ == "__main__":
    test_signed_protocol()

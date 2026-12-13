import json
import sys

from progress import NativeProgress


def event(progress, action, aid, typ=None, fields=None):
    return progress.ingest("@nix " + json.dumps(dict(action=action, id=aid, type=typ, fields=fields)))


def test():
    p = NativeProgress()
    assert p.ingest("warning: diagnostic") == "warning: diagnostic"
    assert p.ingest("@nix invalid") == "@nix invalid"
    assert p.ingest('@nix {"action":"msg","level":1,"msg":"warning: native"}') == "warning: native"
    plan = {"action": "msg", "msg": "these 2 paths will be fetched:\n  /nix/store/a\n  /nix/store/b"}
    assert p.ingest("@nix " + json.dumps(plan)) == "these 2 paths will be fetched:"
    event(p, "start", 1, 105, ["/nix/store/" + "a" * 32 + "-fixture.drv"])
    assert p.view("remote") == ("Building fixture", "Total not reported", None)
    event(p, "stop", 1)
    assert p.view("remote") == ("", "", None)
    event(p, "start", 2, 104)
    event(p, "result", 2, 105, [3, 4, 1, 0])
    assert p.view("remote")[1:] == ("3/4 builds completed · 1 running", 0.75)
    event(p, "result", 2, 105, [3, 4, -1, 0])
    assert p.view("remote")[2] == 0.75
    event(p, "start", 3, 104)
    assert p.view("remote")[2] is None
    event(p, "stop", 3)
    assert p.view("remote")[2] == 0.75
    event(p, "stop", 2)
    assert p.view("remote")[2] is None
    event(p, "start", 4, 103)
    event(p, "result", 4, 105, [1, 2, 0, 1])
    assert p.view("import")[1:] == ("1/2 paths completed · 0 running · 1 failed", 0.5)
    print("Native progress decoding tests passed")


def replay(path):
    p = NativeProgress()
    peak = 0
    samples = set()
    with open(path) as log:
        for line in log:
            p.ingest(line.rstrip("\n"))
            _, count, ratio = p.view("import")
            peak = max(peak, sum(v[0] == 100 for v in p.activities.values()))
            if ratio is not None:
                assert 0 <= ratio <= 1
                samples.add(count)
    assert peak > 1
    print(f"Native replay: peak {peak} concurrent copy activities")
    print("Native aggregate samples:", sorted(samples)[:5] or "not reported; no percentage rendered")


if __name__ == "__main__":
    test()
    if len(sys.argv) == 2:
        replay(sys.argv[1])

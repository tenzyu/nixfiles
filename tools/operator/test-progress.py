import io
import json
import os
import sys

from progress import NativeProgress, View


def event(progress, action, aid, typ=None, fields=None):
    return progress.ingest("@nix " + json.dumps(dict(action=action, id=aid, type=typ, fields=fields)))


def test():
    p = NativeProgress()
    assert p.ingest("warning: diagnostic") == "warning: diagnostic"
    assert p.ingest("@nix invalid") == "@nix invalid"
    assert p.ingest('@nix {"action":"msg","level":1,"msg":"warning: native"}') == "warning: native"
    plan = {"action": "msg", "msg": "these 2 paths will be fetched:\n  /nix/store/a\n  /nix/store/b"}
    assert p.ingest("@nix " + json.dumps(plan)) is None
    assert p.notice == "these 2 paths will be fetched"
    p = NativeProgress()
    fetch = "iets: input 'nixpkgs' is not in the store (/nix/store/" + "a" * 32 + "-source), fetching it"
    assert p.ingest(fetch) is None
    assert p.ingest("@nix " + json.dumps({"action": "msg", "msg": fetch})) is None
    assert p.inputs == {"nixpkgs"}
    assert p.notice == "Fetching locked inputs (1 requested): nixpkgs"
    assert p.ingest("trace: LazyVim/LazyVim: Using source (v16.0.3)") is None
    assert p.ingest("trace: arbitrary diagnostic") == "trace: arbitrary diagnostic"
    assert p.ingest("error: fetch failed") == "error: fetch failed"
    assert fetch in p.routine
    event(p, "start", 8, 101, ["http://neko7:5000/nar/very-long-hash.nar?hash=abcdef"])
    assert p.view("evaluation")[0] == "Fetching from neko7:5000 · 1 inputs requested"
    p = NativeProgress()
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


def test_renderer():
    stream = io.StringIO()
    view = View(stream, "switch")
    view.size = lambda: os.terminal_size((100, 30))
    view.live = True
    view.draw(["phase", "static", "0s"], None)
    stream.seek(0)
    stream.truncate()
    view.draw(["phase", "static", "0s"], None)
    assert stream.getvalue() == "", "unchanged frame must produce no output"
    view.draw(["phase", "static", "1s"], None)
    delta = stream.getvalue()
    assert "static" not in delta and "phase" not in delta
    assert "\x1b[J" not in delta and "1s" in delta, delta
    assert delta.count("\x1b[?2026h") == delta.count("\x1b[?2026l") == 1
    stream.seek(0)
    stream.truncate()
    view.draw(["phase", "new", "static", "1s"], None)
    assert "\x1b[J" not in stream.getvalue()
    stream.seek(0)
    stream.truncate()
    view.draw(["phase", "static", "1s"], None)
    assert stream.getvalue().index("phase") < stream.getvalue().index("\x1b[J")
    stream.seek(0)
    stream.truncate()
    view.size = lambda: os.terminal_size((80, 30))
    view.draw(["phase", "static", "2s"], None)
    assert "\x1b[3A" not in stream.getvalue()
    print("Stable terminal frame tests passed")


def test_phase_contract():
    view = View(io.StringIO(), "switch")
    def reject(verb, key, detail="fixture"):
        try:
            view.event(verb, key, detail)
        except ValueError:
            return
        raise AssertionError(f"Accepted invalid {verb} {key}")
    reject("start", "local")
    reject("init", "local")
    view.event("init", "evaluation,remote,import,root,activation", "fixture")
    reject("init", "local,activation")
    reject("start", "activation")
    reject("skip", "evaluation")
    view.event("start", "evaluation", "evaluate")
    reject("done", "remote")
    view.event("done", "evaluation", "registered")
    view.event("start", "remote", "build")
    view.event("pause", "remote", "authenticate")
    reject("start", "import")
    reject("pause", "remote")
    view.event("resume", "remote", "authorised")
    view.event("done", "remote", "built")
    reject("start", "remote")
    view.event("start", "import", "import")
    view.event("pause", "import", "reauthenticate")
    view.event("resume", "import", "authorised")
    view.event("done", "import", "imported")
    reject("skip", "root")
    view.event("start", "root", "publish")
    view.event("done", "root", "verified")
    view.event("start", "activation", "activate")
    view.event("done", "activation", "done")
    assert all(p.state == "done" for p in view.phases.values())
    # A small terminal is a presentation condition, not a permanent state.
    view.live = True
    view.size = lambda: os.terminal_size((30, 8))
    view.paint(force=True)
    assert not view.frame
    view.size = lambda: os.terminal_size((100, 30))
    view.paint(force=True)
    assert view.frame
    print("Ordered phase, authentication and resize contracts passed")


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
    test_renderer()
    test_phase_contract()
    if len(sys.argv) == 2:
        replay(sys.argv[1])

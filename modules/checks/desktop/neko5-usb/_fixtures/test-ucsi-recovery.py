import importlib.util
from pathlib import Path
import sys

spec = importlib.util.spec_from_file_location("ucsi", sys.argv[1])
ucsi = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ucsi)


class FakeKernel:
    def __init__(self, states, ready=False):
        self.states = iter(states)
        self.initial_ready = ready
        self.rebinds = 0
        self.cursors = []

    def ready(self):
        return self.initial_ready

    def wait(self, cursor):
        self.cursors.append(cursor)
        return next(self.states)

    def rebind(self):
        self.rebinds += 1


cases = [
    (True, [], 0, 0, []),
    (False, [("ready", None)], 0, 0, [None]),
    (False, [("unknown", None)], 1, 0, [None]),
    (False, [("other", "a")], 1, 0, [None]),
    (False, [("busy", "a"), ("ready", None)], 0, 1, [None, "a"]),
    (False, [("busy", "a"), ("busy", "b"), ("ready", None)], 0, 2, [None, "a", "b"]),
    (False, [("busy", "a"), ("busy", "b"), ("busy", "c")], 1, 2, [None, "a", "b"]),
    (False, [("busy", "a"), ("other", "b")], 1, 1, [None, "a"]),
    (False, [("busy", "a"), ("unknown", None)], 1, 1, [None, "a"]),
]
for ready, states, code, count, cursors in cases:
    kernel = FakeKernel(states, ready)
    assert ucsi.recover(kernel) == code
    assert kernel.rebinds == count
    assert kernel.cursors == cursors
print("UCSI recovery state-machine fixtures passed")

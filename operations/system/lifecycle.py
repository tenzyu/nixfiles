"""Ordered events shared by the terminal and switch profiles."""


class Lifecycle:
    def __init__(self, action):
        self.action = action
        self.plan = ()
        self.index = 0
        self._state = None

    @property
    def current(self):
        return self.plan[self.index] if self._state is not None else None

    @property
    def paused(self):
        return self._state == "paused"

    @property
    def complete(self):
        return bool(self.plan) and self.index == len(self.plan)

    def accept(self, verb, key):
        if verb == "init":
            if self.plan or key not in ("local", "remote"):
                raise ValueError("invalid or duplicate operator route")
            self.plan = ("local",) if key == "local" else ("evaluation", "remote", "import", "root")
            if self.action in ("switch", "boot"):
                self.plan += ("activation",)
            return

        if self.index >= len(self.plan) or key != self.plan[self.index]:
            raise ValueError("out-of-order operator phase")
        optional = key in ("remote", "import")
        match self._state, verb:
            case (None, "start") | ("paused", "resume"):
                self._state = "running"
            case "running", "pause" if optional:
                self._state = "paused"
            case ("running", "done") | (None, "skip") if verb == "done" or optional:
                self._state = None
                self.index += 1
            case _:
                raise ValueError(f"invalid operator transition: {verb} {key}")

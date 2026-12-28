"""Ordered events shared by the terminal and switch profiles."""


class Lifecycle:
    def __init__(self, action):
        self.action = action
        self.plan = ()
        self.index = 0
        self.current = None
        self.paused = False

    @property
    def complete(self):
        return bool(self.plan) and self.index == len(self.plan)

    def accept(self, verb, key):
        if verb == "init":
            plan = tuple(key.split(","))
            suffix = ("activation",) if self.action in ("switch", "boot") else ()
            if self.plan or plan not in (("local",) + suffix, ("evaluation", "remote", "import", "root") + suffix):
                raise ValueError("invalid or duplicate operator phase plan")
            self.plan = plan
            return

        if self.index >= len(self.plan) or key != self.plan[self.index]:
            raise ValueError("out-of-order operator phase")
        optional = key in ("remote", "import")
        if self.current is None:
            if verb == "start":
                self.current = key
                return
            if verb == "skip" and optional:
                self.index += 1
                return
        elif self.paused:
            if verb == "resume":
                self.paused = False
                return
        elif verb == "pause" and optional:
            self.paused = True
            return
        elif verb == "done":
            self.current = None
            self.index += 1
            return
        raise ValueError(f"invalid operator transition: {verb} {key}")

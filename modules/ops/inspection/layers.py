"""Shared package and layer resolution for the architecture gate and graph report."""

from pathlib import Path
import re
import tomllib


def glob_to_regex(pattern: str) -> re.Pattern[str]:
    pat = pattern.strip().removeprefix("./").rstrip("/")
    out = ["^"]
    i = 0
    while i < len(pat):
        if pat[i : i + 3] == "/**" and i + 3 == len(pat):
            out.append("(?:/.*)?")
            i += 3
        elif pat[i : i + 3] == "**/":
            out.append("(?:.*/)?")
            i += 3
        elif pat[i : i + 2] == "**":
            out.append(".*")
            i += 2
        elif pat[i] == "*":
            out.append("([^/]+)")
            i += 1
        elif pat[i] == "?":
            out.append("([^/])")
            i += 1
        else:
            out.append(re.escape(pat[i]))
            i += 1
    out.append("$")
    return re.compile("".join(out))


class Layers:
    def __init__(self, path: Path):
        data = tomllib.loads(path.read_text(encoding="utf-8"))
        opts = data["options"]
        self.ignore = [glob_to_regex(p) for p in opts.get("ignore", [])]
        self.drop_unmapped = opts.get("drop_unmapped", False)
        self.ratchet = data.get("ratchet", {})
        self.references = data.get("nix_references", {})
        self.lint = data.get("nix_lint", {})
        self.rules = []
        for layer in data["layers"]:
            for rule in layer["rules"]:
                patterns = rule["match"]
                for pattern in [patterns] if isinstance(patterns, str) else patterns:
                    self.rules.append((glob_to_regex(pattern), rule["package"], layer["id"]))

    def resolve(self, path: str):
        if any(rx.match(path) for rx in self.ignore):
            return None
        for rx, template, layer in self.rules:
            if match := rx.match(path):
                return (re.sub(
                    r"\{(\d+)\}", lambda g: match.group(int(g[1])), template
                ), layer)
        if path.endswith(".nix") and not self.drop_unmapped:
            raise ValueError(f"Unmapped Nix file in layers.toml: {path}")
        return None

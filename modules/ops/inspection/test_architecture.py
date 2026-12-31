"""Enforce declarative layers.toml invariants on literal Nix inputs and implicit _module.args/feature edges."""

from collections import defaultdict
import json
from pathlib import Path
import re
import sys
import tomllib

from audit_graph import audit
from feature_graph import inputs


BUILTIN_ARGS = frozenset({
    "lib", "pkgs", "config", "inputs", "self", "system", "options", "modulesPath",
    "flake", "perSystem", "withSystem", "getSystem", "flake-parts-lib", "final",
    "prev", "osConfig", "hmConfig", "specialArgs", "extraSpecialArgs", "pkgs-stable",
    "pkgsStable", "class", "name", "args",
})
DOT_ARG_DEF_RE = re.compile(r"\b_module\.args\.([A-Za-z_][A-Za-z0-9_-]*)\s*=")
BLOCK_ARG_DEF_RE = re.compile(r"\b_module\.args\s*=\s*\{")
ATTR_KEY_RE = re.compile(r"^\s*([A-Za-z_][A-Za-z0-9_-]*)\s*=")
FEATURE_DEF_RE = re.compile(
    r"^\s*(?:flake\.modules\.[A-Za-z0-9_-]+\.([A-Za-z0-9_-]+)|options\.local\.features\.([A-Za-z0-9_-]+))\s*="
)
FEATURE_REF_RE = re.compile(
    r"""(?:\bconfig\.local\.features\.([A-Za-z0-9_-]+)\b|\bfeatureEnabled\s+"([A-Za-z0-9_-]+)")"""
)


def glob_to_regex(pattern: str) -> re.Pattern[str]:
    pat = pattern.strip().lstrip("./").rstrip("/")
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


def load_layers(path: Path):
    data = tomllib.loads(path.read_text(encoding="utf-8"))
    opts = data.get("options") or {}
    ratchet = data.get("ratchet") or {}
    ignores = [glob_to_regex(p) for p in (opts.get("ignore") or [])]
    rules = []
    for entry in data.get("layers") or []:
        lid = int(entry["id"])
        for rule in entry.get("rules") or []:
            tmpl = str(rule.get("package") or rule.get("name"))
            matches = rule.get("match")
            if isinstance(matches, str):
                matches = [matches]
            for pat in matches:
                rules.append((glob_to_regex(str(pat)), tmpl, lid))
    max_inv = int(ratchet.get("max_inversions", 0))
    max_cyc = int(ratchet.get("max_cycles", 0))
    return ignores, rules, max_inv, max_cyc


def resolve_pkg(rel: str, ignores, rules):
    if any(rx.match(rel) for rx in ignores):
        return None
    for rx, tmpl, lid in rules:
        m = rx.match(rel)
        if m:
            pkg = re.sub(r"\{(\d+)\}", lambda g: m.group(int(g.group(1))), tmpl)
            return pkg, lid
    return None


def strip_comment(line: str) -> str:
    idx = line.find("#")
    return line if idx < 0 else line[:idx]


def block_keys(text: str, start_brace: int):
    depth = 0
    in_str = False
    esc = False
    buf = []
    keys = []
    for ch in text[start_brace:]:
        if ch == "\n":
            if depth == 1:
                lt = strip_comment("".join(buf))
                m = ATTR_KEY_RE.match(lt)
                if m:
                    keys.append(m.group(1))
                elif "inherit" in lt:
                    im = re.search(r"\binherit\s+(?:\([^)]*\)\s*)?([^;]+);", lt)
                    if im:
                        for tok in im.group(1).split():
                            if re.fullmatch(r"[A-Za-z_][A-Za-z0-9_-]*", tok):
                                keys.append(tok)
            buf = []
            continue
        if in_str:
            if esc:
                esc = False
            elif ch == "\\":
                esc = True
            elif ch == '"':
                in_str = False
            continue
        if ch == '"':
            in_str = True
            buf.append(ch)
            continue
        if ch == "{":
            depth += 1
            if depth > 1:
                buf.append(ch)
        elif ch == "}":
            if depth == 1:
                m = ATTR_KEY_RE.match(strip_comment("".join(buf)))
                if m:
                    keys.append(m.group(1))
                break
            depth -= 1
            buf.append(ch)
        elif depth == 1:
            buf.append(ch)
    return keys


def implicit_nix_edges(root: Path, files: set[str]):
    arg_prov = defaultdict(set)
    feat_prov = defaultdict(set)
    texts = {}
    for rel in sorted(files):
        if not rel.endswith(".nix"):
            continue
        p = root / rel
        if not p.is_file():
            continue
        txt = p.read_text(encoding="utf-8", errors="replace")
        texts[rel] = txt
        for raw in txt.splitlines():
            line = strip_comment(raw)
            for m in DOT_ARG_DEF_RE.finditer(line):
                if m.group(1) not in BUILTIN_ARGS:
                    arg_prov[m.group(1)].add(rel)
            for m in FEATURE_DEF_RE.finditer(line):
                fn = m.group(1) or m.group(2)
                if fn:
                    feat_prov[fn].add(rel)
        for m in BLOCK_ARG_DEF_RE.finditer(txt):
            for k in block_keys(txt, m.end() - 1):
                if k not in BUILTIN_ARGS:
                    arg_prov[k].add(rel)

    for rel, txt in texts.items():
        for m in re.finditer(r"\{([^{};=]{1,600})\}\s*:", txt):
            body = m.group(1)
            if "..." not in body and "," not in body and len(body.strip().split()) > 2:
                continue
            for part in body.split(","):
                cleaned = strip_comment(part).strip()
                if not cleaned or cleaned == "...":
                    continue
                head = cleaned.split("?", 1)[0].strip()
                if head in arg_prov and head not in BUILTIN_ARGS:
                    for prov in sorted(arg_prov[head]):
                        if prov != rel:
                            yield rel, prov, f"module_arg:{head}"
        for raw in txt.splitlines():
            line = strip_comment(raw)
            for m in FEATURE_REF_RE.finditer(line):
                fn = m.group(1) or m.group(2)
                provs = feat_prov.get(fn)
                if provs and rel not in provs:
                    for prov in sorted(provs):
                        yield rel, prov, f"feature_ref:{fn}"


def tarjan_cycles(nodes, adj):
    idx = 0
    stack, on_stack = [], set()
    indices, low = {}, {}
    cycles = []

    def visit(v):
        nonlocal idx
        indices[v] = low[v] = idx
        idx += 1
        stack.append(v)
        on_stack.add(v)
        for w in sorted(adj.get(v, ())):
            if w not in indices:
                visit(w)
                low[v] = min(low[v], low[w])
            elif w in on_stack:
                low[v] = min(low[v], indices[w])
        if low[v] == indices[v]:
            comp = []
            while True:
                w = stack.pop()
                on_stack.remove(w)
                comp.append(w)
                if w == v:
                    break
            if len(comp) > 1:
                cycles.append(sorted(comp))

    for n in sorted(nodes):
        if n not in indices:
            visit(n)
    return cycles


def check(root: Path, files_list: list[str], layers_path: Path):
    files = set(files_list)
    ignores, rules, max_inv, max_cyc = load_layers(layers_path)

    lit_links = []
    pkg_adj = defaultdict(set)
    pkg_layer = {}
    inversions = defaultdict(list)

    def record(src: str, dst: str, label: str):
        sm = resolve_pkg(src, ignores, rules)
        tm = resolve_pkg(dst, ignores, rules)
        if not sm or not tm:
            return
        sp, sl = sm
        tp, tl = tm
        pkg_layer[sp] = sl
        pkg_layer[tp] = tl
        if sp == tp:
            return
        pkg_adj[sp].add(tp)
        if sl < tl:
            inversions[(sp, sl, tp, tl)].append(f"{src} --[{label}]--> {dst}")

    for source, relation, kind, target, _ in inputs(root, files, files):
        lit_links.append(dict(source="file:" + source, relation=relation, target=kind + ":" + target))
        if kind == "file":
            record(source, target, relation)

    for src, dst, label in implicit_nix_edges(root, files):
        record(src, dst, label)

    errors = []
    for group in audit(lit_links)["cycles"]:
        errors.append(f"Mutually dependent files: {group}")

    if len(inversions) > max_inv:
        for (sp, sl, tp, tl), evs in sorted(inversions.items()):
            sample = "; ".join(sorted(set(evs))[:3])
            errors.append(
                f"Layer inversion {sp} (L{sl}) -> {tp} (L{tl}) violates layers.toml "
                f"(replace implicit reach-up with typed L1 contract or lift check to L5): {sample}"
            )

    cycles = tarjan_cycles(pkg_layer.keys(), pkg_adj)
    if len(cycles) > max_cyc:
        for comp in cycles:
            errors.append(f"Package dependency cycle violates layers.toml: {comp}")

    if errors:
        raise SystemExit("\n".join(errors))


if __name__ == "__main__":
    check(Path(sys.argv[1]), json.loads(Path(sys.argv[2]).read_text()), Path(sys.argv[3]))

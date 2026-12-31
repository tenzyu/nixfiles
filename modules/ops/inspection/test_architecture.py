"""Enforce declarative layers.toml invariants on literal Nix inputs and implicit _module.args/feature edges."""

from collections import defaultdict
import json
from pathlib import Path
import re
import sys
from tree_sitter import Language, Parser
import tree_sitter_nix

from layers import Layers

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
FEATURE_ENABLED = re.compile(r'\bfeatureEnabled\s+"([A-Za-z0-9_-]+)"')


def nix_attributes(tree):
    """Read real selections, including interpolations, without scanning comments or generated code."""
    pending = [tree.root_node]
    while pending:
        node = pending.pop()
        pending.extend(node.named_children)
        if node.type not in {"binding", "select_expression", "inherit_from"}:
            continue
        if node.type == "inherit_from":
            source = node.child_by_field_name("expression")
            if source.type == "variable_expression":
                for name in node.child_by_field_name("attrs").named_children:
                    yield False, (source.text.decode(), name.text.decode()), node.start_point.row + 1
            continue
        attrs = node.child_by_field_name("attrpath")
        if not attrs:
            continue
        parts = tuple(n.text.decode().strip('"') for n in attrs.children_by_field_name("attr"))
        definition = node.type == "binding"
        if not definition:
            source = node.child_by_field_name("expression")
            if source.type != "variable_expression":
                continue
            parts = (source.text.decode(), *parts)
            if node.parent.type == "inherit_from":
                for name in node.parent.child_by_field_name("attrs").children_by_field_name("attr"):
                    yield False, (*parts, name.text.decode()), node.start_point.row + 1
                continue
        yield definition, parts, node.start_point.row + 1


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


def implicit_nix_edges(root, packages, references, errors):
    parser = Parser(Language(tree_sitter_nix.language()))
    module_prov = defaultdict(set)
    selections = defaultdict(list)
    arg_prov = defaultdict(set)
    feat_prov = defaultdict(set)
    texts = {}
    for rel, package in packages.items():
        if not package or not rel.endswith(".nix"):
            continue
        p = root / rel
        if not p.is_file():
            continue
        txt = p.read_text(encoding="utf-8", errors="replace")
        texts[rel] = txt
        for definition, parts, line_no in nix_attributes(parser.parse(txt.encode())):
            if not definition:
                selections[rel].append((parts, line_no))
            elif parts[:2] == ("flake", "modules") and len(parts) >= 4:
                module_prov[parts[2:4]].add(rel)
                feat_prov[parts[3]].add(rel)
            elif parts[:3] == ("options", "local", "features") and len(parts) == 4:
                feat_prov[parts[3]].add(rel)
        for raw in txt.splitlines():
            line = strip_comment(raw)
            for m in DOT_ARG_DEF_RE.finditer(line):
                if m.group(1) not in BUILTIN_ARGS:
                    arg_prov[m.group(1)].add(rel)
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
        layer = packages[rel][1]
        features = {m[1] for raw in txt.splitlines() for m in FEATURE_ENABLED.finditer(strip_comment(raw))}
        for parts, line in selections[rel]:
            if parts[:2] == ("builtins", "getFlake") and rel not in references.get("get_flake", []):
                errors.append(f"{rel}:{line}: unreviewed builtins.getFlake")
            elif parts[:2] == ("self", "nixosConfigurations"):
                if layer < 4 and not (layer == 3 and rel in references.get("host_outputs", [])):
                    errors.append(f"{rel}:{line}: L{layer} -> L4 via {'.'.join(parts)}")
            elif parts[:2] == ("self", "modules") and len(parts) >= 4 and parts[2] in {"nixos", "user"}:
                for provider in module_prov[parts[2:4]] - {rel}:
                    yield rel, provider, ".".join(parts[:4])
            elif len(parts) >= 4 and parts[0] in {"config", "osConfig"} and parts[1:3] == ("local", "features"):
                features.add(parts[3])
        for name in features:
            # Multiple files can contribute to the same feature. Its own enable
            # guard does not introduce a dependency on the other contributors.
            if rel in feat_prov[name]:
                continue
            for provider in feat_prov[name]:
                yield rel, provider, f"feature_ref:{name}"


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
    layers = Layers(layers_path)
    try:
        packages = {path: layers.resolve(path) for path in sorted(files)}
    except ValueError as exc:
        raise SystemExit(str(exc)) from exc
    errors = []

    lit_links = []
    pkg_adj = defaultdict(set)
    pkg_layer = {}
    inversions = defaultdict(list)

    def record(src: str, dst: str, label: str):
        sm = packages[src]
        tm = packages[dst]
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

    for src, dst, label in implicit_nix_edges(root, packages, layers.references, errors):
        record(src, dst, label)

    for group in audit(lit_links, layers)["cycles"]:
        errors.append(f"Mutually dependent files: {group}")

    if len(inversions) > layers.ratchet.get("max_inversions", 0):
        for (sp, sl, tp, tl), evs in sorted(inversions.items()):
            sample = "; ".join(sorted(set(evs))[:3])
            errors.append(
                f"Layer inversion {sp} (L{sl}) -> {tp} (L{tl}) violates layers.toml "
                f"(replace implicit reach-up with typed L1 contract or lift check to L5): {sample}"
            )

    cycles = tarjan_cycles(pkg_layer.keys(), pkg_adj)
    if len(cycles) > layers.ratchet.get("max_cycles", 0):
        for comp in cycles:
            errors.append(f"Package dependency cycle violates layers.toml: {comp}")

    if errors:
        raise SystemExit("\n".join(errors))


if __name__ == "__main__":
    check(Path(sys.argv[1]), json.loads(Path(sys.argv[2]).read_text()), Path(sys.argv[3]))

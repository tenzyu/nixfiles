"""Enforce declarative layers.toml invariants on literal Nix inputs, implicit edges, and AST lints."""

from collections import defaultdict
import json
from pathlib import Path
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
LOOSE_OPTION_TYPES = frozenset({"anything", "attrs", "raw", "unspecified"})
LOOSE_OPTION_TYPE_ROOTS = ("modules/framework/", "modules/features/", "modules/workloads/")
MKFORCE_FUNCS = frozenset({"mkForce", "mkOverride"})
MKFORCE_ROOTS = ("modules/features/", "modules/framework/", "modules/ops/", "modules/workloads/")


def attr_name(node) -> tuple[str, bool]:
    """Return (text, is_static) for an attrpath element or string expression."""
    if node.type == "identifier":
        return node.text.decode(), True
    if node.type == "string_expression":
        if any(ch.type == "interpolation" for ch in node.named_children):
            return node.text.decode().strip('"'), False
        return "".join(ch.text.decode() for ch in node.named_children if ch.type == "string_fragment"), True
    return node.text.decode().strip('"'), False


def attrset_keys(node) -> list[str]:
    """Extract top-level static attribute names defined or inherited in a Nix attrset AST node."""
    if node is None or node.type not in {"attrset_expression", "rec_attrset_expression"}:
        return []
    keys = []
    for child in node.named_children:
        if child.type != "binding_set":
            continue
        for item in child.named_children:
            if item.type == "binding":
                attrs = item.child_by_field_name("attrpath")
                if attrs:
                    name, static = attr_name(attrs.children_by_field_name("attr")[0])
                    if static:
                        keys.append(name)
            elif item.type in {"inherit", "inherit_from"}:
                attrs = item.child_by_field_name("attrs")
                if attrs:
                    for attr in attrs.children_by_field_name("attr"):
                        name, static = attr_name(attr)
                        if static:
                            keys.append(name)
    return keys


def module_arg_defs(parts: tuple[str, ...], statics: tuple[bool, ...], value_node) -> list[str]:
    """Extract non-builtin `_module.args` names defined by a binding AST node."""
    if not all(statics[:2]):
        return []
    if parts[:2] == ("_module", "args"):
        if len(parts) >= 3:
            return [parts[2]] if statics[2] and parts[2] not in BUILTIN_ARGS else []
        return [k for k in attrset_keys(value_node) if k not in BUILTIN_ARGS]
    if parts == ("_module",) and value_node is not None and value_node.type in {"attrset_expression", "rec_attrset_expression"}:
        found = []
        for child in value_node.named_children:
            if child.type != "binding_set":
                continue
            for item in child.named_children:
                if item.type != "binding":
                    continue
                sub_attrs = item.child_by_field_name("attrpath")
                if not sub_attrs:
                    continue
                sub_decoded = [attr_name(n) for n in sub_attrs.children_by_field_name("attr")]
                sub_parts = tuple(p for p, _ in sub_decoded)
                sub_statics = tuple(s for _, s in sub_decoded)
                if sub_parts and sub_statics[0] and sub_parts[0] == "args":
                    if len(sub_parts) >= 2:
                        if sub_statics[1] and sub_parts[1] not in BUILTIN_ARGS:
                            found.append(sub_parts[1])
                    else:
                        found.extend(k for k in attrset_keys(item.child_by_field_name("expression")) if k not in BUILTIN_ARGS)
        return found
    return []


def is_types_namespace(expr) -> bool:
    """Return True if an expression directly names `types` or `<...>.types`."""
    if expr is None:
        return False
    if expr.type == "variable_expression":
        return expr.text.decode() == "types"
    if expr.type == "select_expression":
        attrs = expr.child_by_field_name("attrpath")
        if attrs:
            last_name, last_static = attr_name(attrs.children_by_field_name("attr")[-1])
            return last_static and last_name == "types"
    return False


def parse_nix_file(tree):
    """Single-pass AST extraction of edges, definitions, formals, and lint findings."""
    module_defs = []
    feature_defs = set()
    arg_defs = set()
    formals = set()
    feature_enabled_calls = set()
    selections = []
    loose_types = []
    mkforce_uses = []

    def walk(node, in_with_types: bool, bound_names: frozenset[str]):
        ntype = node.type

        if ntype == "with_expression":
            env = node.child_by_field_name("environment")
            body = node.child_by_field_name("body")
            if env is not None:
                walk(env, in_with_types, bound_names)
            if body is not None:
                walk(body, in_with_types or is_types_namespace(env), bound_names)
            return

        if ntype == "let_expression":
            new_bound = set(bound_names)
            for child in node.named_children:
                if child.type == "binding_set":
                    for item in child.named_children:
                        if item.type == "binding":
                            attrs = item.child_by_field_name("attrpath")
                            if attrs:
                                name, static = attr_name(attrs.children_by_field_name("attr")[0])
                                if static:
                                    new_bound.add(name)
                        elif item.type in {"inherit", "inherit_from"}:
                            attrs = item.child_by_field_name("attrs")
                            if attrs:
                                for attr in attrs.children_by_field_name("attr"):
                                    name, static = attr_name(attr)
                                    if static:
                                        new_bound.add(name)
            frozen = frozenset(new_bound)
            for child in node.named_children:
                walk(child, in_with_types, frozen)
            return

        if ntype == "function_expression":
            new_bound = set(bound_names)
            universal = node.child_by_field_name("universal")
            if universal is not None:
                new_bound.add(universal.text.decode())
            fn_formals = node.child_by_field_name("formals")
            if fn_formals is not None:
                for formal in fn_formals.children_by_field_name("formal"):
                    name_node = formal.child_by_field_name("name")
                    if name_node is not None:
                        fname = name_node.text.decode()
                        new_bound.add(fname)
                        if fname not in BUILTIN_ARGS:
                            formals.add(fname)
            frozen = frozenset(new_bound)
            for child in node.named_children:
                walk(child, in_with_types, frozen)
            return

        if ntype == "binding":
            attrs = node.child_by_field_name("attrpath")
            if attrs is not None:
                decoded = [attr_name(n) for n in attrs.children_by_field_name("attr")]
                parts = tuple(p for p, _ in decoded)
                statics = tuple(s for _, s in decoded)
                if parts[:2] == ("flake", "modules") and len(parts) >= 4 and all(statics[:4]):
                    module_defs.append(parts[2:4])
                    feature_defs.add(parts[3])
                elif parts[:3] == ("options", "local", "features") and len(parts) == 4 and all(statics):
                    feature_defs.add(parts[3])
                arg_defs.update(module_arg_defs(parts, statics, node.child_by_field_name("expression")))

        elif ntype == "select_expression":
            attrs = node.child_by_field_name("attrpath")
            source = node.child_by_field_name("expression")
            if attrs is not None:
                decoded = [attr_name(n) for n in attrs.children_by_field_name("attr")]
                attr_parts = tuple(p for p, _ in decoded)
                attr_statics = tuple(s for _, s in decoded)
                line_no = node.start_point.row + 1
                if source is not None and source.type == "variable_expression":
                    parts = (source.text.decode(), *attr_parts)
                    statics = (True, *attr_statics)
                    if node.parent is not None and node.parent.type == "inherit_from":
                        for attr in node.parent.child_by_field_name("attrs").children_by_field_name("attr"):
                            iname, istatic = attr_name(attr)
                            selections.append(((*parts, iname), (*statics, istatic), line_no))
                    else:
                        selections.append((parts, statics, line_no))
                else:
                    parts = attr_parts
                    statics = attr_statics
                if len(parts) >= 2 and statics[-2] and statics[-1] and parts[-2] == "types" and parts[-1] in LOOSE_OPTION_TYPES:
                    loose_types.append((line_no, ".".join(parts)))
                if attr_parts and attr_statics[-1] and attr_parts[-1] in MKFORCE_FUNCS:
                    mkforce_uses.append((line_no, ".".join(parts)))

        elif ntype == "inherit_from":
            source = node.child_by_field_name("expression")
            attrs = node.child_by_field_name("attrs")
            line_no = node.start_point.row + 1
            if source is not None and attrs is not None:
                if source.type == "variable_expression":
                    src_name = source.text.decode()
                    for attr in attrs.children_by_field_name("attr"):
                        iname, istatic = attr_name(attr)
                        selections.append(((src_name, iname), (True, istatic), line_no))
                if is_types_namespace(source):
                    for attr in attrs.children_by_field_name("attr"):
                        iname, istatic = attr_name(attr)
                        if istatic and iname in LOOSE_OPTION_TYPES:
                            loose_types.append((line_no, f"inherit ({source.text.decode()}) {iname}"))

        elif ntype == "variable_expression":
            name = node.text.decode()
            line_no = node.start_point.row + 1
            if in_with_types and name in LOOSE_OPTION_TYPES and name not in bound_names:
                loose_types.append((line_no, f"with types: {name}"))
            if name in MKFORCE_FUNCS:
                mkforce_uses.append((line_no, name))

        elif ntype == "apply_expression":
            fn = node.child_by_field_name("function")
            arg = node.child_by_field_name("argument")
            is_feature_enabled = False
            if fn is not None and fn.type == "variable_expression" and fn.text.decode() in {"featureEnabled", "subfeatureEnabled"}:
                is_feature_enabled = True
            elif fn is not None and fn.type == "select_expression":
                fn_attrs = fn.child_by_field_name("attrpath")
                if fn_attrs is not None:
                    last_name, last_static = attr_name(fn_attrs.children_by_field_name("attr")[-1])
                    is_feature_enabled = last_static and last_name in {"featureEnabled", "subfeatureEnabled"}
            if is_feature_enabled and arg is not None and arg.type == "string_expression":
                feat, static = attr_name(arg)
                if static:
                    feature_enabled_calls.add(feat)

        for child in node.named_children:
            walk(child, in_with_types, bound_names)

    walk(tree.root_node, False, frozenset())
    return {
        "module_defs": module_defs,
        "feature_defs": feature_defs,
        "arg_defs": arg_defs,
        "formals": formals,
        "feature_enabled_calls": feature_enabled_calls,
        "selections": selections,
        "loose_types": loose_types,
        "mkforce_uses": mkforce_uses,
    }


def owned_features_by_file(packages, feat_prov, importers_of):
    """Map each file to features it directly owns or privately implements for an importer in the same package."""
    owned = defaultdict(set)
    for feat, providers in feat_prov.items():
        for rel in providers:
            owned[rel].add(feat)

    changed = True
    while changed:
        changed = False
        for rel, pkg in packages.items():
            if not pkg or not Path(rel).name.startswith("_"):
                continue
            for importer in importers_of.get(rel, ()):
                if packages.get(importer) == pkg:
                    before = len(owned[rel])
                    owned[rel].update(owned[importer])
                    if len(owned[rel]) > before:
                        changed = True
    return owned


def implicit_nix_edges(root, packages, references, errors, lint=None, importers_of=None):
    parser = Parser(Language(tree_sitter_nix.language()))
    lint = lint or {}
    importers_of = importers_of or {}
    module_prov = defaultdict(set)
    arg_prov = defaultdict(set)
    feat_prov = defaultdict(set)
    parsed = {}

    for rel, package in packages.items():
        if not package or not rel.endswith(".nix"):
            continue
        p = root / rel
        if not p.is_file():
            continue
        info = parse_nix_file(parser.parse(p.read_bytes()))
        parsed[rel] = info
        for mod_key in info["module_defs"]:
            module_prov[mod_key].add(rel)
        for feat in info["feature_defs"]:
            feat_prov[feat].add(rel)
        for arg in info["arg_defs"]:
            arg_prov[arg].add(rel)

    owned = owned_features_by_file(packages, feat_prov, importers_of)
    loose_ratchet = lint.get("loose_option_types", {})
    mkforce_ratchet = lint.get("mkforce", {})

    for rel, info in parsed.items():
        for head in sorted(info["formals"]):
            if head in arg_prov:
                for prov in sorted(arg_prov[head]):
                    if prov != rel:
                        yield rel, prov, f"module_arg:{head}"

        layer = packages[rel][1]
        features = set(info["feature_enabled_calls"])
        for parts, statics, line in info["selections"]:
            if parts[:2] == ("builtins", "getFlake") and rel not in references.get("get_flake", []):
                errors.append(f"{rel}:{line}: unreviewed builtins.getFlake")
            elif parts[:2] == ("self", "nixosConfigurations"):
                if layer < 4 and not (layer == 3 and rel in references.get("host_outputs", [])):
                    errors.append(f"{rel}:{line}: L{layer} -> L4 via {'.'.join(parts)}")
            elif parts[:2] == ("self", "modules") and len(parts) >= 4 and parts[2] in {"nixos", "user"} and statics[3]:
                for provider in module_prov[parts[2:4]] - {rel}:
                    yield rel, provider, ".".join(parts[:4])
            elif len(parts) >= 4 and parts[0] in {"config", "osConfig"} and parts[1:3] == ("local", "features"):
                if statics[3]:
                    features.add(parts[3])
                    if (
                        layer < 4
                        and len(parts) >= 5
                        and statics[4]
                        and parts[4] == "enable"
                        and parts[3] not in owned[rel]
                    ):
                        errors.append(
                            f'{rel}:{line}: NL-01 raw peer feature reference {".".join(parts[:5])}; '
                            f'use helpers.featureEnabled "{parts[3]}" {parts[0]}.local.features'
                        )

        for name in features:
            # Multiple files can contribute to the same feature. Its own enable
            # guard does not introduce a dependency on the other contributors.
            if rel in feat_prov[name]:
                continue
            for provider in feat_prov[name]:
                yield rel, provider, f"feature_ref:{name}"

        if rel.startswith(LOOSE_OPTION_TYPE_ROOTS):
            hits = info["loose_types"]
            allowed = loose_ratchet.get(rel, 0)
            if len(hits) > allowed:
                sample = ", ".join(f"L{ln}:{lbl}" for ln, lbl in hits)
                errors.append(
                    f"{rel}: NL-02 loose Nix option type(s) ({len(hits)} > ratchet {allowed}): {sample}"
                )

        if rel.startswith(MKFORCE_ROOTS):
            hits = info["mkforce_uses"]
            allowed = mkforce_ratchet.get(rel, 0)
            if len(hits) > allowed:
                sample = ", ".join(f"L{ln}:{lbl}" for ln, lbl in hits)
                errors.append(
                    f"{rel}: NL-03 unreviewed mkForce/mkOverride ({len(hits)} > ratchet {allowed}): {sample}"
                )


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
    importers_of = defaultdict(set)
    pkg_adj = defaultdict(set)
    pkg_layer = {}
    inversions = defaultdict(list)

    def record(src: str, dst: str, label: str, *, literal=False):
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
        # Check literal inputs separately from module selections in test profiles.
        if literal and sl == tl == 2:
            if tp == "features/agent-harness" and dst != "modules/features/agent-harness/_fixture.nix":
                errors.append(f"{src} --[{label}]--> {dst}: use the published harness launcher")
            if sp == "features/_agent" or (sp == "features/agent-harness" and tp != "features/_agent"):
                errors.append(f"{src} --[{label}]--> {dst}: shared agent code must be provider-independent")
        pkg_adj[sp].add(tp)
        if sl < tl:
            inversions[(sp, sl, tp, tl)].append(f"{src} --[{label}]--> {dst}")

    for source, relation, kind, target, _ in inputs(root, files, files):
        lit_links.append(dict(source="file:" + source, relation=relation, target=kind + ":" + target))
        if kind == "file":
            importers_of[target].add(source)
            record(source, target, relation, literal=True)

    for src, dst, label in implicit_nix_edges(
        root, packages, layers.references, errors, lint=layers.lint, importers_of=importers_of
    ):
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

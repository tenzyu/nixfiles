"""Static Nix bindings and local inputs. Never evaluate an expression."""
from pathlib import Path
import os
import re

from graphify.extractors.base import _make_id, _read_source_bytes


def _parse(path):
    from tree_sitter import Language, Parser
    import tree_sitter_nix

    return Parser(Language(tree_sitter_nix.language())).parse(_read_source_bytes(path)).root_node


def _binding(node):
    attrs = node.child_by_field_name("attrpath")
    if attrs and b"${" not in attrs.text:
        return attrs.text.decode()
    return None


def _imported(node):
    parent = node.parent
    if parent.type == "apply_expression":
        fn = parent.child_by_field_name("function")
        return fn.text in (b"import", b"builtins.import", b"callPackage", b"pkgs.callPackage")
    if parent.type == "list_expression":
        parent = parent.parent
        return parent.type == "binding" and _binding(parent) in ("imports", "modules")
    return False


def _targets(node, path, root):
    text = os.fsdecode(node.text)
    if not text.startswith(("./", "../")) or "${" in text:
        return
    target = Path(os.path.abspath(path.parent / text))
    if not target.is_relative_to(root) or target.resolve() != target:
        return
    if _imported(node):
        if target.is_dir():
            target /= "default.nix"
        if target.is_file() and not target.is_symlink():
            yield "imports_from", target
            return
    if not target.exists():
        return
    yield "references", target
    # A literal directory interpolation can select a specific file or glob.
    suffix = node.parent.next_sibling
    if node.parent.type != "interpolation" or not suffix or suffix.type != "string_fragment":
        return
    text = os.fsdecode(suffix.text)
    match = re.match(r"/([\w./+*-]+)(?=$|[\s\"';)])", text)
    if not match or (match.end() == len(text) and suffix.next_named_sibling):
        return
    child = Path(os.path.abspath(target / match[1]))
    if not child.is_relative_to(root) or child.parent.resolve() != child.parent:
        return
    if "*" in child.name:
        for candidate in sorted(child.parent.glob(child.name)):
            if not candidate.is_symlink() and candidate.is_file():
                yield "matches", candidate
    elif not child.is_symlink() and child.is_file():
        yield "references", child


def extract_nix(path: Path, *, root=None) -> dict:
    root = Path(root or path.parent).absolute()
    file_id = _make_id(str(path))
    nodes, edges = {}, []

    def define(key, label, line):
        nodes[key] = dict(id=key, label=label, file_type="code",
                          source_file=str(path), source_location=f"L{line}")

    def edge(source, target, relation, line, **attrs):
        inferred = relation == "matches"
        edges.append(dict(source=source, target=target, relation=relation,
                          confidence="INFERRED" if inferred else "EXTRACTED",
                          source_file=str(path), source_location=f"L{line}", weight=1.0, **attrs))

    def walk(node, owner, prefix):
        line = node.start_point.row + 1
        if node.type == "binding":
            name = _binding(node)
            if name:
                label = prefix + name
                key = _make_id(file_id, label, str(node.start_byte))
                define(key, label, line)
                edge(owner, key, "defines", line)
                owner = key
                prefix = label + "."
        elif node.type == "path_expression":
            for relation, target in _targets(node, path, root):
                if not path.is_absolute():
                    target = Path(os.path.relpath(target))
                key = _make_id(str(target))
                edge(owner, key, relation, line, target_file=str(target))
                if key not in nodes:
                    nodes[key] = dict(id=key, label=target.name, file_type="code", source_file=str(target))
        if node.type not in ("binding", "attrset_expression", "rec_attrset_expression", "binding_set"):
            prefix = ""
        for child in node.named_children:
            walk(child, owner, prefix)

    define(file_id, path.name, 1)
    walk(_parse(path), file_id, "")
    return {"nodes": list(nodes.values()), "edges": edges}

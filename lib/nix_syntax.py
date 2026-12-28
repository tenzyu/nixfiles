"""Static Nix facts. Paths are POSIX names relative to the scanned project."""
from dataclasses import dataclass, field
from fnmatch import fnmatchcase
from pathlib import PurePosixPath
import posixpath
import re

from tree_sitter import Language, Parser
import tree_sitter_nix


@dataclass(frozen=True)
class Binding:
    start: int
    name: str
    line: int
    end_line: int
    owner: int | None


@dataclass(frozen=True)
class Input:
    owner: int | None
    line: int
    literal: str
    kind: str  # import, module, reference, glob


@dataclass
class Facts:
    bindings: list[Binding] = field(default_factory=list)
    uses: list[tuple[int | None, int, int]] = field(default_factory=list)
    inputs: list[Input] = field(default_factory=list)


def _unwrap(node):
    while node is not None and node.type == "parenthesized_expression":
        node = node.child_by_field_name("expression")
    return node


def _outer(node):
    while node.parent and node.parent.type == "parenthesized_expression":
        node = node.parent
    return node


def _path_kind(node, scope):
    parent = _outer(node).parent
    if parent.type == "apply_expression":
        fn = _unwrap(parent.child_by_field_name("function"))
        if fn and fn.text in (b"import", b"builtins.import") and fn.text.split(b".")[0].decode() not in scope:
            return "import"
        if fn and fn.text in (b"callPackage", b"pkgs.callPackage"):
            return "module"
        if not fn or fn.type != "apply_expression":
            return "reference"
        head = _unwrap(fn.child_by_field_name("function"))
        if not head or head.text not in (b"lib.optional", b"lib.optionals"):
            return "reference"
        parent = _outer(parent).parent
    elif parent.type == "list_expression":
        parent = _outer(parent).parent
    else:
        return "reference"
    if parent.type == "binding" and parent.child_by_field_name("attrpath").text == b"imports":
        return "module"
    return "reference"


def _paths(node, owner, scope):
    path = node.text.decode()
    if path.startswith(("/", "~/")) or "${" in path:
        return
    line = node.start_point.row + 1
    yield Input(owner, line, path, _path_kind(node, scope))
    expr = _outer(node).parent
    suffix = expr.next_sibling
    if expr.type != "interpolation" or not suffix or suffix.type != "string_fragment":
        return
    text = suffix.text.decode()
    match = re.match(r"/([\w./+*-]+)(?=$|[\s\"';)])", text)
    if match and not (match.end() == len(text) and suffix.next_named_sibling):
        child = match[1]
        yield Input(owner, line, path + "/" + child, "glob" if "*" in child else "reference")


def analyze(source: bytes, *, parser=None) -> Facts:
    root = (parser or Parser(Language(tree_sitter_nix.language()))).parse(source).root_node
    facts = Facts()

    def walk(node, owner, scope, prefix=""):
        kind = node.type
        if kind == "binding":
            attr = node.child_by_field_name("attrpath")
            if attr and b"${" not in attr.text:
                name = prefix + attr.text.decode()
                facts.bindings.append(Binding(node.start_byte, name, node.start_point.row + 1,
                                              node.end_point.row + 1, owner))
                owner = node.start_byte
                prefix = name + "."
            else:
                prefix = ""
        elif kind == "variable_expression":
            target = scope.get(node.text.decode())
            if target is not None and target != owner:
                facts.uses.append((owner, target, node.start_point.row + 1))
            return
        elif kind == "path_expression":
            facts.inputs.extend(_paths(node, owner, scope))
        elif kind == "function_expression":
            scope = scope.copy()
            arg = node.child_by_field_name("universal")
            if arg:
                scope[arg.text.decode()] = None
            formals = node.child_by_field_name("formals")
            if formals:
                for formal in formals.named_children:
                    name = formal.child_by_field_name("name")
                    if name:
                        scope[name.text.decode()] = None
        elif kind in ("let_expression", "rec_attrset_expression"):
            scope = scope.copy()
            for group in node.named_children:
                if group.type != "binding_set":
                    continue
                for binding in group.named_children:
                    attr = binding.child_by_field_name("attrpath")
                    if attr:
                        scope[attr.text.decode().split(".")[0]] = binding.start_byte
                    attrs = binding.child_by_field_name("attrs")
                    if attrs:
                        for name in attrs.named_children:
                            scope[name.text.decode()] = None
        if kind not in ("binding", "binding_set", "attrset_expression", "rec_attrset_expression", "parenthesized_expression"):
            prefix = ""
        for child in node.named_children:
            walk(child, owner, scope, prefix)

    walk(root, None, {})
    return facts


class Inventory:
    """Only the caller can authorize a path. Resolution does no filesystem IO."""

    def __init__(self, files):
        self.files = set(files)
        self.children = {}
        for path in self.files:
            for parent in PurePosixPath(path).parents:
                self.children.setdefault(str(parent), [])
            self.children[posixpath.dirname(path) or "."].append(path)

    def resolve(self, source, literal, kind):
        path = posixpath.normpath(posixpath.join(posixpath.dirname(source), literal))
        if path == ".." or path.startswith(("../", "/")):
            return
        if kind == "glob":
            parent, pattern = posixpath.split(path)
            for child in sorted(self.children.get(parent or ".", ())):
                if fnmatchcase(posixpath.basename(child), pattern):
                    yield child, "matches"
        elif kind in ("import", "module"):
            target = posixpath.normpath(path + "/default.nix") if path in self.children else path
            if target in self.files:
                yield target, "imports_from"
        elif path in self.files or path in self.children:
            yield path, "references"

"""Static Nix facts. Paths are POSIX names relative to the scanned project."""

from __future__ import annotations

from collections.abc import Iterable, Iterator
from dataclasses import dataclass, field
from fnmatch import fnmatchcase
from pathlib import PurePosixPath
import posixpath
import re
from typing import TYPE_CHECKING, Literal

import tree_sitter_nix
from tree_sitter import Language, Parser

if TYPE_CHECKING:
    from tree_sitter import Node

InputKind = Literal["import", "module", "reference", "glob"]
RelationKind = Literal["matches", "imports_from", "references"]
Scope = dict[str, dict[tuple[bytes, ...], int] | None]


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
    kind: InputKind


@dataclass
class Facts:
    bindings: list[Binding] = field(default_factory=list)
    uses: list[tuple[int | None, int, int]] = field(default_factory=list)
    inputs: list[Input] = field(default_factory=list)


def _unwrap(node: Node | None) -> Node | None:
    while node is not None and node.type == "parenthesized_expression":
        node = node.child_by_field_name("expression")
    return node


def _outer(node: Node) -> Node:
    while node.parent and node.parent.type == "parenthesized_expression":
        node = node.parent
    return node


def _module_imports(node: Node) -> bool:
    if node.type != "binding":
        return False
    attr = node.child_by_field_name("attrpath")
    if not attr or attr.text != b"imports":
        return False
    container = node.parent.parent
    if container.type not in ("attrset_expression", "rec_attrset_expression"):
        return False
    expr = _outer(container)
    while expr.parent.type in ("let_expression", "function_expression"):
        if expr.parent.child_by_field_name("body") != expr:
            return False
        expr = _outer(expr.parent)
    return expr.parent.type == "source_code"


def _path_kind(node: Node, scope: Scope) -> InputKind:
    expr = _outer(node)
    in_list = expr.parent.type == "list_expression"
    if in_list:
        expr = _outer(expr.parent)
    parent = expr.parent
    if (
        parent.type == "apply_expression"
        and parent.child_by_field_name("argument") == expr
    ):
        fn = _unwrap(parent.child_by_field_name("function"))
        if not fn:
            return "reference"
        if not in_list:
            if (
                fn.text in (b"import", b"builtins.import")
                and fn.text.split(b".")[0].decode() not in scope
            ):
                return "import"
            if fn.text in (b"callPackage", b"pkgs.callPackage"):
                return "module"
        head = _unwrap(fn.child_by_field_name("function"))
        if head and head.text == (b"lib.optionals" if in_list else b"lib.optional"):
            parent = _outer(parent).parent
        else:
            return "reference"
    elif not in_list:
        return "reference"
    return "module" if _module_imports(parent) else "reference"


def _paths(node: Node, owner: int | None, scope: Scope) -> Iterator[Input]:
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
        kind: InputKind = "glob" if "*" in child else "reference"
        yield Input(owner, line, path + "/" + child, kind)


def _locals(node: Node) -> Scope:
    # let and rec introduce all siblings before their values are read.
    local: Scope = {}
    group = next((n for n in node.named_children if n.type == "binding_set"), None)
    if not group:
        return local
    for binding in group.named_children:
        if binding.type == "inherit_from":
            attrs = binding.child_by_field_name("attrs")
            if attrs:
                for name in attrs.children_by_field_name("attr"):
                    local[name.text.decode()] = None
        attr = binding.child_by_field_name("attrpath")
        parts = attr.children_by_field_name("attr") if attr else []
        if parts:
            paths = local.setdefault(parts[0].text.decode(), {})
            if paths is not None and b"${" not in attr.text:
                paths[tuple(part.text for part in parts[1:])] = binding.start_byte
    return local


def analyze(source: bytes, *, parser: Parser | None = None) -> Facts:
    root = (
        (parser or Parser(Language(tree_sitter_nix.language()))).parse(source).root_node
    )
    facts = Facts()

    def read(node: Node, owner: int | None, scope: Scope) -> None:
        definitions = scope.get(node.text.decode())
        if not definitions:
            return
        expr = _outer(node)
        selection: tuple[bytes, ...] = ()
        if (
            expr.parent.type == "select_expression"
            and expr.parent.child_by_field_name("expression") == expr
        ):
            attr = expr.parent.child_by_field_name("attrpath")
            if attr:
                selection = tuple(
                    part.text for part in attr.children_by_field_name("attr")
                )
        for path, target in definitions.items():
            common = min(len(selection), len(path))
            if target != owner and selection[:common] == path[:common]:
                facts.uses.append((owner, target, node.start_point.row + 1))

    def walk(node: Node, owner: int | None, scope: Scope, prefix: str = "") -> None:
        kind = node.type
        if kind == "binding":
            attr = node.child_by_field_name("attrpath")
            if attr and b"${" not in attr.text:
                name = prefix + ".".join(
                    part.text.decode() for part in attr.children_by_field_name("attr")
                )
                facts.bindings.append(
                    Binding(
                        node.start_byte,
                        name,
                        node.start_point.row + 1,
                        node.end_point.row + 1,
                        owner,
                    )
                )
                owner = node.start_byte
                prefix = name + "."
            else:
                prefix = ""
        elif kind == "variable_expression":
            read(node, owner, scope)
            return
        elif kind == "inherit":
            attrs = node.child_by_field_name("attrs")
            if attrs:
                for name in attrs.children_by_field_name("attr"):
                    read(name, owner, scope)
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
            scope = scope | _locals(node)
            if kind == "let_expression":
                for child in node.named_children:
                    walk(
                        child,
                        owner,
                        scope,
                        prefix if child.type != "binding_set" else "",
                    )
                return
        if kind not in (
            "binding",
            "binding_set",
            "attrset_expression",
            "rec_attrset_expression",
            "parenthesized_expression",
        ):
            prefix = ""
        for child in node.named_children:
            walk(child, owner, scope, prefix)

    walk(root, None, {})
    return facts


class Inventory:
    """Only the caller can authorize a path. Resolution does no filesystem IO."""

    def __init__(self, files: Iterable[str]) -> None:
        self.files: set[str] = set(files)
        self.children: dict[str, list[str]] = {}
        for path in self.files:
            for parent in PurePosixPath(path).parents:
                self.children.setdefault(str(parent), [])
            self.children[posixpath.dirname(path) or "."].append(path)

    def resolve(
        self, source: str, literal: str, kind: InputKind
    ) -> Iterator[tuple[str, RelationKind]]:
        path = posixpath.normpath(posixpath.join(posixpath.dirname(source), literal))
        if path == ".." or path.startswith(("../", "/")):
            return
        if kind == "glob":
            parent, pattern = posixpath.split(path)
            for child in sorted(self.children.get(parent or ".", ())):
                if fnmatchcase(posixpath.basename(child), pattern):
                    yield child, "matches"
        elif kind in ("import", "module"):
            target = (
                posixpath.normpath(path + "/default.nix")
                if path in self.children
                else path
            )
            if target in self.files:
                yield target, "imports_from"
        elif path in self.files or path in self.children:
            yield path, "references"

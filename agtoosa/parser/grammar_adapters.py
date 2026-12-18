"""Optional grammar-backed parser adapters (DEV-065).

Adapters use tree-sitter when the optional ``grammars`` extra is installed and are
silently skipped otherwise, so the regex parsers remain the labelled fallback. Which
backend is active is derived from what actually imports, never from a static promise.

Supported constructs
  JavaScript/TypeScript: ESM imports/re-exports, require(), classes with extends,
    function declarations, arrow/function-expression bindings, nested functions
    (qualified ``outer.inner``), plain-identifier calls, syntax-error diagnostics.
  Go: package, single and block imports, struct/interface types, functions, receiver
    methods (qualified ``Recv.Method``), plain-identifier calls, syntax-error diagnostics.
Not resolved: dynamic ``require(expr)``/``import(expr)``, member calls (``a.b()``), eval,
  reflection, interface satisfaction. These are reported, not guessed.
"""

import importlib
import importlib.metadata
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

from agtoosa.core.model import Edge, EdgeType, Node, NodeType
from agtoosa.parser.base import BaseParser

# extension -> (grammar key, python module, loader attribute, distribution name)
_GRAMMARS: Dict[str, Tuple[str, str, str, str]] = {
    ".js": ("javascript", "tree_sitter_javascript", "language", "tree-sitter-javascript"),
    ".jsx": ("javascript", "tree_sitter_javascript", "language", "tree-sitter-javascript"),
    ".mjs": ("javascript", "tree_sitter_javascript", "language", "tree-sitter-javascript"),
    ".cjs": ("javascript", "tree_sitter_javascript", "language", "tree-sitter-javascript"),
    ".ts": ("typescript", "tree_sitter_typescript", "language_typescript", "tree-sitter-typescript"),
    ".mts": ("typescript", "tree_sitter_typescript", "language_typescript", "tree-sitter-typescript"),
    ".cts": ("typescript", "tree_sitter_typescript", "language_typescript", "tree-sitter-typescript"),
    ".tsx": ("tsx", "tree_sitter_typescript", "language_tsx", "tree-sitter-typescript"),
    ".go": ("go", "tree_sitter_go", "language", "tree-sitter-go"),
}
FAMILY_EXTENSIONS: Dict[str, List[str]] = {
    "javascript_typescript": [".js", ".jsx", ".mjs", ".cjs", ".ts", ".tsx", ".mts", ".cts"],
    "go": [".go"],
}

_PARSER_CACHE: Dict[str, Optional[Any]] = {}


def _dist_version(dist: str) -> str:
    try:
        return importlib.metadata.version(dist)
    except importlib.metadata.PackageNotFoundError:
        return "unknown"


def _build_parser(suffix: str) -> Optional[Any]:
    spec = _GRAMMARS.get(suffix)
    if spec is None:
        return None
    key, module_name, attr, _dist = spec
    if key in _PARSER_CACHE:
        return _PARSER_CACHE[key]
    parser = None
    try:
        import tree_sitter
        module = importlib.import_module(module_name)
        language = tree_sitter.Language(getattr(module, attr)())
        parser = tree_sitter.Parser(language)
    except Exception:  # missing dependency or ABI mismatch: fall back, never crash
        parser = None
    _PARSER_CACHE[key] = parser
    return parser


def grammar_status() -> Dict[str, Any]:
    """Report which extensions are really grammar-backed in this environment."""
    backed: Dict[str, str] = {}
    versions: Dict[str, str] = {}
    for suffix, (_key, _module, _attr, dist) in _GRAMMARS.items():
        if _build_parser(suffix) is not None:
            backed[suffix] = dist
            versions[dist] = _dist_version(dist)
    if backed:
        versions["tree-sitter"] = _dist_version("tree-sitter")
    return {"grammar_extensions": sorted(backed), "versions": versions}


def effective_family_status(family_id: str) -> Optional[Dict[str, Any]]:
    """Per-family truth: grammar-backed, partial, or fallback, with versions and gaps."""
    extensions = FAMILY_EXTENSIONS.get(family_id)
    if extensions is None:
        return None
    status = grammar_status()
    backed = [e for e in extensions if e in status["grammar_extensions"]]
    missing = [e for e in extensions if e not in backed]
    if backed and not missing:
        tier = "grammar_backed"
    elif backed:
        tier = "partial_grammar"
    else:
        tier = "limited_fallback"
    dists = sorted({_GRAMMARS[e][3] for e in backed})
    return {
        "family_id": family_id,
        "tier": tier,
        "grammar_extensions": backed,
        "fallback_extensions": missing,
        "adapter_versions": {d: status["versions"].get(d, "unknown") for d in dists + (["tree-sitter"] if backed else [])},
    }


# ---------------------------------------------------------------- tree helpers

def _text(node: Any) -> str:
    return node.text.decode("utf-8", errors="replace") if node is not None else ""


def _walk(node: Any):
    stack = [node]
    while stack:
        current = stack.pop()
        yield current
        stack.extend(reversed(current.children))


def _syntax_errors(root: Any) -> List[int]:
    lines: List[int] = []
    if not root.has_error:
        return lines
    for n in _walk(root):
        if n.type == "ERROR" or n.is_missing:
            lines.append(n.start_point[0] + 1)
    return sorted(set(lines))


def _string_value(node: Any) -> Optional[str]:
    """Literal value of a plain string node; None for template/dynamic expressions."""
    if node is None or node.type not in ("string", "interpreted_string_literal", "raw_string_literal"):
        return None
    raw = _text(node)
    if len(raw) >= 2 and raw[0] in "\"'`" and raw[-1] == raw[0]:
        return raw[1:-1]
    return None


def _file_node(rel_path: str, file_path: Path, total_lines: int, language: str,
               parser_key: str, error_lines: List[int], extra: Optional[Dict[str, Any]] = None) -> Node:
    meta: Dict[str, Any] = {
        "total_lines": total_lines,
        "language": language,
        "backend": "tree_sitter",
        "grammar": parser_key,
        "parser_version": _dist_version("tree-sitter"),
    }
    if error_lines:
        meta["syntax_errors"] = len(error_lines)
        meta["syntax_error_lines"] = error_lines[:20]
    if extra:
        meta.update(extra)
    return Node(id=f"file:{rel_path}", name=file_path.name, node_type=NodeType.FILE,
                path=rel_path, metadata=meta)


class _Collector:
    """Accumulates nodes/edges with id de-duplication."""

    def __init__(self, rel_path: str):
        self.rel_path = rel_path
        self.file_id = f"file:{rel_path}"
        self.nodes: List[Node] = []
        self.edges: List[Edge] = []
        self._ids: set = set()
        self.local_types: set = set()
        self.deferred_calls = 0

    def has_id(self, node_id: str) -> bool:
        return node_id in self._ids

    def node(self, node: Node, parent_id: Optional[str] = None,
             edge_type: EdgeType = EdgeType.CONTAINS) -> bool:
        if node.id in self._ids:
            return False
        self._ids.add(node.id)
        self.nodes.append(node)
        self.edges.append(Edge(source_id=parent_id or self.file_id, target_id=node.id,
                               edge_type=edge_type))
        return True

    def edge(self, edge: Edge) -> None:
        self.edges.append(edge)

    def import_of(self, module: str, line: int, type_only: bool = False) -> None:
        import_id = f"import:{self.rel_path}:{module}"
        if import_id not in self._ids:
            self._ids.add(import_id)
            meta = {"is_type_only": True} if type_only else {}
            self.nodes.append(Node(id=import_id, name=module, node_type=NodeType.IMPORT,
                                   path=self.rel_path, start_line=line, metadata=meta))
        self.edges.append(Edge(source_id=self.file_id, target_id=import_id,
                               edge_type=EdgeType.TYPE_DEPENDS_ON if type_only else EdgeType.IMPORTS,
                               metadata={"type_only": True} if type_only else {}))


# ------------------------------------------------------------------ JS / TS

_JS_FUNC_VALUES = ("arrow_function", "function_expression", "function", "generator_function")


class GrammarJsTsParser(BaseParser):
    """tree-sitter adapter for JavaScript, JSX, TypeScript and TSX."""

    def can_parse(self, file_path: Path) -> bool:
        suffix = file_path.suffix.lower()
        return suffix in FAMILY_EXTENSIONS["javascript_typescript"] and _build_parser(suffix) is not None

    def parse(self, file_path: Path, workspace_root: Path) -> Tuple[List[Node], List[Edge]]:
        rel_path = str(file_path.relative_to(workspace_root))
        try:
            source = file_path.read_bytes()
        except OSError:
            return [], []
        suffix = file_path.suffix.lower()
        tree = _build_parser(suffix).parse(source)
        root = tree.root_node
        col = _Collector(rel_path)
        error_lines = _syntax_errors(root)
        dynamic: List[int] = []

        self._visit(root, col, [], dynamic)

        text = source.decode("utf-8", errors="replace")
        extra: Dict[str, Any] = {}
        if dynamic:
            extra["dynamic_import_lines"] = dynamic[:20]
        if col.deferred_calls:
            extra["deferred_callback_calls"] = col.deferred_calls
        file_node = _file_node(rel_path, file_path, len(text.splitlines()), "javascript_typescript",
                               _GRAMMARS[suffix][0], error_lines, extra)
        nodes = [file_node] + col.nodes
        edges = col.edges

        # Framework and event semantics stay on the shared extractors so route, DI and
        # lineage output survives the backend change.
        from agtoosa.parser.frameworks import TypeScriptFrameworkExtractor
        from agtoosa.parser.event_lineage import TypeScriptEventExtractor
        index = {n.id: n for n in nodes}
        for extractor in (TypeScriptFrameworkExtractor, TypeScriptEventExtractor):
            ex_nodes, ex_edges = extractor.extract(text, rel_path, file_node.id)
            for n in ex_nodes:
                if n.id in index:
                    index[n.id].metadata.update(n.metadata)
                else:
                    nodes.append(n)
                    index[n.id] = n
            edges.extend(ex_edges)
        return nodes, edges

    def _visit(self, node: Any, col: _Collector, scope: List[Tuple[str, str, str]], dynamic: List[int]) -> None:
        kind = node.type
        line = node.start_point[0] + 1
        child_scope = scope

        if kind == "import_statement":
            source = _string_value(node.child_by_field_name("source"))
            if source is not None:
                type_only = any(c.type == "type" for c in node.children) \
                    or _text(node).lstrip().startswith("import type")
                col.import_of(source, line, type_only)
        elif kind == "export_statement":
            source = _string_value(node.child_by_field_name("source"))
            if source is not None:
                col.import_of(source, line)
        elif kind == "call_expression":
            callee = node.child_by_field_name("function")
            args = node.child_by_field_name("arguments")
            if callee is not None and callee.type == "import":
                first = args.named_children[0] if args is not None and args.named_children else None
                value = _string_value(first)
                if value is not None:
                    col.import_of(value, line)
                else:
                    dynamic.append(line)
            elif callee is not None and callee.type == "identifier":
                name = _text(callee)
                if name == "require":
                    first = args.named_children[0] if args is not None and args.named_children else None
                    value = _string_value(first)
                    if value is not None:
                        col.import_of(value, line)
                    else:
                        dynamic.append(line)
                elif scope and scope[-1][2] == "function":
                    col.edge(Edge(source_id=scope[-1][1], target_id=f"func_call:{name}",
                                  edge_type=EdgeType.CALLS, provenance="inferred"))
                elif scope and scope[-1][2] == "callback":
                    col.deferred_calls += 1  # runs later, not as part of the enclosing function
        elif kind in ("class_declaration", "class", "abstract_class_declaration"):
            name_node = node.child_by_field_name("name")
            if name_node is not None:
                name = _text(name_node)
                class_id = f"class:{col.rel_path}:{name}"
                extends = self._extends(node)
                meta = {"extends": extends} if extends else {}
                col.node(Node(id=class_id, name=name, node_type=NodeType.CLASS, path=col.rel_path,
                              start_line=line, metadata=meta))
                child_scope = scope + [(name, class_id, "class")]
                if extends:
                    col.edge(Edge(source_id=class_id, target_id=f"type:{extends}",
                                  edge_type=EdgeType.INHERITS, provenance="inferred"))
        elif kind == "method_definition" and scope and scope[-1][2] == "class":
            name_node = node.child_by_field_name("name")
            if name_node is not None:
                child_scope = self._function(col, scope, _text(name_node), line, "method")
        elif kind in ("function_declaration", "generator_function_declaration"):
            name_node = node.child_by_field_name("name")
            if name_node is not None:
                child_scope = self._function(col, scope, _text(name_node), line, None)
        elif kind in _JS_FUNC_VALUES and scope and not self._is_bound(node):
            # Anonymous callback: its calls are deferred, so they are counted rather than
            # attributed to the enclosing function (avoids false call cycles).
            child_scope = scope + [(scope[-1][0], scope[-1][1], "callback")]
        elif kind == "variable_declarator":
            name_node = node.child_by_field_name("name")
            value = node.child_by_field_name("value")
            if name_node is not None and name_node.type == "identifier" and value is not None \
                    and value.type in _JS_FUNC_VALUES:
                style = "arrow" if value.type == "arrow_function" else None
                child_scope = self._function(col, scope, _text(name_node), line, style)

        for child in node.children:
            self._visit(child, col, child_scope, dynamic)

    @staticmethod
    def _is_bound(node: Any) -> bool:
        parent = node.parent
        return parent is not None and parent.type == "variable_declarator" \
            and parent.child_by_field_name("value") == node

    @staticmethod
    def _extends(node: Any) -> Optional[str]:
        for child in node.children:
            if child.type == "class_heritage":
                for part in child.children:
                    if part.type == "extends_clause":
                        value = part.child_by_field_name("value") or (
                            part.named_children[0] if part.named_children else None)
                        return _text(value) or None
                    if part.is_named:
                        return _text(part) or None
        return None

    @staticmethod
    def _function(col: _Collector, scope: List[Tuple[str, str, str]], name: str, line: int,
                  style: Optional[str]) -> List[Tuple[str, str, str]]:
        meta: Dict[str, Any] = {}
        if style:
            meta["style"] = style
        top = scope[-1] if scope else None
        edge_type = EdgeType.CONTAINS
        parent = None
        if top is not None and top[2] == "class":
            qualified, parent = f"{top[0]}.{name}", top[1]
        else:
            qualified = name
            if top is not None:  # nested: keep the plain name, qualify only on a collision
                if col.has_id(f"func:{col.rel_path}:{name}"):
                    qualified = f"{top[0]}.{name}"
                parent, edge_type = top[1], EdgeType.DEFINES
                meta["nested_in"] = top[0]
        func_id = f"func:{col.rel_path}:{qualified}"
        col.node(Node(id=func_id, name=name, node_type=NodeType.FUNCTION, path=col.rel_path,
                      start_line=line, metadata=meta), parent_id=parent, edge_type=edge_type)
        return scope + [(qualified, func_id, "function")]


# ----------------------------------------------------------------------- Go

class GrammarGoParser(BaseParser):
    """tree-sitter adapter for Go."""

    def can_parse(self, file_path: Path) -> bool:
        return file_path.suffix.lower() == ".go" and _build_parser(".go") is not None

    def parse(self, file_path: Path, workspace_root: Path) -> Tuple[List[Node], List[Edge]]:
        rel_path = str(file_path.relative_to(workspace_root))
        try:
            source = file_path.read_bytes()
        except OSError:
            return [], []
        root = _build_parser(".go").parse(source).root_node
        col = _Collector(rel_path)
        package = "main"
        for child in root.children:
            if child.type == "package_clause":
                ident = next((c for c in child.children if c.type == "package_identifier"), None)
                package = _text(ident) or package
        col.local_types = {_text(n.child_by_field_name("name")) for n in _walk(root)
                           if n.type == "type_spec" and n.child_by_field_name("name") is not None}
        self._visit(root, col, package, None)
        text = source.decode("utf-8", errors="replace")
        file_node = _file_node(rel_path, file_path, len(text.splitlines()), "go", "go",
                               _syntax_errors(root), {"package": package})
        return [file_node] + col.nodes, col.edges

    def _visit(self, node: Any, col: _Collector, package: str, current: Optional[str]) -> None:
        kind = node.type
        line = node.start_point[0] + 1
        next_current = current

        if kind == "import_spec":
            value = _string_value(node.child_by_field_name("path"))
            if value is not None:
                col.import_of(value, line)
        elif kind == "type_spec":
            name_node = node.child_by_field_name("name")
            type_node = node.child_by_field_name("type")
            if name_node is not None and type_node is not None and type_node.type in ("struct_type", "interface_type"):
                name = _text(name_node)
                col.node(Node(id=f"class:{col.rel_path}:{name}", name=name, node_type=NodeType.CLASS,
                              path=col.rel_path, start_line=line,
                              metadata={"kind": "struct" if type_node.type == "struct_type" else "interface",
                                        "package": package}))
        elif kind == "function_declaration":
            name_node = node.child_by_field_name("name")
            if name_node is not None:
                name = _text(name_node)
                func_id = f"func:{col.rel_path}:{name}"
                col.node(Node(id=func_id, name=name, node_type=NodeType.FUNCTION, path=col.rel_path,
                              start_line=line, metadata={"package": package}))
                next_current = func_id
        elif kind == "method_declaration":
            name_node = node.child_by_field_name("name")
            receiver = self._receiver(node.child_by_field_name("receiver"))
            if name_node is not None:
                name = _text(name_node)
                qualified = f"{receiver}.{name}" if receiver else name
                func_id = f"func:{col.rel_path}:{qualified}"
                class_id = f"class:{col.rel_path}:{receiver}"
                col.node(Node(id=func_id, name=name, node_type=NodeType.FUNCTION, path=col.rel_path,
                              start_line=line, metadata={"package": package, "receiver": receiver}),
                         parent_id=class_id if receiver and receiver in col.local_types else None)
                next_current = func_id
        elif kind == "call_expression" and current is not None:
            callee = node.child_by_field_name("function")
            if callee is not None and callee.type == "identifier":
                col.edge(Edge(source_id=current, target_id=f"func_call:{_text(callee)}",
                              edge_type=EdgeType.CALLS, provenance="inferred"))

        for child in node.children:
            self._visit(child, col, package, next_current)

    @staticmethod
    def _receiver(node: Any) -> str:
        if node is None:
            return ""
        for n in _walk(node):
            if n.type == "type_identifier":
                return _text(n)
        return ""

"""DEV-065: optional grammar-backed adapters, truthful capability reporting, fallbacks."""
import pytest

pytest.importorskip("tree_sitter")
pytest.importorskip("tree_sitter_javascript")
pytest.importorskip("tree_sitter_go")

from agtoosa.parser import ParserEngine
from agtoosa.parser import grammar_adapters as ga
from agtoosa.parser.capabilities import CAPABILITY_REGISTRY, CoverageTier, ParserBackend

JS = '''// function ghost() {}
const note = "function fake() {}";
import { a } from "./a";
const b = require("./b");
const dyn = require(name);
export * from "./c";
class Base {}
class Child extends Base {}
function outer() {
  function inner() { return helper(); }
  const arrow = () => inner();
  return arrow();
}
function helper() {}
'''
GO = '''package svc
import (
	"fmt"
	"os"
)
// func Ghost() {}
type A struct{}
type I interface{}
func (a *A) String() string { return fmt.Sprint(helper()) }
func (b B) String() string { return "" }
func helper() int { return 1 }
'''


def _parse(tmp_path, name, body, parser):
    f = tmp_path / name
    f.write_text(body)
    return parser.parse(f, tmp_path)


def test_js_ghosts_nested_imports_and_dynamic(tmp_path):
    nodes, edges = _parse(tmp_path, "m.js", JS, ga.GrammarJsTsParser())
    ids = {n.id for n in nodes}
    assert "func:m.js:ghost" not in ids and "func:m.js:fake" not in ids
    assert {"func:m.js:outer", "func:m.js:inner", "func:m.js:arrow", "func:m.js:helper"} <= ids
    assert {"import:m.js:./a", "import:m.js:./b", "import:m.js:./c"} <= ids
    assert not any(n.name == "name" for n in nodes if n.id.startswith("import:"))
    file_node = next(n for n in nodes if n.id == "file:m.js")
    assert file_node.metadata["backend"] == "tree_sitter"
    assert file_node.metadata["dynamic_import_lines"] == [5]
    assert any(e.target_id == "type:Base" for e in edges)
    assert any(e.source_id == "func:m.js:inner" and e.target_id == "func_call:helper" for e in edges)


def test_ts_type_only_import_and_malformed_source(tmp_path):
    p = ga.GrammarJsTsParser()
    nodes, edges = _parse(tmp_path, "t.ts", 'import type { T } from "./t";\nfunction ok(): void {}\nfunction broken( {\n', p)
    assert any(e.edge_type.name == "TYPE_DEPENDS_ON" for e in edges)
    file_node = next(n for n in nodes if n.id == "file:t.ts")
    assert file_node.metadata["syntax_errors"] >= 1
    assert "func:t.ts:ok" in {n.id for n in nodes}


def test_go_receivers_blocks_and_ghosts(tmp_path):
    nodes, edges = _parse(tmp_path, "s.go", GO, ga.GrammarGoParser())
    ids = {n.id for n in nodes}
    assert {"import:s.go:fmt", "import:s.go:os", "class:s.go:A", "class:s.go:I", "func:s.go:helper",
            "func:s.go:A.String", "func:s.go:B.String"} <= ids
    assert "func:s.go:Ghost" not in ids
    assert any(e.source_id == "func:s.go:A.String" and e.target_id == "func_call:helper" for e in edges)


def test_missing_grammar_falls_back_and_reports_truthfully(tmp_path, monkeypatch):
    monkeypatch.setattr(ga, "_build_parser", lambda suffix: None)
    f = tmp_path / "x.go"
    f.write_text("package x\nfunc F() {}\n")
    assert not ga.GrammarGoParser().can_parse(f)
    assert CAPABILITY_REGISTRY.effective("go").coverage_tier == CoverageTier.LIMITED_FALLBACK
    assert CAPABILITY_REGISTRY.effective("go").active_backend == ParserBackend.REGEX_FALLBACK


def test_effective_capability_follows_actual_adapters():
    go = CAPABILITY_REGISTRY.effective("go")
    assert go.coverage_tier == CoverageTier.GRAMMAR_BACKED and go.active_backend == ParserBackend.TREE_SITTER
    assert CAPABILITY_REGISTRY.get_capability("go").active_backend == ParserBackend.REGEX_FALLBACK  # declared baseline
    status = ga.effective_family_status("javascript_typescript")
    assert status["adapter_versions"]["tree-sitter"] != ""
    if status["fallback_extensions"]:
        assert CAPABILITY_REGISTRY.effective("javascript_typescript").coverage_tier != CoverageTier.GRAMMAR_BACKED


def test_engine_signature_changes_with_backend(tmp_path, monkeypatch):
    with_grammar = ParserEngine().parser_signature(tmp_path)
    monkeypatch.setattr(ga, "_build_parser", lambda suffix: None)
    assert ParserEngine().parser_signature(tmp_path) != with_grammar


def test_anonymous_callback_calls_are_deferred_not_attributed(tmp_path):
    src = "function a() { el.onclick = () => b(); }\nfunction b() { a(); }\n"
    nodes, edges = _parse(tmp_path, "c.js", src, ga.GrammarJsTsParser())
    assert not any(e.source_id == "func:c.js:a" and e.target_id == "func_call:b" for e in edges)
    assert any(e.source_id == "func:c.js:b" and e.target_id == "func_call:a" for e in edges)
    assert next(n for n in nodes if n.id == "file:c.js").metadata["deferred_callback_calls"] == 1

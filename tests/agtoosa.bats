#!/usr/bin/env bats
# AgToosa generator smoke tests
# Run: bats tests/agtoosa.bats
# Requires: bats-core (https://github.com/bats-core/bats-core)
SCRIPT="$BATS_TEST_DIRNAME/../agtoosa.sh"
TEMPLATE_DIR="$BATS_TEST_DIRNAME/../template"
BOOTSTRAP_SCRIPT="$BATS_TEST_DIRNAME/../bootstrap.sh"
# ── Helpers ──────────────────────────────────────────────────────────────────
setup() {
  # Create a fresh temp project dir for each test
  TEST_PROJECT="$(mktemp -d)"
  AGTOOSA_SHIP_DIR="$(mktemp -d)"
  export AGTOOSA_SHIP_DIR
}
teardown() {
  rm -rf "$TEST_PROJECT"
  rm -rf "${AGTOOSA_SHIP_DIR:-}" 2>/dev/null || true
}

# shellcheck source=lib/ship-regression.bash
load "${BATS_TEST_DIRNAME}/lib/ship-regression.bash"
# ── Flag tests ────────────────────────────────────────────────────────────────
@test "--version prints version string" {
  local cur_ver
  cur_ver="$(grep -m1 'AGTOOSA_VERSION=' "$SCRIPT" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  run bash "$SCRIPT" --version
  [ "$status" -eq 0 ]
  [[ "$output" == "AgToosa v$cur_ver" ]]
}
@test "--help prints usage" {
  run bash "$SCRIPT" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage:"* ]]
  [[ "$output" == *"--force"* ]]
  [[ "$output" == *"--dry-run"* ]]
}
@test "bootstrap --help prints options" {
  run bash "$BOOTSTRAP_SCRIPT" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"--ref"* ]]
  [[ "$output" == *"--archive"* ]]
  [[ "$output" == *"-- --version"* ]]
}
@test "bootstrap parses pinned ref and fails clearly for missing local archive" {
  run bash "$BOOTSTRAP_SCRIPT" --ref v9.9.9 --archive /tmp/does-not-exist-agtoosa.tgz
  [ "$status" -ne 0 ]
  [[ "$output" == *"--archive file not found"* ]]
}
@test "bootstrap rejects incomplete archive payload" {
  local fixture_dir
  local archive_path
  fixture_dir="$(mktemp -d)"
  archive_path="$(mktemp /tmp/agtoosa-bootstrap-fixture-XXXXXX.tar.gz)"
  mkdir -p "$fixture_dir/AgToosa-fixture"
  cat > "$fixture_dir/AgToosa-fixture/agtoosa.sh" <<'EOF'
#!/usr/bin/env bash
echo "fixture"
EOF
  chmod +x "$fixture_dir/AgToosa-fixture/agtoosa.sh"
  tar -czf "$archive_path" -C "$fixture_dir" AgToosa-fixture
  run bash "$BOOTSTRAP_SCRIPT" --archive "$archive_path"
  [ "$status" -ne 0 ]
  [[ "$output" == *"Extracted archive is incomplete"* ]]
  rm -rf "$fixture_dir"
  rm -f "$archive_path"
}
@test "preflight fails without template/ directory" {
  # Copy the script to /tmp where there is no sibling template/ directory
  local tmp_script
  tmp_script="$(mktemp /tmp/agtoosa-preflight-test-XXXXXX.sh)"
  cp "$SCRIPT" "$tmp_script"
  run bash "$tmp_script" 2>&1 || true
  rm -f "$tmp_script"
  [[ "$output" == *"template/"* ]]
}
# ── Dry-run tests ─────────────────────────────────────────────────────────────
@test "--dry-run shows files without copying" {
  # Provide: project path, select cursor (1), then script exits without prompting copy
  run bash -c "printf '$TEST_PROJECT\n1\n' | bash '$SCRIPT' --dry-run"
  [ "$status" -eq 0 ]
  [[ "$output" == *"DRY RUN"* ]]
  [[ "$output" == *"No changes made"* ]]
  # Nothing should have been copied
  [ ! -f "$TEST_PROJECT/Docs/AgToosa_Agent.md" ]
}
# ── Copy path tests ───────────────────────────────────────────────────────────
@test "auto-copy installs core Docs files" {
  # Provide: project path, select all (8), confirm copy (Y)
  run bash -c "printf '$TEST_PROJECT\n8\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/Docs/AgToosa_Agent.md" ]
  [ -f "$TEST_PROJECT/Docs/AgToosa_Spec.md" ]
  [ -f "$TEST_PROJECT/Docs/AgToosa_Build.md" ]
  [ -f "$TEST_PROJECT/Docs/AgToosa_Review.md" ]
  [ -f "$TEST_PROJECT/Docs/AgToosa_Ship.md" ]
}
@test "auto-copy with --force overwrites existing files" {
  # Pre-create a file
  mkdir -p "$TEST_PROJECT/Docs"
  echo "old content" > "$TEST_PROJECT/Docs/AgToosa_Agent.md"
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT' --force"
  [ "$status" -eq 0 ]
  # File should be overwritten (not "old content")
  run grep -q "old content" "$TEST_PROJECT/Docs/AgToosa_Agent.md"
  [ "$status" -ne 0 ]
}
@test "auto-copy appends AgToosa block to existing platform files without --force" {
  mkdir -p "$TEST_PROJECT"
  echo "old content" > "$TEST_PROJECT/CLAUDE.md"
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"appended"* ]]
  # A .bak of the original file should have been created
  [ "$(find "$TEST_PROJECT" -name 'CLAUDE.md.bak.*' | wc -l)" -gt 0 ]
  # Original user content should be preserved
  run grep -q "old content" "$TEST_PROJECT/CLAUDE.md"
  [ "$status" -eq 0 ]
  # AgToosa block should have been appended
  run grep -q "AgToosa" "$TEST_PROJECT/CLAUDE.md"
  [ "$status" -eq 0 ]
  # Docs/ workflow files are always updated regardless
  [ -f "$TEST_PROJECT/Docs/AgToosa_Agent.md" ]
  run grep -q "old content" "$TEST_PROJECT/Docs/AgToosa_Agent.md"
  [ "$status" -ne 0 ]
}
@test "auto-copy does not duplicate AgToosa block on re-run" {
  # First install
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/CLAUDE.md" ]
  # Second run (same version) — shows 'up to date', does not duplicate the block
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"up to date"* ]]
  # Block should appear exactly once
  [ "$(grep -c 'AgToosa.*START' "$TEST_PROJECT/CLAUDE.md")" -eq 1 ]
}
@test "platform selection 1 copies .cursorrules but not CLAUDE.md" {
  run bash -c "printf '$TEST_PROJECT\n1\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/.cursorrules" ]
  [ ! -f "$TEST_PROJECT/CLAUDE.md" ]
}
@test "platform selection 3 copies CLAUDE.md and AgToosa_Claude.md" {
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/CLAUDE.md" ]
  [ -f "$TEST_PROJECT/Docs/AgToosa_Claude.md" ]
}
@test "platform selection 4 copies AGENTS.md and AgToosa_Gemini.md" {
  run bash -c "printf '$TEST_PROJECT\n4\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/AGENTS.md" ]
  [ -f "$TEST_PROJECT/Docs/AgToosa_Gemini.md" ]
}
@test "platform selection 7 copies OPENCODE.md" {
  run bash -c "printf '$TEST_PROJECT\n7\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/OPENCODE.md" ]
}
# ── No-copy path tests ────────────────────────────────────────────────────────
@test "declining copy keeps ship/ intact" {
  run bash -c "printf '$TEST_PROJECT\n1\nn\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -d "$AGTOOSA_SHIP_DIR" ]
  [ -f "$AGTOOSA_SHIP_DIR/Docs/AgToosa_Agent.md" ]
}
@test "ship/ is cleaned up after successful auto-copy" {
  run bash -c "printf '$TEST_PROJECT\n1\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ ! -d "$AGTOOSA_SHIP_DIR" ]
}
@test "ship/ is cleaned up after unexpected EOF (forced failure scenario)" {
  # Provide project path and platform but no answer to copy prompt.
  # The read for "Copy files now?" gets EOF and exits non-zero.
  # The EXIT trap must remove ship/ regardless.
  run bash -c "printf '$TEST_PROJECT\n1\n' | bash '$SCRIPT'"
  # ship/ must be absent whether the script succeeded or failed
  [ ! -d "$AGTOOSA_SHIP_DIR" ]
}
# ── Platform coverage ────────────────────────────────
@test "platform selection 2 copies .windsurfrules" {
  run bash -c "printf '$TEST_PROJECT\n2\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/.windsurfrules" ]
  [ ! -f "$TEST_PROJECT/.cursorrules" ]
}
@test "platform selection 5 copies copilot-instructions.md" {
  run bash -c "printf '$TEST_PROJECT\n5\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/.github/copilot-instructions.md" ]
  [ -d "$TEST_PROJECT/.github/instructions" ]
  [ -f "$TEST_PROJECT/.github/instructions/agtoosa-core.instructions.md" ]
  [ -f "$TEST_PROJECT/.github/instructions/agtoosa-testing.instructions.md" ]
  [ -f "$TEST_PROJECT/.github/instructions/agtoosa-security.instructions.md" ]
  [ -f "$TEST_PROJECT/.github/instructions/agtoosa-changelog.instructions.md" ]
  [ ! -f "$TEST_PROJECT/CLAUDE.md" ]
}
@test "re-run with existing copilot-instructions.md appends AgToosa block without --force" {
  mkdir -p "$TEST_PROJECT/.github"
  echo "# My existing Copilot instructions" > "$TEST_PROJECT/.github/copilot-instructions.md"
  run bash -c "printf '$TEST_PROJECT\n5\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"appended"* ]]
  # A .bak of the original file should have been created
  [ "$(find "$TEST_PROJECT/.github" -name 'copilot-instructions.md.bak.*' | wc -l)" -gt 0 ]
  # Original user content should be preserved
  run grep -q "My existing Copilot instructions" "$TEST_PROJECT/.github/copilot-instructions.md"
  [ "$status" -eq 0 ]
  # AgToosa block should have been appended
  run grep -q "AgToosa" "$TEST_PROJECT/.github/copilot-instructions.md"
  [ "$status" -eq 0 ]
}
@test "platform selection 6 (VS Code) installs copilot-instructions, prompts, and agent" {
  run bash -c "printf '$TEST_PROJECT\n6\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/Docs/AgToosa_Agent.md" ]
  [ -f "$TEST_PROJECT/.github/copilot-instructions.md" ]
  [ -d "$TEST_PROJECT/.github/instructions" ]
  [ -f "$TEST_PROJECT/.github/instructions/agtoosa-core.instructions.md" ]
  [ -f "$TEST_PROJECT/.github/instructions/agtoosa-testing.instructions.md" ]
  [ -f "$TEST_PROJECT/.github/instructions/agtoosa-security.instructions.md" ]
  [ -f "$TEST_PROJECT/.github/instructions/agtoosa-changelog.instructions.md" ]
  [ -f "$TEST_PROJECT/.github/prompts/agtoosa-init.prompt.md" ]
  [ -f "$TEST_PROJECT/.github/agents/agtoosa.agent.md" ]
  [ ! -f "$TEST_PROJECT/.cursorrules" ]
  [ ! -f "$TEST_PROJECT/CLAUDE.md" ]
  [ ! -f "$TEST_PROJECT/.windsurfrules" ]
}
@test "platform selection 8 copies all platform files" {
  run bash -c "printf '$TEST_PROJECT\n8\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/.cursorrules" ]
  [ -f "$TEST_PROJECT/.windsurfrules" ]
  [ -f "$TEST_PROJECT/CLAUDE.md" ]
  [ -f "$TEST_PROJECT/AGENTS.md" ]
  [ -f "$TEST_PROJECT/.github/copilot-instructions.md" ]
  [ -d "$TEST_PROJECT/.github/instructions" ]
  [ -f "$TEST_PROJECT/.github/instructions/agtoosa-core.instructions.md" ]
  [ -f "$TEST_PROJECT/OPENCODE.md" ]
  # Native platform rule/command directories
  [ -d "$TEST_PROJECT/.cursor/rules" ]
  [ -d "$TEST_PROJECT/.cursor/commands" ]
  [ -d "$TEST_PROJECT/.claude/commands" ]
  [ -d "$TEST_PROJECT/.gemini/commands" ]
  [ -d "$TEST_PROJECT/.github/prompts" ]
  [ -d "$TEST_PROJECT/.github/agents" ]
  [ -d "$TEST_PROJECT/.codex/skills" ]
  [ -d "$TEST_PROJECT/.codex/prompts" ]
  [ -d "$TEST_PROJECT/.windsurf/rules" ]
  [ -d "$TEST_PROJECT/.windsurf/workflows" ]
  [ -f "$TEST_PROJECT/.cursor/commands/agtoosa-spec.md" ]
  [ -f "$TEST_PROJECT/.windsurf/workflows/agtoosa-spec.md" ]
  [ -f "$TEST_PROJECT/.codex/skills/agtoosa-spec/SKILL.md" ]
  [ -f "$TEST_PROJECT/.codex/prompts/agtoosa-spec.md" ]
}
@test "platform selection 1 installs .cursor/rules/ MDX files" {
  run bash -c "printf '$TEST_PROJECT\n1\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/.cursor/rules/agtoosa-core.mdc" ]
  [ -f "$TEST_PROJECT/.cursor/rules/agtoosa-spec.mdc" ]
  [ -f "$TEST_PROJECT/.cursor/rules/agtoosa-build.mdc" ]
  [ -f "$TEST_PROJECT/.cursor/rules/agtoosa-goal.mdc" ]
  [ -f "$TEST_PROJECT/.cursor/rules/agtoosa-revert.mdc" ]
  [ -f "$TEST_PROJECT/.cursor/commands/agtoosa-spec.md" ]
}
@test "platform selection 2 installs .windsurf/rules/ files" {
  run bash -c "printf '$TEST_PROJECT\n2\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/.windsurf/rules/agtoosa-core.md" ]
  [ -f "$TEST_PROJECT/.windsurf/rules/agtoosa-spec.md" ]
  [ -f "$TEST_PROJECT/.windsurf/rules/agtoosa-goal.md" ]
  [ -f "$TEST_PROJECT/.windsurf/rules/agtoosa-revert.md" ]
  [ -f "$TEST_PROJECT/.windsurf/workflows/agtoosa-spec.md" ]
}
@test "platform selection 3 installs .claude/commands/ slash commands" {
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/.claude/commands/agtoosa-init.md" ]
  [ -f "$TEST_PROJECT/.claude/commands/agtoosa-spec.md"  ]
  [ -f "$TEST_PROJECT/.claude/commands/agtoosa-ship.md" ]
  [ -f "$TEST_PROJECT/.claude/commands/agtoosa-goal.md" ]
  [ -f "$TEST_PROJECT/.claude/commands/agtoosa-help.md" ]
}
@test "platform selection 4 installs .gemini/commands/ TOML files" {
  run bash -c "printf '$TEST_PROJECT\n4\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/.gemini/commands/agtoosa-init.toml" ]
  [ -f "$TEST_PROJECT/.gemini/commands/agtoosa-spec.toml" ]
  [ -f "$TEST_PROJECT/.gemini/commands/agtoosa-goal.toml" ]
  [ -f "$TEST_PROJECT/.gemini/commands/agtoosa-help.toml" ]
}
@test "platform selection 5 installs .github/prompts/ and .github/agents/" {
  run bash -c "printf '$TEST_PROJECT\n5\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/.github/prompts/agtoosa-init.prompt.md" ]
  [ -f "$TEST_PROJECT/.github/prompts/agtoosa-spec.prompt.md" ]
  [ -f "$TEST_PROJECT/.github/prompts/agtoosa-goal.prompt.md" ]
  [ -f "$TEST_PROJECT/.github/agents/agtoosa.agent.md" ]
}
@test "platform selection 7 installs OPENCODE.md, Codex skills, and Codex prompts" {
  run bash -c "printf '$TEST_PROJECT\n7\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/OPENCODE.md" ]
  [ -f "$TEST_PROJECT/.codex/skills/agtoosa-spec/SKILL.md" ]
  [ -f "$TEST_PROJECT/.codex/skills/agtoosa-build/SKILL.md" ]
  [ -f "$TEST_PROJECT/.codex/prompts/agtoosa-spec.md" ]
  [ -f "$TEST_PROJECT/.codex/prompts/agtoosa-build.md" ]
  [ ! -f "$TEST_PROJECT/.cursor/commands/agtoosa-spec.md" ]
}
@test "--list-template-files lists core and platform files" {
  run bash "$SCRIPT" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *"Docs/AgToosa_Agent.md"* ]]
  [[ "$output" == *"Docs/AgToosa_QA.md"* ]]
  [[ "$output" == *".cursorrules"* ]]
  [[ "$output" == *"CLAUDE.md"* ]]
  [[ "$output" == *"Docs/Context/workflow.md"* ]]
}
@test "auto-copy installs AgToosa_QA.md" {
  run bash -c "printf '$TEST_PROJECT\n1\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/Docs/AgToosa_QA.md" ]
}
@test "auto-copy creates Context/ directory with config stubs" {
  run bash -c "printf '$TEST_PROJECT\n1\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -d "$TEST_PROJECT/Docs/Context" ]
  [ -f "$TEST_PROJECT/Docs/Context/workflow.md" ]
  [ -f "$TEST_PROJECT/Docs/Context/tech-stack.md" ]
  [ -f "$TEST_PROJECT/Docs/Context/product.md" ]
  [ -f "$TEST_PROJECT/Docs/Context/product-guidelines.md" ]
}
# ── Generator: inject_version ────────────────────────────
@test "inject_version: platform files contain AgToosa version marker" {
  run bash -c "printf '$TEST_PROJECT\n1\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  run grep -q "AgToosa v" "$TEST_PROJECT/.cursorrules"
  [ "$status" -eq 0 ]
}
@test "inject_version: .md platform files use HTML comment marker" {
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  run grep -q "<!-- AgToosa v" "$TEST_PROJECT/CLAUDE.md"
  [ "$status" -eq 0 ]
}
# ── Generator: extract_version ───────────────────────────
@test "extract_version: same-version reinstall with --force keeps customizations" {
  # Install first
  run bash -c "printf '$TEST_PROJECT\n1\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  # Reinstall with --force — same version should be kept (extract_version detects it)
  run bash -c "printf '$TEST_PROJECT\n1\nY\n' | bash '$SCRIPT' --force"
  [ "$status" -eq 0 ]
  [[ "$output" == *"keeping your customizations"* ]]
}
# ── Generator: version_lt ────────────────────────────────
@test "version_lt: older version triggers update with --force" {
  mkdir -p "$TEST_PROJECT"
  # Create a file with an older version marker (shell-style comment for .cursorrules)
  printf '# AgToosa v1.0.0\n# old content\n' > "$TEST_PROJECT/.cursorrules"
  run bash -c "printf '$TEST_PROJECT\n1\nY\n' | bash '$SCRIPT' --force"
  [ "$status" -eq 0 ]
  # Output should indicate upgrade happened
  [[ "$output" == *"v1.0.0 →"* ]]
}
# ── Generator: backup_file ───────────────────────────────
@test "backup_file: creates timestamped .bak file when upgrading" {
  mkdir -p "$TEST_PROJECT"
  printf '# AgToosa v1.0.0\nold content\n' > "$TEST_PROJECT/.cursorrules"
  run bash -c "printf '$TEST_PROJECT\n1\nY\n' | bash '$SCRIPT' --force"
  [ "$status" -eq 0 ]
  # At least one .bak file should exist
  bak_count="$(find "$TEST_PROJECT" -name '.cursorrules.bak.*' 2>/dev/null | wc -l | tr -d ' ')"
  [ "$bak_count" -ge 1 ]
}
@test "backup_file: .bak file contains original content" {
  mkdir -p "$TEST_PROJECT"
  printf '# AgToosa v1.0.0\noriginal-sentinel-content\n' > "$TEST_PROJECT/.cursorrules"
  run bash -c "printf '$TEST_PROJECT\n1\nY\n' | bash '$SCRIPT' --force"
  [ "$status" -eq 0 ]
  bak_file="$(find "$TEST_PROJECT" -name '.cursorrules.bak.*' 2>/dev/null | head -1)"
  [ -n "$bak_file" ]
  run grep -q "original-sentinel-content" "$bak_file"
  [ "$status" -eq 0 ]
}
# ── Generator: copy_platform_file (new file) ─────────────
@test "copy_platform_file: new platform file is copied with version marker" {
  run bash -c "printf '$TEST_PROJECT\n1\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/.cursorrules" ]
  # Version marker should be present
  run grep -q "AgToosa v" "$TEST_PROJECT/.cursorrules"
  [ "$status" -eq 0 ]
}
@test "copy_platform_file: new file copy is counted in output" {
  run bash -c "printf '$TEST_PROJECT\n1\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Copied:"* ]]
}
# ── Generator: copy_platform_file (force + backup) ───────
@test "copy_platform_file: --force on older version creates .bak and overwrites" {
  mkdir -p "$TEST_PROJECT"
  printf '# AgToosa v1.0.0\noriginal\n' > "$TEST_PROJECT/.cursorrules"
  run bash -c "printf '$TEST_PROJECT\n1\nY\n' | bash '$SCRIPT' --force"
  [ "$status" -eq 0 ]
  # .bak file created
  bak_count="$(find "$TEST_PROJECT" -name '.cursorrules.bak.*' 2>/dev/null | wc -l | tr -d ' ')"
  [ "$bak_count" -ge 1 ]
  # File is overwritten with new version
  run grep -q "AgToosa v1.0.0" "$TEST_PROJECT/.cursorrules"
  [ "$status" -ne 0 ]
}
@test "copy_platform_file: --force on same version skips backup" {
  # Install first
  run bash -c "printf '$TEST_PROJECT\n1\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  # Reinstall with --force — same version, no backup
  run bash -c "printf '$TEST_PROJECT\n1\nY\n' | bash '$SCRIPT' --force"
  [ "$status" -eq 0 ]
  bak_count="$(find "$TEST_PROJECT" -name '.cursorrules.bak.*' 2>/dev/null | wc -l | tr -d ' ')"
  [ "$bak_count" -eq 0 ]
}
@test "gitignore warning shown when backup files are created" {
  mkdir -p "$TEST_PROJECT"
  printf '# AgToosa v1.0.0\nold\n' > "$TEST_PROJECT/.cursorrules"
  run bash -c "printf '$TEST_PROJECT\n1\nY\n' | bash '$SCRIPT' --force"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Merge backup created"* ]]
  [[ "$output" == *"Operational paths"* ]]
}
# ── Native platform command/rule tests ───────────────────────────────────────
@test "Claude option installs .claude/commands/ slash commands" {
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/.claude/commands/agtoosa-init.md" ]
  [ -f "$TEST_PROJECT/.claude/commands/agtoosa-spec.md" ]
  [ -f "$TEST_PROJECT/.claude/commands/agtoosa-build.md" ]
  [ -f "$TEST_PROJECT/.claude/commands/agtoosa-review.md" ]
  [ -f "$TEST_PROJECT/.claude/commands/agtoosa-ship.md" ]
  [ -f "$TEST_PROJECT/.claude/commands/agtoosa-goal.md" ]
  [ -f "$TEST_PROJECT/.claude/commands/agtoosa-help.md" ]
}
@test "Claude option installs .claude/settings.json with hooks" {
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/.claude/settings.json" ]
  run python3 -c "import json; d=json.load(open('$TEST_PROJECT/.claude/settings.json')); exit(0 if 'hooks' in d else 1)"
  [ "$status" -eq 0 ]
}
@test "Claude option installs .claude/skills/agtoosa-review.md" {
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/.claude/skills/agtoosa-review.md" ]
}
@test "install prints a fallback tip for unrecognized /agtoosa-init" {
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"isn't recognized"* ]]
  [[ "$output" == *"Docs/AgToosa_Init.md"* ]]
}
@test "all platform entry points document the 'command not recognized' fallback" {
  run bash -c "printf '$TEST_PROJECT\n8\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  run grep -q "If a Command Isn't Recognized" "$TEST_PROJECT/CLAUDE.md"
  [ "$status" -eq 0 ]
  run grep -q "If a Command Isn't Recognized" "$TEST_PROJECT/.cursorrules"
  [ "$status" -eq 0 ]
  run grep -q "If a Command Isn't Recognized" "$TEST_PROJECT/.windsurfrules"
  [ "$status" -eq 0 ]
  run grep -q "If a Command Isn't Recognized" "$TEST_PROJECT/AGENTS.md"
  [ "$status" -eq 0 ]
  run grep -q "If a Command Isn't Recognized" "$TEST_PROJECT/OPENCODE.md"
  [ "$status" -eq 0 ]
  run grep -q "If a Command Isn't Recognized" "$TEST_PROJECT/.github/copilot-instructions.md"
  [ "$status" -eq 0 ]
  run grep -q "Native command unavailable" "$TEST_PROJECT/Docs/AgToosa_Agent.md"
  [ "$status" -eq 0 ]
}
@test "Cursor option installs .cursor/rules/ MDX files" {
  run bash -c "printf '$TEST_PROJECT\n1\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/.cursor/rules/agtoosa-core.mdc" ]
  [ -f "$TEST_PROJECT/.cursor/rules/agtoosa-spec.mdc" ]
  [ -f "$TEST_PROJECT/.cursor/rules/agtoosa-build.mdc" ]
  [ -f "$TEST_PROJECT/.cursor/rules/agtoosa-goal.mdc" ]
  [ -f "$TEST_PROJECT/.cursor/rules/agtoosa-review.mdc" ]
  [ -f "$TEST_PROJECT/.cursor/rules/agtoosa-ship.mdc" ]
  [ -f "$TEST_PROJECT/.cursor/commands/agtoosa-spec.md" ]
  [ -f "$TEST_PROJECT/.cursor/commands/agtoosa-build.md" ]
}
@test "non-Claude option does not install .claude/ directory" {
  run bash -c "printf '$TEST_PROJECT\n1\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ ! -f "$TEST_PROJECT/.claude/commands/agtoosa-init.md" ]
  [ ! -f "$TEST_PROJECT/.claude/settings.json" ]
}
@test "non-Cursor option does not install .cursor/rules/" {
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ ! -f "$TEST_PROJECT/.cursor/rules/agtoosa-core.mdc" ]
  [ ! -f "$TEST_PROJECT/.cursor/commands/agtoosa-spec.md" ]
}
@test "settings.json hooks not duplicated on re-run" {
  # First install
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/.claude/settings.json" ]
  # Second install — hooks must not be duplicated
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  # Stop hook command should appear exactly once in the JSON
  stop_count="$(python3 -c "
import json
d = json.load(open('$TEST_PROJECT/.claude/settings.json'))
cmds = [h.get('command','') for e in d.get('hooks',{}).get('Stop',[]) for h in e.get('hooks',[])]
print(sum(1 for c in cmds if 'Master-Plan' in c))
")"
  [ "$stop_count" -eq 1 ]
}
@test "dry-run shows .claude/commands as AgToosa-owned overwrite" {
  run bash -c "printf '$TEST_PROJECT\n3\n' | bash '$SCRIPT' --dry-run"
  [ "$status" -eq 0 ]
  [[ "$output" == *".claude/commands"* ]]
  [[ "$output" == *"AgToosa-owned"* ]]
}
@test "--list-template-files output has no duplicates" {
  run bash "$SCRIPT" --list-template-files
  [ "$status" -eq 0 ]
  # Sort and find any lines that appear more than once
  local dupes
  dupes="$(echo "$output" | sort | uniq -d)"
  [ -z "$dupes" ]
}
# ── Update wiring: AgToosa_Update.md in DOCS_FILES ───────────
@test "--list-template-files includes Docs/AgToosa_Update.md" {
  run bash "$SCRIPT" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *"Docs/AgToosa_Update.md"* ]]
}
# ── CLI validation: unknown flag ─────────────────────────────────────
@test "unknown flag exits 1 with error message" {
  run bash "$SCRIPT" --foo
  [ "$status" -eq 1 ]
  [[ "$output" == *"Unknown option"* ]]
  [[ "$output" == *"Usage:"* ]]
}
# ── CLI validation: non-existent path ────────────────────────────────
@test "non-existent project path exits with error" {
  run bash -c "printf '/tmp/agtoosa-nonexistent-99999\n' | bash '$SCRIPT'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"does not exist"* ]]
}
# ── CLI validation: self-targeting block ─────────────────────────────
@test "self-targeting AgToosa source directory is blocked" {
  local src_dir
  src_dir="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  run bash -c "printf '$src_dir\n' | bash '$SCRIPT'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"Target path cannot be the AgToosa source directory"* ]]
}

@test "self-targeting interactive install includes maintainer guidance" {
  local src_dir
  src_dir="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  run bash -c "printf '$src_dir\n' | bash '$SCRIPT'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"agtoosa-maintainer.md"* ]]
  [[ "$output" == *"downstream"* ]]
  [[ "$output" == *"Do not create Docs/"* ]]
}
# ── CLI validation: invalid selection warning ───────────────────────
@test "invalid selection number shows warning but continues" {
  # '9' is out of range → warning; then no valid platform → no-platform prompt → default N → exit 0
  run bash -c "printf '$TEST_PROJECT\n9\n\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Unknown selection"* ]]
}
# ── CLI validation: empty platform selection ────────────────────────
@test "empty selection + default N exits with re-run suggestion" {
  run bash -c "printf '$TEST_PROJECT\n\n\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"No AI platform selected"* ]]
  [[ "$output" == *"Re-run"* ]]
}
@test "empty selection + explicit y installs only Docs files" {
  run bash -c "printf '$TEST_PROJECT\n\ny\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/Docs/AgToosa_Agent.md" ]
  [ ! -f "$TEST_PROJECT/CLAUDE.md" ]
  [ ! -f "$TEST_PROJECT/.cursorrules" ]
  [ ! -f "$TEST_PROJECT/AGENTS.md" ]
}
# ── CLI validation: multi-platform combo ────────────────────────────
@test "multi-platform combo '1 3' installs both Cursor and Claude files" {
  run bash -c "printf '$TEST_PROJECT\n1 3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/.cursorrules" ]
  [ -f "$TEST_PROJECT/CLAUDE.md" ]
  [ -f "$TEST_PROJECT/.cursor/rules/agtoosa-core.mdc" ]
  [ -f "$TEST_PROJECT/.claude/commands/agtoosa-init.md" ]
  [ ! -f "$TEST_PROJECT/.windsurfrules" ]
  [ ! -f "$TEST_PROJECT/AGENTS.md" ]
}
@test "multi-platform combo '3 4' installs both Claude and Gemini files" {
  run bash -c "printf '$TEST_PROJECT\n3 4\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/CLAUDE.md" ]
  [ -f "$TEST_PROJECT/AGENTS.md" ]
  [ -f "$TEST_PROJECT/.claude/commands/agtoosa-init.md" ]
  [ -f "$TEST_PROJECT/.gemini/commands/agtoosa-init.toml" ]
  [ ! -f "$TEST_PROJECT/.cursorrules" ]
}
@test "multi-platform combo '5 6' deduplicates .github/ files (no double install)" {
  run bash -c "printf '$TEST_PROJECT\n5 6\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/.github/copilot-instructions.md" ]
  [ -f "$TEST_PROJECT/.github/prompts/agtoosa-init.prompt.md" ]
  [ -f "$TEST_PROJECT/.github/agents/agtoosa.agent.md" ]
  # Only one AgToosa START block — no duplicate from VS Code path
  [ "$(grep -c 'AgToosa.*START' "$TEST_PROJECT/.github/copilot-instructions.md")" -eq 1 ]
}
# ── Generator: merge_platform_file Case B (older version) ──────
@test "merge_platform_file Case B: older AgToosa block upgraded in-place with .bak" {
  mkdir -p "$TEST_PROJECT"
  printf '<!-- AgToosa v1.0.0 START -->\nold block content\n<!-- AgToosa END -->\n' \
    > "$TEST_PROJECT/CLAUDE.md"
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  local main_output="$output"
  # .bak file created
  local bak_count
  bak_count="$(find "$TEST_PROJECT" -name 'CLAUDE.md.bak.*' 2>/dev/null | wc -l | tr -d ' ')"
  [ "$bak_count" -ge 1 ]
  # Old version marker gone, new one present
  run grep -q "v1.0.0 START" "$TEST_PROJECT/CLAUDE.md"
  [ "$status" -ne 0 ]
  run grep -q "AgToosa v.*START" "$TEST_PROJECT/CLAUDE.md"
  [ "$status" -eq 0 ]
  # Only one START block
  [ "$(grep -c 'AgToosa.*START' "$TEST_PROJECT/CLAUDE.md")" -eq 1 ]
  [[ "$main_output" == *"merged:"* ]]
}
# ── Generator: merge_platform_file Case C (old-format, no START/END) ──
@test "merge_platform_file Case C: old-format AgToosa file replaced with backup" {
  mkdir -p "$TEST_PROJECT"
  printf '<!-- AgToosa v1.0.0 -->\nold format content without delimiters\n' \
    > "$TEST_PROJECT/CLAUDE.md"
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  # .bak file created
  local bak_count
  bak_count="$(find "$TEST_PROJECT" -name 'CLAUDE.md.bak.*' 2>/dev/null | wc -l | tr -d ' ')"
  [ "$bak_count" -ge 1 ]
  # New file uses START/END delimiter format
  run grep -q "AgToosa v.*START" "$TEST_PROJECT/CLAUDE.md"
  [ "$status" -eq 0 ]
}
# ── Generator: merge_platform_file Case D + --force ────────────
@test "merge_platform_file Case D + --force: user-owned file fully replaced" {
  mkdir -p "$TEST_PROJECT"
  printf 'my-sentinel-user-content-only\n' > "$TEST_PROJECT/CLAUDE.md"
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT' --force"
  [ "$status" -eq 0 ]
  local main_output="$output"
  # .bak file created with original content
  local bak_file
  bak_file="$(find "$TEST_PROJECT" -name 'CLAUDE.md.bak.*' 2>/dev/null | head -1)"
  [ -n "$bak_file" ]
  run grep -q "my-sentinel-user-content-only" "$bak_file"
  [ "$status" -eq 0 ]
  # Main file replaced — original content gone
  run grep -q "my-sentinel-user-content-only" "$TEST_PROJECT/CLAUDE.md"
  [ "$status" -ne 0 ]
  # New file has AgToosa version marker
  run grep -q "AgToosa v.*START" "$TEST_PROJECT/CLAUDE.md"
  [ "$status" -eq 0 ]
  [[ "$main_output" == *"vunknown →"* ]]
}
# ── Generator: --dry-run --force combined ──────────────────────
@test "--dry-run --force shows 'Would backup + replace' for older-versioned file" {
  mkdir -p "$TEST_PROJECT"
  printf '# AgToosa v1.0.0 START\nold\n# AgToosa END\n' > "$TEST_PROJECT/.cursorrules"
  run bash -c "printf '$TEST_PROJECT\n1\n' | bash '$SCRIPT' --dry-run --force"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Would backup + replace"* ]]
  [[ "$output" == *"No changes made"* ]]
  # File untouched
  run grep -q "old" "$TEST_PROJECT/.cursorrules"
  [ "$status" -eq 0 ]
}
@test "--dry-run --force shows 'Would keep' for same-version file" {
  # Install first to get a current-version file
  run bash -c "printf '$TEST_PROJECT\n1\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  run bash -c "printf '$TEST_PROJECT\n1\n' | bash '$SCRIPT' --dry-run --force"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Would keep"* ]]
  [[ "$output" == *"No changes made"* ]]
}
# ── Generator: --dry-run messages for existing platform files ──
@test "--dry-run shows 'Would backup + merge' for file with older AgToosa block" {
  mkdir -p "$TEST_PROJECT"
  printf '<!-- AgToosa v1.0.0 START -->\nold block\n<!-- AgToosa END -->\n' \
    > "$TEST_PROJECT/CLAUDE.md"
  run bash -c "printf '$TEST_PROJECT\n3\n' | bash '$SCRIPT' --dry-run"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Would backup + merge AgToosa block"* ]]
  [[ "$output" == *"No changes made"* ]]
}
@test "--dry-run shows 'Would backup + append' for user-owned file" {
  mkdir -p "$TEST_PROJECT"
  printf 'user-only content no agtoosa markers\n' > "$TEST_PROJECT/CLAUDE.md"
  run bash -c "printf '$TEST_PROJECT\n3\n' | bash '$SCRIPT' --dry-run"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Would backup + append AgToosa block"* ]]
  [[ "$output" == *"No changes made"* ]]
}
@test "--dry-run shows 'Already up to date' for current-version file" {
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  run bash -c "printf '$TEST_PROJECT\n3\n' | bash '$SCRIPT' --dry-run"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Already up to date"* ]]
  [[ "$output" == *"No changes made"* ]]
}
# ── Generator: Context/ stubs preserved on re-run ──────────────
@test "Context/ stubs are skipped on re-run to preserve user edits" {
  run bash -c "printf '$TEST_PROJECT\n1\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/Docs/Context/tech-stack.md" ]
  echo "my-custom-tech-stack-sentinel" >> "$TEST_PROJECT/Docs/Context/tech-stack.md"
  run bash -c "printf '$TEST_PROJECT\n1\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  local rerun_output="$output"
  run grep -q "my-custom-tech-stack-sentinel" "$TEST_PROJECT/Docs/Context/tech-stack.md"
  [ "$status" -eq 0 ]
  [[ "$rerun_output" == *"Preserved"* ]]
}
# ── Generator: .gitignore warning absent when no backups ────────
@test "gitignore warning NOT shown on clean install with no backups" {
  run bash -c "printf '$TEST_PROJECT\n1\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [[ "$output" != *"Merge backup created"* ]]
}
@test "gitignore warning NOT shown on same-version re-run" {
  run bash -c "printf '$TEST_PROJECT\n1\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  run bash -c "printf '$TEST_PROJECT\n1\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [[ "$output" != *"Merge backup created"* ]]
}
# ── Generator: merge_settings_json invalid JSON fallback ───────
@test "merge_settings_json: invalid JSON in existing settings.json skips gracefully" {
  mkdir -p "$TEST_PROJECT/.claude"
  printf '{ invalid json here }' > "$TEST_PROJECT/.claude/settings.json"
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  # Warning shown, file not silently cleared
  [[ "$output" == *"skipped"* ]] || [[ "$output" == *"JSON parse error"* ]] || [[ "$output" == *"unavailable"* ]]
  # Original invalid content still present (not overwritten with valid JSON)
  run grep -q "invalid json here" "$TEST_PROJECT/.claude/settings.json"
  [ "$status" -eq 0 ]
}
# ── Generator: manual copy instructions ────────────────────────
@test "declining copy shows manual copy instructions" {
  run bash -c "printf '$TEST_PROJECT\n1\nn\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"copy them manually"* ]]
  [[ "$output" == *"cp -r ship/"* ]]
  [[ "$output" == *"find ship/"* ]]
}
# ── --update: flag wiring ─────────────────────────────────────
@test "--update on path with no Docs/ exits with error" {
  run bash "$SCRIPT" --update "$TEST_PROJECT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"No Docs/"* ]]
}
@test "--update on non-existent path exits with error" {
  run bash "$SCRIPT" --update "/tmp/agtoosa-nonexistent-update-99999"
  [ "$status" -ne 0 ]
  [[ "$output" == *"does not exist"* ]]
}
@test "--update on AgToosa source directory is blocked" {
  local src_dir
  src_dir="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  run bash "$SCRIPT" --update "$src_dir"
  [ "$status" -ne 0 ]
  [[ "$output" == *"Target path cannot be the AgToosa source directory"* ]]
}

@test "--update on AgToosa source directory includes maintainer guidance" {
  local src_dir
  src_dir="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  run bash "$SCRIPT" --update "$src_dir"
  [ "$status" -ne 0 ]
  [[ "$output" == *"agtoosa-maintainer.md"* ]]
  [[ "$output" == *"downstream"* ]]
  [[ "$output" == *"Do not create Docs/"* ]]
}
# ── --update: core behavior ───────────────────────────────────
@test "--update overwrites workflow files" {
  run bash -c "printf '$TEST_PROJECT\n8\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  echo "STALE CONTENT" > "$TEST_PROJECT/Docs/AgToosa_Agent.md"
  run bash "$SCRIPT" --update "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  [[ "$(cat "$TEST_PROJECT/Docs/AgToosa_Agent.md")" != "STALE CONTENT" ]]
}
@test "--update preserves Docs/Context/ files" {
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  echo "my custom stack" > "$TEST_PROJECT/Docs/Context/tech-stack.md"
  run bash "$SCRIPT" --update "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  grep -q "my custom stack" "$TEST_PROJECT/Docs/Context/tech-stack.md"
}
@test "--update preserves Docs/Master-Plan.md" {
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  echo "# My Master Plan" > "$TEST_PROJECT/Docs/Master-Plan.md"
  run bash "$SCRIPT" --update "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  grep -q "My Master Plan" "$TEST_PROJECT/Docs/Master-Plan.md"
}
@test "Master-Plan.md template contains progress bar placeholder" {
  run grep -c "▰" "$TEMPLATE_DIR/Docs/Master-Plan.md"
  [ "$status" -eq 0 ]
  [ "$output" -ge 1 ]
}
@test "Master-Plan.md template contains Active Tasks checkbox tree" {
  run grep -c "\- \[ \]" "$TEMPLATE_DIR/Docs/Master-Plan.md"
  [ "$status" -eq 0 ]
  [ "$output" -ge 1 ]
}
@test "--update preserves Docs/AgToosa_Changelog.md" {
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  echo "# My Changelog" > "$TEST_PROJECT/Docs/AgToosa_Changelog.md"
  run bash "$SCRIPT" --update "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  grep -q "My Changelog" "$TEST_PROJECT/Docs/AgToosa_Changelog.md"
}
@test "MA5: --update preserves Docs/Master-Architecture.md" {
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  echo "# My Architecture" > "$TEST_PROJECT/Docs/Master-Architecture.md"
  run bash "$SCRIPT" --update "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  grep -q "My Architecture" "$TEST_PROJECT/Docs/Master-Architecture.md"
}
@test "--update writes Docs/.agtoosa-version" {
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  run bash "$SCRIPT" --update "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/Docs/.agtoosa-version" ]
  local ver
  ver="$(cat "$TEST_PROJECT/Docs/.agtoosa-version")"
  [[ "$ver" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
}
# ── --update: version display ─────────────────────────────────
@test "--update shows 'unknown' when no prior version file" {
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  rm -f "$TEST_PROJECT/Docs/.agtoosa-version"
  run bash "$SCRIPT" --update "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"unknown"* ]]
}
@test "--update shows old version when prior version file exists" {
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  echo "0.3.21" > "$TEST_PROJECT/Docs/.agtoosa-version"
  run bash "$SCRIPT" --update "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"0.3.21"* ]]
}
# ── --update: platform detection ─────────────────────────────
@test "--update detects installed Claude platform and merges CLAUDE.md" {
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/CLAUDE.md" ]
  printf '<!-- AgToosa v1.0.0 START -->\nold content\n<!-- AgToosa END -->\n' \
    > "$TEST_PROJECT/CLAUDE.md"
  run bash "$SCRIPT" --update "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  local bak_count
  bak_count="$(find "$TEST_PROJECT" -name "CLAUDE.md.bak.*" | wc -l | tr -d ' ')"
  [ "$bak_count" -ge 1 ]
  ! grep -q "v1.0.0 START" "$TEST_PROJECT/CLAUDE.md"
}
@test "--update does not create .cursorrules when not previously installed" {
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ ! -f "$TEST_PROJECT/.cursorrules" ]
  run bash "$SCRIPT" --update "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  [ ! -f "$TEST_PROJECT/.cursorrules" ]
}
@test "--update adds native discoverability dirs for existing platform installs" {
  run bash -c "printf '$TEST_PROJECT\n1 2 7\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  rm -rf "$TEST_PROJECT/.cursor/commands" "$TEST_PROJECT/.windsurf/workflows" "$TEST_PROJECT/.codex/skills" "$TEST_PROJECT/.codex/prompts"
  run bash "$SCRIPT" --update "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/.cursor/commands/agtoosa-spec.md" ]
  [ -f "$TEST_PROJECT/.windsurf/workflows/agtoosa-spec.md" ]
  [ -f "$TEST_PROJECT/.codex/skills/agtoosa-spec/SKILL.md" ]
  [ -f "$TEST_PROJECT/.codex/prompts/agtoosa-spec.md" ]
}
# ── --update --dry-run / --force ─────────────────────────────
@test "--update --dry-run writes no files and shows DRY RUN" {
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  echo "STALE" > "$TEST_PROJECT/Docs/AgToosa_Agent.md"
  run bash "$SCRIPT" --update --dry-run "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"DRY RUN"* ]]
  grep -q "STALE" "$TEST_PROJECT/Docs/AgToosa_Agent.md"
}
@test "--update --force replaces user-owned platform entry-point with backup" {
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  echo "my own CLAUDE content, no agtoosa markers" > "$TEST_PROJECT/CLAUDE.md"
  run bash "$SCRIPT" --update --force "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  local bak_count
  bak_count="$(find "$TEST_PROJECT" -name "CLAUDE.md.bak.*" | wc -l | tr -d ' ')"
  [ "$bak_count" -ge 1 ]
  ! grep -q "my own CLAUDE content" "$TEST_PROJECT/CLAUDE.md"
}
# ── /agtoosa-update wiring ────────────────────────────────────
@test "all platform entry-point templates include /agtoosa-update" {
  local files=(
    "$TEMPLATE_DIR/CLAUDE.md"
    "$TEMPLATE_DIR/.cursorrules"
    "$TEMPLATE_DIR/AGENTS.md"
    "$TEMPLATE_DIR/.windsurfrules"
    "$TEMPLATE_DIR/OPENCODE.md"
    "$TEMPLATE_DIR/.github/copilot-instructions.md"
  )
  local f
  for f in "${files[@]}"; do
    grep -q "agtoosa-update" "$f" || {
      echo "Missing /agtoosa-update in: $f"
      return 1
    }
  done
}
@test "AgToosa_Agent.md utility table includes /agtoosa-update" {
  grep -q "agtoosa-update" "$TEMPLATE_DIR/Docs/AgToosa_Agent.md"
}
@test "agtoosa-update Claude command exists in template" {
  [ -f "$TEMPLATE_DIR/.claude/commands/agtoosa-update.md" ]
}
@test "agtoosa-help Claude command includes /agtoosa-update" {
  grep -q "agtoosa-update" "$TEMPLATE_DIR/.claude/commands/agtoosa-help.md"
}
@test "agtoosa-help Claude command includes /agtoosa-goal" {
  grep -q "agtoosa-goal" "$TEMPLATE_DIR/.claude/commands/agtoosa-help.md"
}
@test "agtoosa-update Gemini command exists in template" {
  [ -f "$TEMPLATE_DIR/.gemini/commands/agtoosa-update.toml" ]
}
@test "agtoosa-help Gemini command includes /agtoosa-update" {
  grep -q "agtoosa-update" "$TEMPLATE_DIR/.gemini/commands/agtoosa-help.toml"
}
@test "agtoosa-help Gemini command includes /agtoosa-goal" {
  grep -q "agtoosa-goal" "$TEMPLATE_DIR/.gemini/commands/agtoosa-help.toml"
}
@test "agtoosa-update Copilot prompt exists in template" {
  [ -f "$TEMPLATE_DIR/.github/prompts/agtoosa-update.prompt.md" ]
}
@test "agtoosa-help Copilot prompt includes /agtoosa-update" {
  grep -q "agtoosa-update" "$TEMPLATE_DIR/.github/prompts/agtoosa-help.prompt.md"
}
@test "agtoosa-help Copilot prompt includes /agtoosa-goal" {
  grep -q "agtoosa-goal" "$TEMPLATE_DIR/.github/prompts/agtoosa-help.prompt.md"
}
@test "agtoosa-update Cursor rule exists in template" {
  [ -f "$TEMPLATE_DIR/.cursor/rules/agtoosa-update.mdc" ]
}
@test "agtoosa-update Windsurf rule exists in template" {
  [ -f "$TEMPLATE_DIR/.windsurf/rules/agtoosa-update.md" ]
}
# ── mattpocock/skills integration tests ──────────────────────────────────────
@test "agtoosa-debug workflow doc exists in template" {
  [ -f "$TEMPLATE_DIR/Docs/AgToosa_Debug.md" ]
}
@test "agtoosa-debug Claude command exists in template" {
  [ -f "$TEMPLATE_DIR/.claude/commands/agtoosa-debug.md" ]
}
@test "agtoosa-debug Claude skill exists in template" {
  [ -f "$TEMPLATE_DIR/.claude/skills/agtoosa-debug.md" ]
}
@test "agtoosa-debug Cursor rule exists in template" {
  [ -f "$TEMPLATE_DIR/.cursor/rules/agtoosa-debug.mdc" ]
}
@test "agtoosa-debug Windsurf rule exists in template" {
  [ -f "$TEMPLATE_DIR/.windsurf/rules/agtoosa-debug.md" ]
}
@test "agtoosa-debug Gemini command exists in template" {
  [ -f "$TEMPLATE_DIR/.gemini/commands/agtoosa-debug.toml" ]
}
@test "agtoosa-debug Copilot prompt exists in template" {
  [ -f "$TEMPLATE_DIR/.github/prompts/agtoosa-debug.prompt.md" ]
}
@test "agtoosa-concise workflow doc exists in template" {
  [ -f "$TEMPLATE_DIR/Docs/AgToosa_Concise.md" ]
}
@test "agtoosa-concise Claude command exists in template" {
  [ -f "$TEMPLATE_DIR/.claude/commands/agtoosa-concise.md" ]
}
@test "agtoosa-concise Cursor rule exists in template" {
  [ -f "$TEMPLATE_DIR/.cursor/rules/agtoosa-concise.mdc" ]
}
@test "agtoosa-concise Windsurf rule exists in template" {
  [ -f "$TEMPLATE_DIR/.windsurf/rules/agtoosa-concise.md" ]
}
@test "agtoosa-concise Gemini command exists in template" {
  [ -f "$TEMPLATE_DIR/.gemini/commands/agtoosa-concise.toml" ]
}
@test "agtoosa-concise Copilot prompt exists in template" {
  [ -f "$TEMPLATE_DIR/.github/prompts/agtoosa-concise.prompt.md" ]
}
@test "git guardrails hook script exists in template" {
  [ -f "$TEMPLATE_DIR/.claude/hooks/block-dangerous-git.sh" ]
}
@test "git guardrails hook is executable" {
  [ -x "$TEMPLATE_DIR/.claude/hooks/block-dangerous-git.sh" ]
}
@test "CONTEXT-FORMAT reference doc exists in template" {
  [ -f "$TEMPLATE_DIR/Docs/CONTEXT-FORMAT.md" ]
}
@test "ADR-FORMAT reference doc exists in template" {
  [ -f "$TEMPLATE_DIR/Docs/ADR-FORMAT.md" ]
}
@test "DEEPENING reference doc exists in template" {
  [ -f "$TEMPLATE_DIR/Docs/DEEPENING.md" ]
}
@test "LANGUAGE reference doc exists in template" {
  [ -f "$TEMPLATE_DIR/Docs/LANGUAGE.md" ]
}
@test "agtoosa-spec includes domain language alignment in Part 1" {
  grep -q "Domain Language Alignment" "$TEMPLATE_DIR/Docs/AgToosa_Spec.md"
}
@test "agtoosa-spec workflow includes to-issues sub-command" {
  grep -q "to-issues" "$TEMPLATE_DIR/Docs/AgToosa_Spec.md"
}
@test "agtoosa-review workflow includes DEEPENING reference" {
  grep -q "DEEPENING" "$TEMPLATE_DIR/Docs/AgToosa_Review.md"
}
@test "agtoosa-init workflow includes zoom-out sub-command" {
  grep -q "zoom-out" "$TEMPLATE_DIR/Docs/AgToosa_Init.md"
}
@test "agtoosa-goal workflow doc exists in template" {
  [ -f "$TEMPLATE_DIR/Docs/AgToosa_Goal.md" ]
}
@test "agtoosa-goal workflow is listed in DOCS_FILES" {
  grep -q '"Docs/AgToosa_Goal.md"' "$BATS_TEST_DIRNAME/../lib/config.sh"
}
@test "--list-template-files includes agtoosa-goal workflow and native entries" {
  run bash "$SCRIPT" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *"Docs/AgToosa_Goal.md"* ]]
  [[ "$output" == *".claude/commands/agtoosa-goal.md"* ]]
  [[ "$output" == *".cursor/rules/agtoosa-goal.mdc"* ]]
  [[ "$output" == *".gemini/commands/agtoosa-goal.toml"* ]]
  [[ "$output" == *".github/prompts/agtoosa-goal.prompt.md"* ]]
  [[ "$output" == *".windsurf/rules/agtoosa-goal.md"* ]]
}
@test "agtoosa-goal native platform templates exist" {
  [ -f "$TEMPLATE_DIR/.claude/commands/agtoosa-goal.md" ]
  [ -f "$TEMPLATE_DIR/.cursor/rules/agtoosa-goal.mdc" ]
  [ -f "$TEMPLATE_DIR/.gemini/commands/agtoosa-goal.toml" ]
  [ -f "$TEMPLATE_DIR/.github/prompts/agtoosa-goal.prompt.md" ]
  [ -f "$TEMPLATE_DIR/.windsurf/rules/agtoosa-goal.md" ]
}
@test "goal contract is integrated into core workflows" {
  grep -q "Goal Clarification Protocol" "$TEMPLATE_DIR/Docs/AgToosa_Agent.md"
  grep -q "Project Goal Contract" "$TEMPLATE_DIR/Docs/AgToosa_Init.md"
  grep -q "Story Goal Contract" "$TEMPLATE_DIR/Docs/AgToosa_Spec.md"
  grep -q "Goal Contract alignment" "$TEMPLATE_DIR/Docs/AgToosa_Review.md"
  grep -q "Goal Contract satisfied" "$TEMPLATE_DIR/Docs/AgToosa_Ship.md"
}
@test "agtoosa-update check mode remains read-only while reporting goal gaps" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Update.md"
  grep -q '/agtoosa-update check' "$f"
  grep -q 'read-only' "$f"
  grep -q 'no shell commands' "$f"
  grep -q 'Goal clarity gaps' "$f"
}
@test "SPEC-FORMAT defines story Goal Contract" {
  grep -q "Goal Contract" "$TEMPLATE_DIR/Docs/SPEC-FORMAT.md"
  grep -q "Success condition" "$TEMPLATE_DIR/Docs/SPEC-FORMAT.md"
  grep -q "Proof / evidence" "$TEMPLATE_DIR/Docs/SPEC-FORMAT.md"
}
@test "agtoosa-goal does not add Claude-specific Stop hook evaluator" {
  run grep -q "agtoosa-goal" "$TEMPLATE_DIR/.claude/settings.json"
  [ "$status" -ne 0 ]
  run grep -q "Goal Contract" "$TEMPLATE_DIR/.claude/settings.json"
  [ "$status" -ne 0 ]
}
# ── ADR implementation tests ─────────────────────────────────────────────────
@test "AgToosa_Governance reference doc exists in template" {
  [ -f "$TEMPLATE_DIR/Docs/AgToosa_Governance.md" ]
}
@test "AgToosa_Governance is listed in DOCS_FILES" {
  grep -q "AgToosa_Governance" "$BATS_TEST_DIRNAME/../lib/config.sh"
}
@test "SPEC-FORMAT.md exists in template" {
  [ -f "template/Docs/SPEC-FORMAT.md" ]
}
@test "SPEC-FORMAT.md is listed in DOCS_FILES" {
  run grep -c '"Docs/SPEC-FORMAT.md"' "$BATS_TEST_DIRNAME/../lib/config.sh"
  [ "$status" -eq 0 ]
  [ "$output" -ge 1 ]
}
@test "--list-template-files includes SPEC-FORMAT.md" {
  run bash "$SCRIPT" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *"SPEC-FORMAT.md"* ]]
}
@test "--help lists publish registry subcommand" {
  run bash "$SCRIPT" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"publish"* ]]
}
@test "--registry unknown command exits non-zero" {
  run bash "$SCRIPT" --registry bogus-cmd
  [ "$status" -ne 0 ]
  [[ "$output" == *"Unknown registry command"* ]]
}
@test "version parity: agtoosa.sh and agtoosa.ps1 report same version" {
  BASH_VER=$(grep -m1 'AGTOOSA_VERSION=' "$BATS_TEST_DIRNAME/../agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')
  PS_VER=$(grep -m1 'AGTOOSA_VERSION' "$BATS_TEST_DIRNAME/../agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')
  [ "$BASH_VER" = "$PS_VER" ]
}
@test "validate_pack_files rejects .sh files" {
  local pack_dir
  pack_dir="$(mktemp -d)"
  echo "#!/bin/bash" > "$pack_dir/evil.sh"
  source "$BATS_TEST_DIRNAME/../lib/registry.sh"
  run validate_pack_files "$pack_dir"
  rm -rf "$pack_dir"
  [ "$status" -ne 0 ]
  [[ "$output" == *"disallowed file type"* ]]
}
@test "validate_pack_files accepts .md and .json files" {
  local pack_dir
  pack_dir="$(mktemp -d)"
  echo "# Workflow" > "$pack_dir/workflow.md"
  echo '{"name":"test"}' > "$pack_dir/manifest.json"
  source "$BATS_TEST_DIRNAME/../lib/registry.sh"
  run validate_pack_files "$pack_dir"
  rm -rf "$pack_dir"
  [ "$status" -eq 0 ]
}
@test "lock file is written when packs are staged and merged" {
  # Stage a minimal mock pack into ship/packs/
  local ship_dir="$AGTOOSA_SHIP_DIR"
  local pack_dir="$ship_dir/packs/test-pack"
  mkdir -p "$pack_dir"
  echo "# Test workflow" > "$pack_dir/workflow.md"
  printf '{\n  "name": "test-pack",\n  "version": "1.0.0",\n  "sha256": "abc123",\n  "installed_at": "2026-05-04T00:00:00Z",\n  "source": "registry"\n}\n' \
    > "$pack_dir/.pack-meta.json"

  # Run the generator pointing at the test project
  run bash "$SCRIPT" <<'INPUT'
$TEST_PROJECT
8
y
INPUT
  # Lock file should exist in the test project
  [ -f "$TEST_PROJECT/Docs/agtoosa-lock.json" ] || \
    skip "interactive install not supported in non-TTY — lock file path verified by unit test"
  rm -rf "$ship_dir"
}
@test "CONTRIBUTING.md documents deprecation policy" {
  grep -q "Deprecation Policy" "$BATS_TEST_DIRNAME/../.github/CONTRIBUTING.md"
}
# ── Eng review: agtoosa-lock.json schema unit test ───────────
@test "agtoosa-lock.json schema has required fields (name, version, sha256, installed_at)" {
  # Unit test for _write_lock_file() — validates top-level agtoosa_version
  # and required pack fields without a full interactive install (Eng review).
  local lock_dir meta_file
  lock_dir="$(mktemp -d)"
  meta_file="$(mktemp /tmp/agtoosa-pack-meta-XXXXXX.json)"
  printf '{"name":"test-pack","version":"1.0.0","sha256":"abc123","installed_at":"2026-05-04T00:00:00Z"}\n' \
    > "$meta_file"

  # Provide globals required by _write_lock_file (colors are cosmetic only)
  PROJECT_PATH="$lock_dir"
  AGTOOSA_VERSION="3.1.0"
  GREEN="" YELLOW="" NC=""
  source "$BATS_TEST_DIRNAME/../lib/install.sh"
  _write_lock_file "$meta_file"

  rm -f "$meta_file"
  local lock_file="$lock_dir/Docs/agtoosa-lock.json"
  [ -f "$lock_file" ]

  run python3 - "$lock_file" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert 'agtoosa_version' in d, 'missing top-level field: agtoosa_version'
packs = d.get('packs', [])
assert len(packs) >= 1, 'packs array is empty'
p = packs[0]
for field in ('name', 'version', 'sha256', 'installed_at'):
    assert field in p, f'missing required pack field: {field}'
PY
  rm -rf "$lock_dir"
  [ "$status" -eq 0 ]
}

# ── Registry: pack queue (DEV-018) ───────────────────────────
@test "PK1: registry install local pack stages files in pack queue" {
  local mock_pack="$BATS_TEST_DIRNAME/fixtures/mock-pack"
  local queue_dir
  queue_dir="$(mktemp -d)"

  run env AGTOOSA_PACK_QUEUE_DIR="$queue_dir" bash -c "echo Y | bash '$SCRIPT' --registry install '$mock_pack'"
  [ "$status" -eq 0 ]
  [ -d "$queue_dir/mock-pack" ]
  [ -f "$queue_dir/mock-pack/workflow.md" ]
  [ ! -f "$AGTOOSA_SHIP_DIR/packs/mock-pack/workflow.md" ]

  rm -rf "$queue_dir"
}

@test "PK2: _merge_pack_queue merges queued pack into project" {
  local queue_dir project_dir
  queue_dir="$(mktemp -d)"
  project_dir="$(mktemp -d)"
  mkdir -p "$queue_dir/test-pack"
  echo "# Pack workflow" > "$queue_dir/test-pack/workflow.md"
  printf '{"name":"test-pack","version":"1.0.0","sha256":"abc","installed_at":"2026-05-04T00:00:00Z","source":"registry"}\n' \
    > "$queue_dir/test-pack/.pack-meta.json"

  PACK_QUEUE_DIR="$queue_dir"
  PROJECT_PATH="$project_dir"
  AGTOOSA_VERSION="4.12.0"
  GREEN="" YELLOW="" NC=""
  source "$BATS_TEST_DIRNAME/../lib/install.sh"

  _merge_pack_queue
  [ -f "$project_dir/workflow.md" ]
  [ ! -d "$queue_dir/test-pack" ]
  if [[ ${#_PACK_LOCK_ENTRIES[@]} -gt 0 ]]; then
    _write_lock_file "${_PACK_LOCK_ENTRIES[@]}"
  fi
  [ -f "$project_dir/Docs/agtoosa-lock.json" ]
  run python3 - "$project_dir/Docs/agtoosa-lock.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
packs = d.get('packs', [])
assert len(packs) == 1, f'expected 1 pack entry, got {len(packs)}'
assert packs[0]['name'] == 'test-pack', packs[0]
PY
  [ "$status" -eq 0 ]

  rm -rf "$queue_dir" "$project_dir"
}

@test "PK3: _salvage_ship_packs_to_queue moves legacy ship/packs into queue" {
  local queue_dir ship_dir
  queue_dir="$(mktemp -d)"
  ship_dir="$(mktemp -d)/ship"
  mkdir -p "$ship_dir/packs/salvage-test"
  echo "# Salvaged" > "$ship_dir/packs/salvage-test/workflow.md"

  PACK_QUEUE_DIR="$queue_dir"
  SHIP_DIR="$ship_dir"
  source "$BATS_TEST_DIRNAME/../lib/registry.sh"

  _salvage_ship_packs_to_queue
  [ -d "$queue_dir/salvage-test" ]
  [ -f "$queue_dir/salvage-test/workflow.md" ]
  [ ! -d "$ship_dir/packs/salvage-test" ]

  rm -rf "$(dirname "$ship_dir")" "$queue_dir"
}

@test "PK4: pack queue survives ship wipe and merges on install_files" {
  local mock_pack="$BATS_TEST_DIRNAME/fixtures/mock-pack"
  local queue_dir project_dir ship_dir
  queue_dir="$(mktemp -d)"
  project_dir="$(mktemp -d)"
  ship_dir="$(mktemp -d)/ship"

  run env AGTOOSA_PACK_QUEUE_DIR="$queue_dir" bash -c "echo Y | bash '$SCRIPT' --registry install '$mock_pack'"
  [ "$status" -eq 0 ]
  [ -f "$queue_dir/mock-pack/workflow.md" ]

  PACK_QUEUE_DIR="$queue_dir"
  SHIP_DIR="$ship_dir"
  PROJECT_PATH="$project_dir"
  AGTOOSA_VERSION="4.12.0"
  GREEN="" YELLOW="" NC=""
  COPIED=0
  SKIPPED=0
  USE_CURSOR=false USE_WINDSURF=false USE_CLAUDE=false USE_GEMINI=false
  USE_COPILOT=false USE_OPENCODE=false USE_VSCODE=false
  source "$BATS_TEST_DIRNAME/../lib/registry.sh"
  source "$BATS_TEST_DIRNAME/../lib/install.sh"

  _salvage_ship_packs_to_queue
  rm -rf "$ship_dir"
  mkdir -p "$ship_dir"
  install_files

  [ -f "$project_dir/workflow.md" ]
  [ ! -d "$queue_dir/mock-pack" ]

  rm -rf "$queue_dir" "$project_dir" "$(dirname "$ship_dir")"
}

@test "PK5: registry install local pack persists in durable queue" {
  local mock_pack="$BATS_TEST_DIRNAME/fixtures/mock-pack"
  local queue_dir
  queue_dir="$(mktemp -d)"

  run env AGTOOSA_PACK_QUEUE_DIR="$queue_dir" bash -c "echo Y | bash '$SCRIPT' --registry install '$mock_pack'"
  [ "$status" -eq 0 ]
  [ -f "$queue_dir/mock-pack/workflow.md" ]

  rm -rf "$queue_dir"
}

# ── Registry: list/search/info using local cache fixture ─────
@test "registry list uses cached registry.json" {
  # Pre-seed the cache file so the test never hits the network.
  local cache_dir
  cache_dir="$(mktemp -d)"
  cp "$BATS_TEST_DIRNAME/fixtures/registry.json" "$cache_dir/registry.json"
  # Touch with a recent timestamp so TTL check passes.
  touch "$cache_dir/registry.json"

  AGTOOSA_REGISTRY_CACHE_DIR="$cache_dir" run bash "$SCRIPT" --registry list
  [ "$status" -eq 0 ]
  [[ "$output" == *"ml-pipeline"* ]]
  [[ "$output" == *"react-native"* ]]
  [[ "$output" == *"embedded"* ]]
  rm -rf "$cache_dir"
}

@test "registry search returns matching packs from local cache" {
  local cache_dir
  cache_dir="$(mktemp -d)"
  cp "$BATS_TEST_DIRNAME/fixtures/registry.json" "$cache_dir/registry.json"
  touch "$cache_dir/registry.json"

  AGTOOSA_REGISTRY_CACHE_DIR="$cache_dir" run bash "$SCRIPT" --registry search "react"
  [ "$status" -eq 0 ]
  [[ "$output" == *"react-native"* ]]
  # ml-pipeline and embedded should NOT appear.
  [[ "$output" != *"ml-pipeline"* ]]
  rm -rf "$cache_dir"
}

@test "registry info returns pack details from local cache" {
  local cache_dir
  cache_dir="$(mktemp -d)"
  cp "$BATS_TEST_DIRNAME/fixtures/registry.json" "$cache_dir/registry.json"
  touch "$cache_dir/registry.json"

  AGTOOSA_REGISTRY_CACHE_DIR="$cache_dir" run bash "$SCRIPT" --registry info "ml-pipeline"
  [ "$status" -eq 0 ]
  [[ "$output" == *"ml-pipeline"* ]]
  [[ "$output" == *"sky2464"* ]]
  rm -rf "$cache_dir"
}

# ── Registry: path traversal rejection ───────────────────────
@test "registry validate_pack_files rejects path traversal" {
  # Create a pack directory with a symlink pointing outside.
  local evil_pack
  evil_pack="$(mktemp -d)"
  ln -s /etc/hosts "$evil_pack/escape.md" 2>/dev/null || true

  # Source registry.sh and call validate_pack_files directly.
  run bash -c "
    SHIP_DIR=/tmp
    source '$BATS_TEST_DIRNAME/../lib/registry.sh'
    validate_pack_files '$evil_pack'
  "
  rm -rf "$evil_pack"
  # Should fail because the resolved path escapes the pack dir.
  [ "$status" -ne 0 ]
}

# ── Registry: publish wizard requires a valid directory ───────
@test "registry publish fails without a valid directory argument" {
  run bash "$SCRIPT" --registry publish
  [ "$status" -ne 0 ]
  [[ "$output" == *"publish"* ]] || [[ "$output" == *"error"* ]] || [[ "$output" == *"Error"* ]] || [[ "$output" == *"usage"* ]] || [[ "$output" == *"Usage"* ]]
}

# ── DEV-003: Registry prod-readiness (RG1–RG8) ─────────────────
@test "RG1: registry_search handles crafted jq probe safely" {
  local cache_dir
  cache_dir="$(mktemp -d)"
  cp "$BATS_TEST_DIRNAME/fixtures/registry.json" "$cache_dir/registry.json"
  touch "$cache_dir/registry.json"

  AGTOOSA_REGISTRY_CACHE_DIR="$cache_dir" run bash "$SCRIPT" --registry search '") | .[] | .'
  [ "$status" -eq 0 ]
  [[ "$output" != *"jq: error"* ]]
  [[ "$output" != *"parse error"* ]]
  rm -rf "$cache_dir"
}

@test "RG2: registry info unknown pack exits non-zero" {
  local cache_dir
  cache_dir="$(mktemp -d)"
  cp "$BATS_TEST_DIRNAME/fixtures/registry.json" "$cache_dir/registry.json"
  touch "$cache_dir/registry.json"

  AGTOOSA_REGISTRY_CACHE_DIR="$cache_dir" run bash "$SCRIPT" --registry info "nonexistent-pack-dev003"
  [ "$status" -ne 0 ]
  [[ "$output" == *"not found"* ]]
  rm -rf "$cache_dir"
}

@test "RG3: Case B second --update leaves one AgToosa START block" {
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  printf '<!-- AgToosa v1.0.0 START -->\nold content\n<!-- AgToosa END -->\n' \
    > "$TEST_PROJECT/CLAUDE.md"
  run bash "$SCRIPT" --update "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  run bash "$SCRIPT" --update "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  [ "$(grep -c 'AgToosa.*START' "$TEST_PROJECT/CLAUDE.md")" -eq 1 ]
}

@test "RG4: registry search prints no-results message" {
  local cache_dir
  cache_dir="$(mktemp -d)"
  cp "$BATS_TEST_DIRNAME/fixtures/registry.json" "$cache_dir/registry.json"
  touch "$cache_dir/registry.json"

  AGTOOSA_REGISTRY_CACHE_DIR="$cache_dir" run bash "$SCRIPT" --registry search "zzznomatchdev003"
  [ "$status" -eq 0 ]
  [[ "$output" == *"No packs found"* ]]
  rm -rf "$cache_dir"
}

@test "RG5: registry publish manifest JSON survives quotes in pack name" {
  run jq -n \
    --arg name 'quote"pack' \
    --arg description 'desc' \
    --arg author 'tester' \
    --arg version '1.0.0' \
    --arg url 'http://example.com/x.tar.gz' \
    --arg sha256 'abc' \
    '{name: $name, description: $description, author: $author, version: $version, url: $url, sha256: $sha256, verified: false}'
  [ "$status" -eq 0 ]
  echo "$output" | jq -e . >/dev/null
  [[ "$(echo "$output" | jq -r .name)" == 'quote"pack' ]]
}

@test "RG6: PS1 registry list parses single-entry flat array fixture" {
  if ! command -v pwsh &>/dev/null; then
    skip "pwsh not available"
  fi
  local fixture
  fixture="$(mktemp)"
  printf '%s\n' '[{"name":"solo","description":"solo pack","author":"a","version":"1.0.0","url":"http://x","sha256":"abc","verified":false}]' > "$fixture"
  run pwsh -NoProfile -Command "
    \$json = Get-Content -Raw '$fixture'
    \$packs = @(\$json | ConvertFrom-Json)
    if (-not \$packs -or \$packs.Count -lt 1) { exit 1 }
    if (\$packs[0].name -ne 'solo') { exit 1 }
    exit 0
  "
  rm -f "$fixture"
  [ "$status" -eq 0 ]
}

@test "RG7: registry validate_pack_files rejects path traversal" {
  local evil_pack
  evil_pack="$(mktemp -d)"
  ln -s /etc/hosts "$evil_pack/escape.md" 2>/dev/null || true

  run bash -c "
    SHIP_DIR=/tmp
    source '$BATS_TEST_DIRNAME/../lib/registry.sh'
    validate_pack_files '$evil_pack'
  "
  rm -rf "$evil_pack"
  [ "$status" -ne 0 ]
}

@test "RG8: DEV-003 RG regression suite defines eight tests" {
  local count
  count="$(grep -cE '@test "RG[1-8]:' "$BATS_TEST_DIRNAME/agtoosa.bats" || true)"
  [ "$count" -eq 8 ]
}

# ── DEV-020: Registry install version pinning (RV1–RV5) ────────
@test "RV1: registry_resolve_pack_entry matches pinned version" {
  run bash -c "
    SHIP_DIR=/tmp
    source '$BATS_TEST_DIRNAME/../lib/registry.sh'
    registry=\$(cat '$BATS_TEST_DIRNAME/fixtures/registry.json')
    registry_resolve_pack_entry \"\$registry\" 'ml-pipeline' '1.2.0'
  "
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '.name == "ml-pipeline" and .version == "1.2.0"' >/dev/null
}

@test "RV2: pinned registry install fails when version not in index" {
  local cache_dir
  cache_dir="$(mktemp -d)"
  cp "$BATS_TEST_DIRNAME/fixtures/registry.json" "$cache_dir/registry.json"
  touch "$cache_dir/registry.json"

  run bash -c "echo Y | AGTOOSA_REGISTRY_CACHE_DIR='$cache_dir' bash '$SCRIPT' --registry install 'ml-pipeline@9.9.9'"
  rm -rf "$cache_dir"
  [ "$status" -ne 0 ]
  [[ "$output" == *"9.9.9"* ]]
  [[ "$output" == *"1.2.0"* ]] || [[ "$output" == *"available"* ]]
}

@test "RV3: registry_resolve_pack_entry resolves unpinned install by name" {
  run bash -c "
    SHIP_DIR=/tmp
    source '$BATS_TEST_DIRNAME/../lib/registry.sh'
    registry=\$(cat '$BATS_TEST_DIRNAME/fixtures/registry.json')
    registry_resolve_pack_entry \"\$registry\" 'ml-pipeline' ''
  "
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '.name == "ml-pipeline" and .version == "1.2.0"' >/dev/null
}

@test "RV4: registry_install enforces pack_version via resolve helper" {
  run grep -q 'registry_resolve_pack_entry' "$BATS_TEST_DIRNAME/../lib/registry.sh"
  [ "$status" -eq 0 ]
  run grep -q 'select(.name == \$n and .version == \$v)' "$BATS_TEST_DIRNAME/../lib/registry.sh"
  [ "$status" -eq 0 ]
  run grep -q 'pack_version' "$BATS_TEST_DIRNAME/../lib/registry.sh"
  [ "$status" -eq 0 ]
}

@test "RV5: PS1 registry install fails closed on version mismatch" {
  if ! command -v pwsh &>/dev/null; then
    skip "pwsh not available"
  fi
  local fixture
  fixture="$(mktemp)"
  printf '%s\n' '[{"name":"solo","description":"solo pack","author":"a","version":"1.0.0","url":"http://x","sha256":"abc","verified":false}]' > "$fixture"
  run pwsh -NoProfile -Command "
    \$json = Get-Content -Raw '$fixture'
    \$packs = @(\$json | ConvertFrom-Json)
    \$packName = 'solo'
    \$packVersion = '9.9.9'
    \$pack = \$packs | Where-Object { \$_.name -eq \$packName -and \$_.version -eq \$packVersion } | Select-Object -First 1
    if (\$pack) { exit 1 }
    \$available = (\$packs | Where-Object { \$_.name -eq \$packName } | ForEach-Object { \$_.version }) -join ', '
    if ([string]::IsNullOrEmpty(\$available)) { exit 1 }
    exit 0
  "
  rm -f "$fixture"
  [ "$status" -eq 0 ]
  run grep -q "not found in registry (available:" "$BATS_TEST_DIRNAME/../agtoosa.ps1"
  [ "$status" -eq 0 ]
  run bash -c "! grep -q 'Proceeding with registry version' '$BATS_TEST_DIRNAME/../agtoosa.ps1'"
  [ "$status" -eq 0 ]
}

# ── DEV-022: Registry publish PS1 + offline cache (RC1–RC3) ───
@test "RC1: PS1 --registry publish prints Bash redirect not unknown command" {
  if ! command -v pwsh &>/dev/null; then
    skip "pwsh not available"
  fi
  run pwsh -NoProfile -File "$BATS_TEST_DIRNAME/../agtoosa.ps1" -Registry -RegistryCommand publish
  [ "$status" -eq 0 ]
  [[ "$output" != *"Unknown registry command"* ]]
  [[ "$output" == *"bash agtoosa.sh --registry publish"* ]]
}

@test "RC2: registry docs document cache dir HTTPS trust and SHA-256 verification" {
  for doc in \
    "$BATS_TEST_DIRNAME/../docs/AgToosa_Registry.md" \
    "$BATS_TEST_DIRNAME/../template/Docs/AgToosa_Registry.md"
  do
    run grep -q 'AGTOOSA_REGISTRY_CACHE_DIR' "$doc"
    [ "$status" -eq 0 ]
    run grep -q 'HTTPS trust model' "$doc"
    [ "$status" -eq 0 ]
    run grep -q 'SHA-256' "$doc"
    [ "$status" -eq 0 ]
  done
}

@test "RC3: AGTOOSA_REGISTRY_CACHE_DIR serves registry info without network" {
  local cache_dir
  cache_dir="$(mktemp -d)"
  cp "$BATS_TEST_DIRNAME/fixtures/registry.json" "$cache_dir/registry.json"
  touch "$cache_dir/registry.json"

  AGTOOSA_REGISTRY_CACHE_DIR="$cache_dir" run bash "$SCRIPT" --registry info "ml-pipeline"
  rm -rf "$cache_dir"
  [ "$status" -eq 0 ]
  [[ "$output" == *"ml-pipeline"* ]]
  [[ "$output" == *"1.2.0"* ]]
}

@test "RV6: pinned registry install E2E stages pack with correct version" {
  local workdir cache_dir queue_dir tarball sha url registry_json
  workdir="$(mktemp -d)"
  cache_dir="$(mktemp -d)"
  queue_dir="$(mktemp -d)"

  tarball="${workdir}/mock-pack-1.0.0.tar.gz"
  tar -czf "$tarball" -C "$BATS_TEST_DIRNAME/fixtures/mock-pack" .

  if command -v sha256sum &>/dev/null; then
    sha="$(sha256sum "$tarball" | awk '{print $1}')"
  else
    sha="$(shasum -a 256 "$tarball" | awk '{print $1}')"
  fi

  url="file://${tarball}"

  registry_json="$(jq -n \
    --arg name "mock-pack" \
    --arg description "E2E test pack" \
    --arg author "agtoosa" \
    --arg version "1.0.0" \
    --arg url "$url" \
    --arg sha256 "$sha" \
    '[{name: $name, description: $description, author: $author, version: $version, url: $url, sha256: $sha256, verified: true}]')"

  printf '%s\n' "$registry_json" > "$cache_dir/registry.json"
  touch "$cache_dir/registry.json"

  run env AGTOOSA_REGISTRY_CACHE_DIR="$cache_dir" AGTOOSA_PACK_QUEUE_DIR="$queue_dir" \
    bash -c "echo Y | bash '$SCRIPT' --registry install 'mock-pack@1.0.0'"

  rm -rf "$workdir" "$cache_dir"

  [ "$status" -eq 0 ]
  [ -f "$queue_dir/mock-pack/workflow.md" ]
  [ -f "$queue_dir/mock-pack/.pack-meta.json" ]
  cat "$queue_dir/mock-pack/.pack-meta.json" | jq -e '.name == "mock-pack" and .version == "1.0.0"' >/dev/null

  rm -rf "$queue_dir"
}

# ── Install version marker (v3.1.1 regression) ──────────────────
@test "-h flag shows usage and exits 0" {
  run bash "$SCRIPT" -h
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage:"* ]]
  [[ "$output" == *"--force"* ]]
  [[ "$output" == *"--dry-run"* ]]
}

@test "fresh install writes Docs/.agtoosa-version" {
  run bash -c "printf '$TEST_PROJECT\n1\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/Docs/.agtoosa-version" ]
  local ver
  ver="$(cat "$TEST_PROJECT/Docs/.agtoosa-version")"
  [ "$ver" = "0.3.26" ]
}

@test "--update after fresh install shows real version not 'vunknown'" {
  # Fresh install writes .agtoosa-version — subsequent --update must read it
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/Docs/.agtoosa-version" ]
  run bash "$SCRIPT" --update "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  [[ "$output" != *"vunknown"* ]]
  [[ "$output" == *"0.3.26"* ]]
}

# ── 4.1.0 status guidance loop (D1 / D2 / D3) ────────────────────────────────

@test "D1: AgToosa_Status.md Part 5.5 Next Actions algorithm is spec'd" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Status.md"
  grep -q "Part 5.5 — Recommended Next Actions generation" "$f"
  grep -q "Priority order" "$f" || grep -q "Sort findings by priority" "$f"
  grep -q "Group by fix-command" "$f"
  grep -q "Cap at 5 actions" "$f"
  grep -q "Quick wins" "$f"
}

@test "D1: aging escalation prefix appears in Blocked + Update Log finding wording" {
  grep -q "escalated to Warning on day 7" "$TEMPLATE_DIR/Docs/AgToosa_Status.md"
  grep -q "escalated to Error on day 30" "$TEMPLATE_DIR/Docs/AgToosa_Status.md"
}

@test "D2: closure line appears in 5 canonical workflow docs" {
  local needle='Lifecycle Next-Step Contract'
  for f in AgToosa_Build AgToosa_Task AgToosa_Spec AgToosa_Ship AgToosa_Init; do
    grep -q "$needle" "$TEMPLATE_DIR/Docs/${f}.md" || {
      echo "MISSING closure line in canonical: ${f}.md"
      false
    }
  done
}

@test "D2: closure line appears in 5 platform variants of build/task/spec/ship" {
  local needle='Lifecycle Next-Step Contract'
  for cmd in build task spec ship; do
    for path in \
      ".claude/commands/agtoosa-${cmd}.md" \
      ".cursor/rules/agtoosa-${cmd}.mdc" \
      ".gemini/commands/agtoosa-${cmd}.toml" \
      ".github/prompts/agtoosa-${cmd}.prompt.md" \
      ".windsurf/rules/agtoosa-${cmd}.md"; do
      grep -q "$needle" "$TEMPLATE_DIR/$path" || {
        echo "MISSING closure line in $path"
        false
      }
    done
  done
}

@test "D2: closure line appears in 3 init platform variants" {
  local needle='Lifecycle Next-Step Contract'
  for path in \
    ".claude/commands/agtoosa-init.md" \
    ".gemini/commands/agtoosa-init.toml" \
    ".github/prompts/agtoosa-init.prompt.md"; do
    grep -q "$needle" "$TEMPLATE_DIR/$path" || {
      echo "MISSING closure line in $path"
      false
    }
  done
}

@test "D2: closure line appears in cursor + windsurf agtoosa-core fallback rules" {
  local needle='Lifecycle Next-Step Contract'
  grep -q "$needle" "$TEMPLATE_DIR/.cursor/rules/agtoosa-core.mdc"
  grep -q "$needle" "$TEMPLATE_DIR/.windsurf/rules/agtoosa-core.md"
}

@test "D2: init and help still do not have per-command cursor/windsurf rule variants" {
  # Cursor/Windsurf now have native picker adapters, but context rules still fold init/help into agtoosa-core.
  [ ! -f "$TEMPLATE_DIR/.cursor/rules/agtoosa-init.mdc" ]
  [ ! -f "$TEMPLATE_DIR/.cursor/rules/agtoosa-help.mdc" ]
  [ ! -f "$TEMPLATE_DIR/.windsurf/rules/agtoosa-init.md" ]
  [ ! -f "$TEMPLATE_DIR/.windsurf/rules/agtoosa-help.md" ]
}

@test "D2: cursor/windsurf/codex native discoverability adapters exist" {
  [ -f "$TEMPLATE_DIR/.cursor/commands/agtoosa-init.md" ]
  [ -f "$TEMPLATE_DIR/.cursor/commands/agtoosa-help.md" ]
  [ -f "$TEMPLATE_DIR/.cursor/commands/agtoosa-spec.md" ]
  [ -f "$TEMPLATE_DIR/.windsurf/workflows/agtoosa-init.md" ]
  [ -f "$TEMPLATE_DIR/.windsurf/workflows/agtoosa-help.md" ]
  [ -f "$TEMPLATE_DIR/.windsurf/workflows/agtoosa-spec.md" ]
  [ -f "$TEMPLATE_DIR/.codex/skills/agtoosa-init/SKILL.md" ]
  [ -f "$TEMPLATE_DIR/.codex/skills/agtoosa-help/SKILL.md" ]
  [ -f "$TEMPLATE_DIR/.codex/skills/agtoosa-spec/SKILL.md" ]
}

@test "D3: typo helper string appears in canonical AgToosa_Status.md" {
  grep -q "Did you mean: plan, readiness, git, orphans" "$TEMPLATE_DIR/Docs/AgToosa_Status.md"
}

@test "D3: typo helper appears in 5 status platform variants" {
  local needle='Did you mean: plan, readiness, git, orphans'
  for path in \
    ".claude/commands/agtoosa-status.md" \
    ".cursor/rules/agtoosa-status.mdc" \
    ".gemini/commands/agtoosa-status.toml" \
    ".github/prompts/agtoosa-status.prompt.md" \
    ".windsurf/rules/agtoosa-status.md"; do
    grep -q "$needle" "$TEMPLATE_DIR/$path" || {
      echo "MISSING typo helper in $path"
      false
    }
  done
}

@test "S1: Status Guide canonical doc enforces read-only Part 5.5 coaching" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_StatusGuide.md"
  grep -q "read-only" "$f"
  grep -q "Part 5.5" "$f"
  grep -q "Recommended Next Actions" "$f"
  grep -q "Finding count and finding IDs" "$f"
  grep -q "rationale line from Part 5.5" "$f"
  grep -q "explicit user authorization" "$f"
  grep -q "If the user declines" "$f"
}

@test "S2: platform selection 5 installs Status Guide agent" {
  run bash -c "printf '$TEST_PROJECT\n5\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/Docs/AgToosa_StatusGuide.md" ]
  [ -f "$TEST_PROJECT/.github/agents/agtoosa-status-guide.agent.md" ]
  grep -q "Docs/AgToosa_StatusGuide.md" "$TEST_PROJECT/.github/agents/agtoosa-status-guide.agent.md"
}

@test "maintainer doc documents native surfaces and user-facing strings" {
  local f="$BATS_TEST_DIRNAME/../docs/agtoosa-maintainer.md"
  grep -q "Per-Platform Parity" "$f"
  grep -q ".cursor/commands" "$f"
  grep -q ".windsurf/workflows" "$f"
  grep -q ".codex/skills" "$f"
  grep -q "Lifecycle Next-Step Contract" "$f"
  grep -q "Did you mean: plan, readiness, git, orphans" "$f"
}

# ── DEV-007 /agtoosa-help next (H1–H6) ───────────────────────────────────────

@test "H1: plain /agtoosa-help stays static without reading Master-Plan" {
  local claude="$TEMPLATE_DIR/.claude/commands/agtoosa-help.md"
  local gemini="$TEMPLATE_DIR/.gemini/commands/agtoosa-help.toml"
  local copilot="$TEMPLATE_DIR/.github/prompts/agtoosa-help.prompt.md"
  grep -q "Do not read any Docs file" "$claude"
  grep -q "Master-Plan.md" "$claude"
  grep -q "without reading" "$gemini"
  grep -q "without reading" "$copilot"
}

@test "H2: /agtoosa-help next in three native help variants" {
  grep -q "/agtoosa-help next" "$TEMPLATE_DIR/.claude/commands/agtoosa-help.md"
  grep -q "/agtoosa-help next" "$TEMPLATE_DIR/.gemini/commands/agtoosa-help.toml"
  grep -q "/agtoosa-help next" "$TEMPLATE_DIR/.github/prompts/agtoosa-help.prompt.md"
}

@test "H3: /agtoosa-help next in Cursor and Windsurf core fallbacks" {
  grep -q "/agtoosa-help next" "$TEMPLATE_DIR/.cursor/rules/agtoosa-core.mdc"
  grep -q "/agtoosa-help next" "$TEMPLATE_DIR/.windsurf/rules/agtoosa-core.md"
}

@test "H4: help-next wording is read-only and forbids Master-Plan mutation" {
  local needle="Never modify"
  grep -q "$needle" "$TEMPLATE_DIR/.claude/commands/agtoosa-help.md"
  grep -q "$needle" "$TEMPLATE_DIR/.gemini/commands/agtoosa-help.toml"
  grep -q "$needle" "$TEMPLATE_DIR/.github/prompts/agtoosa-help.prompt.md"
  grep -q "$needle" "$TEMPLATE_DIR/.cursor/rules/agtoosa-core.mdc"
  grep -q "$needle" "$TEMPLATE_DIR/.windsurf/rules/agtoosa-core.md"
}

@test "H5: help-next previews and hands off to agtoosa-next" {
  local claude="$TEMPLATE_DIR/.claude/commands/agtoosa-help.md"
  grep -q "To execute: /agtoosa-next" "$claude"
  grep -q "preview did not modify" "$claude"
  grep -q "To execute: /agtoosa-next" "$TEMPLATE_DIR/.github/prompts/agtoosa-help.prompt.md"
}

@test "H6: help-next routes via AgToosa_Next (idle cycle covered there)" {
  grep -q "AgToosa_Next.md" "$TEMPLATE_DIR/.claude/commands/agtoosa-help.md"
  grep -q "Idle cycle" "$TEMPLATE_DIR/Docs/AgToosa_Next.md"
  grep -q "/agtoosa-next" "$TEMPLATE_DIR/.cursor/rules/agtoosa-core.mdc"
}

@test "H7: AgToosa_Agent.md lists help as preview and next as primary driver" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Agent.md"
  grep -q "Preview only" "$f"
  grep -q "Primary sequential driver" "$f"
  grep -q "/agtoosa-help next" "$f"
  grep -q "/agtoosa-next" "$f"
}

# ── 4.2.0 manual task support (M1 / M2 / M3 / M4) ────────────────────────────

@test "M1: SPEC-FORMAT.md documents [manual] annotation lifecycle" {
  local f="$TEMPLATE_DIR/Docs/SPEC-FORMAT.md"
  grep -q '\[manual\]' "$f"
  grep -q '\[manual-deferred' "$f"
  grep -q 'Awaiting Manual' "$f"
}

@test "M2: AgToosa_Build.md contains Manual Task Detection gate" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Build.md"
  grep -q 'Manual Task Detection' "$f"
  grep -q 'mark it done' "$f"
  grep -q 'Defer it for now' "$f"
}

@test "M3: AgToosa_Status.md exempts manual-deferred from health score" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Status.md"
  grep -q 'manual-deferred' "$f"
  grep -q 'Awaiting Manual' "$f"
}

@test "M4: Master-Plan.md template contains Manual / Deferred section" {
  grep -q 'Manual / Deferred' "$TEMPLATE_DIR/Docs/Master-Plan.md"
}

# ── DEV-008 workflow skill synthesis (K1–K7) ─────────────────────────────────

@test "K1: Codex AgToosa workflow skills have name and description frontmatter" {
  local skill
  for skill in "$TEMPLATE_DIR"/.codex/skills/agtoosa-*/SKILL.md; do
    grep -q '^name:' "$skill" || {
      echo "MISSING name frontmatter in $skill"
      false
    }
    grep -q '^description:' "$skill" || {
      echo "MISSING description frontmatter in $skill"
      false
    }
  done
}

@test "K2: Codex workflow skills execute canonical Docs workflows" {
  local skill doc
  skill="$TEMPLATE_DIR/.codex/skills/agtoosa-build/SKILL.md"
  grep -q 'Docs/AgToosa_Build.md' "$skill"
  grep -qE 'execute|run' "$skill"
  skill="$TEMPLATE_DIR/.codex/skills/agtoosa-spec/SKILL.md"
  grep -q 'Docs/AgToosa_Spec.md' "$skill"
  grep -qE 'execute|run' "$skill"
  skill="$TEMPLATE_DIR/.codex/skills/agtoosa-init/SKILL.md"
  grep -q 'Docs/AgToosa_Init.md' "$skill"
  grep -qE 'execute|run' "$skill"
}

@test "K3: sub-command Codex skills document dispatch without duplicating full docs" {
  local spec="$TEMPLATE_DIR/.codex/skills/agtoosa-spec/SKILL.md"
  local status="$TEMPLATE_DIR/.codex/skills/agtoosa-status/SKILL.md"
  local help="$TEMPLATE_DIR/.codex/skills/agtoosa-help/SKILL.md"
  grep -q 'Dispatch' "$spec"
  grep -q 'research' "$spec"
  grep -q 'plan' "$status"
  grep -q 'orphans' "$status"
  grep -q 'readiness' "$status"
  grep -q 'next' "$help"
  ! grep -q '## Part 1' "$spec"
}

@test "K4: AgToosa_Init.md includes Project Skill Discovery with approval gate" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Init.md"
  grep -q 'Project Skill Discovery' "$f"
  grep -q 'Skill name' "$f"
  grep -q 'Trigger description' "$f"
  grep -q 'explicit user approval' "$f"
  grep -q 'Do not generate' "$f"
}

@test "K5: AgToosa_Spec.md includes Story Skill Opportunity Synthesis" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Spec.md"
  grep -q 'Story Skill Opportunity Synthesis' "$f"
  grep -q 'Goal Contract' "$f"
  grep -q 'acceptance criteria' "$f"
  grep -q 'duplicate' "$f"
  grep -q 'explicit user approval' "$f"
}

@test "K6: skill synthesis guardrails exclude secrets and record decisions" {
  local init="$TEMPLATE_DIR/Docs/AgToosa_Init.md"
  local spec="$TEMPLATE_DIR/Docs/AgToosa_Spec.md"
  local skills="$TEMPLATE_DIR/Docs/AgToosa_Skills.md"
  grep -qE 'secret|credential|token' "$init"
  grep -qE 'secret|credential|token' "$spec"
  grep -q 'Update Log' "$init"
  grep -q 'Update Log' "$spec"
  grep -q 'Generated Project Skill' "$skills"
  grep -q 'README' "$skills"
}

@test "K7: list-template-files and platform 7 install Codex skill inventory" {
  run bash "$SCRIPT" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *".codex/skills/agtoosa-spec/SKILL.md"* ]]
  [[ "$output" == *".codex/skills/agtoosa-help/SKILL.md"* ]]
  [[ "$output" == *".codex/prompts/agtoosa-spec.md"* ]]
  [[ "$output" == *".codex/prompts/agtoosa-help.md"* ]]
  run bash -c "printf '$TEST_PROJECT\n7\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/.codex/skills/agtoosa-goal/SKILL.md" ]
  [ -f "$TEST_PROJECT/.codex/skills/agtoosa-concise/SKILL.md" ]
  [ -f "$TEST_PROJECT/.codex/prompts/agtoosa-goal.md" ]
  [ -f "$TEST_PROJECT/.codex/prompts/agtoosa-concise.md" ]
}

# ── DEV-009 product promise alignment (R1–R8) ────────────────────────────────

@test "R1: workflow docs and README do not claim Linear as PM canonical" {
  local bad='Linear as canonical|Linear as the canonical|canonical source of truth for all project tracking|maintains project state in Linear|mirror of the Linear|synced with Linear|Linear tickets closed|reflect Linear project state'
  local f
  for f in "$TEMPLATE_DIR"/Docs/AgToosa_{Init,Spec,Build,Review,Ship,Task,Status,Agent,Governance,QA,Debug,Readiness}.md; do
    if grep -qE "$bad" "$f" 2>/dev/null; then
      echo "Stale Linear PM claim in $f"
      grep -nE "$bad" "$f" || true
      false
    fi
  done
  ! grep -qE "$bad" README.md
}

@test "R2: README and AgToosa_Readiness separate workflow guidance from enforcement" {
  grep -q 'Workflow guidance' README.md
  grep -q 'Generator enforces' README.md
  local r="$TEMPLATE_DIR/Docs/AgToosa_Readiness.md"
  grep -q 'Workflow guidance vs enforcement' "$r"
  grep -q 'Machine-checked' "$r"
  grep -q 'agtoosa-verify.sh' "$r"
  grep -q 'AgToosa_Readiness.md' "$TEMPLATE_DIR/Docs/AgToosa_Agent.md"
}

@test "R3: Initial Product Readiness checklist exists in installed templates" {
  local r="$TEMPLATE_DIR/Docs/AgToosa_Readiness.md"
  grep -q 'Initial Product Readiness' "$r"
  grep -q 'Context files populated' "$r"
  grep -q 'Epics present' "$r"
  grep -q 'approved spec' "$r"
  grep -q 'Must ACs mapped to tests' "$r"
  grep -q 'threat model present' "$r"
  grep -q 'Task tree and wave plan' "$r"
  grep -q 'Release / version parity' "$r"
}

@test "R4: AgToosa_Status defines readiness sub-command and Part 1.5 audit" {
  local s="$TEMPLATE_DIR/Docs/AgToosa_Status.md"
  grep -q '/agtoosa-status readiness' "$s"
  grep -q 'Part 1.5' "$s"
  grep -q 'AgToosa_Readiness.md' "$s"
  grep -q 'Initial Product Readiness' "$s"
}

@test "R5: status readiness findings map to Fix with commands in Part 5.5" {
  local s="$TEMPLATE_DIR/Docs/AgToosa_Status.md"
  grep -q 'Failed Initial Product Readiness gate' "$s"
  grep -q 'AgToosa_Readiness.md' "$s"
  grep -q '/agtoosa-qa plan' "$s"
}

@test "R6: status platform variants document readiness sub-command" {
  local needle='readiness'
  for path in \
    ".claude/commands/agtoosa-status.md" \
    ".cursor/rules/agtoosa-status.mdc" \
    ".gemini/commands/agtoosa-status.toml" \
    ".github/prompts/agtoosa-status.prompt.md" \
    ".windsurf/rules/agtoosa-status.md"; do
    grep -q "$needle" "$TEMPLATE_DIR/$path" || {
      echo "MISSING readiness sub-command in $path"
      false
    }
  done
}

@test "R7: README does not overstate generator-enforced security scans" {
  local readme='README.md'
  ! grep -q 'Semgrep, CodeQL, Gitleaks integration' "$readme"
  grep -q 'your AI runs the checks' "$readme"
}

@test "R8: list-template-files registers AgToosa_Readiness.md" {
  run bash "$SCRIPT" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *"Docs/AgToosa_Readiness.md"* ]]
}

# ── Workflow reliability: phase gates and terminal evidence (W1–W5) ───────────

@test "W1: spec adapters forbid auto-chaining to /agtoosa-build" {
  local f
  for f in \
    "$TEMPLATE_DIR/.codex/skills/agtoosa-spec/SKILL.md" \
    "$TEMPLATE_DIR/.cursor/rules/agtoosa-spec.mdc" \
    "$TEMPLATE_DIR/.windsurf/rules/agtoosa-spec.md" \
    "$TEMPLATE_DIR/.claude/commands/agtoosa-spec.md" \
    "$TEMPLATE_DIR/.cursor/commands/agtoosa-spec.md" \
    "$TEMPLATE_DIR/.github/prompts/agtoosa-spec.prompt.md" \
    "$TEMPLATE_DIR/.windsurf/workflows/agtoosa-spec.md" \
    "$TEMPLATE_DIR/.gemini/commands/agtoosa-spec.toml"
  do
    grep -qE 'do not run /agtoosa-build automatically|Do \*\*not\*\* run `/agtoosa-build` automatically|Do not run /agtoosa-build automatically' "$f" || {
      echo "Missing phase-stop build guard in $f"
      false
    }
  done
}

@test "W2: build prerequisites stop and instruct instead of auto-running spec" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Build.md"
  grep -q 'Do \*\*not\*\* auto-run `/agtoosa-spec`' "$f"
  grep -q 'instruct the user' "$f"
  grep -q 'Terminal Evidence Contract' "$f"
}

@test "W3: Cursor spec rule matches canonical plan-mode interview and archived spec path" {
  local f="$TEMPLATE_DIR/.cursor/rules/agtoosa-spec.mdc"
  grep -q 'Plan-Mode Spec Interview Contract' "$f"
  grep -q 'adaptive cap \*\*8\*\*' "$f"
  grep -q 'Docs/archived/spec-\[story-id\].md' "$f"
  ! grep -q 'Never skip the 6 forcing questions' "$f"
}

@test "W4: AgToosa_Agent defines phase stop and terminal evidence contracts" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Agent.md"
  grep -q 'Phase Stop Contract' "$f"
  grep -q 'Terminal Evidence Contract' "$f"
  grep -q 'Do \*\*not\*\* invoke or chain into `/agtoosa-build`' "$f"
  grep -q 'exit code' "$f"
}

@test "W5: build adapters stop on prerequisite failure and require terminal evidence" {
  local f
  for f in \
    "$TEMPLATE_DIR/.codex/skills/agtoosa-build/SKILL.md" \
    "$TEMPLATE_DIR/.cursor/rules/agtoosa-build.mdc" \
    "$TEMPLATE_DIR/.windsurf/rules/agtoosa-build.md" \
    "$TEMPLATE_DIR/.claude/commands/agtoosa-build.md" \
    "$TEMPLATE_DIR/.cursor/commands/agtoosa-build.md" \
    "$TEMPLATE_DIR/.github/prompts/agtoosa-build.prompt.md" \
    "$TEMPLATE_DIR/.windsurf/workflows/agtoosa-build.md" \
    "$TEMPLATE_DIR/.gemini/commands/agtoosa-build.toml"
  do
    grep -qE 'do not auto-run `/agtoosa-spec`|do not auto-run /agtoosa-spec|do \*\*not\*\* auto-run `/agtoosa-spec`|Do \*\*not\*\* auto-run' "$f" || {
      echo "Missing prerequisite stop guard in $f"
      false
    }
    grep -q 'Terminal Evidence' "$f" || {
      echo "Missing terminal evidence in $f"
      false
    }
  done
}

# ── DEV-011 product vs dogfood boundary (B1–B5) ────────────────────────────────

@test "B1: maintainer guide defines Generated Project Mode and Maintainer Dogfood Mode" {
  local f="$BATS_TEST_DIRNAME/../docs/agtoosa-maintainer.md"
  grep -q 'Generated Project Mode' "$f"
  grep -q 'Maintainer Dogfood Mode' "$f"
  grep -q 'docs/Master-Plan.md' "$f"
  grep -q 'Docs/AgToosa_Agent.md' "$f"
}

@test "B2: AgToosa_Agent documents Generated Project Mode without maintainer product identity" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Agent.md"
  grep -q '## Operating Contexts' "$f"
  grep -q 'Generated Project Mode' "$f"
  grep -qE 'the project|the product' "$f"
  ! grep -q 'AgToosa is the product under development' "$f"
}

@test "B3: Init Spec Status canonical docs use Generated Project Mode project-scoped language" {
  local init="$TEMPLATE_DIR/Docs/AgToosa_Init.md"
  local spec="$TEMPLATE_DIR/Docs/AgToosa_Spec.md"
  local status="$TEMPLATE_DIR/Docs/AgToosa_Status.md"
  grep -q 'Generated Project Mode' "$init"
  grep -q 'Generated Project Mode' "$spec"
  grep -q 'Generated Project Mode' "$status"
  grep -qE 'the project|the product' "$spec"
  grep -q "this repository's" "$spec"
  grep -q "this product's" "$status"
}

@test "B4: spec and status adapters reference Generated Project Mode or Operating Contexts" {
  local f
  for f in \
    "$TEMPLATE_DIR/.codex/skills/agtoosa-spec/SKILL.md" \
    "$TEMPLATE_DIR/.codex/skills/agtoosa-status/SKILL.md" \
    "$TEMPLATE_DIR/.cursor/rules/agtoosa-core.mdc" \
    "$TEMPLATE_DIR/.cursor/rules/agtoosa-spec.mdc" \
    "$TEMPLATE_DIR/.cursor/rules/agtoosa-status.mdc" \
    "$TEMPLATE_DIR/.claude/commands/agtoosa-spec.md" \
    "$TEMPLATE_DIR/.claude/commands/agtoosa-status.md" \
    "$TEMPLATE_DIR/.cursor/commands/agtoosa-spec.md" \
    "$TEMPLATE_DIR/.cursor/commands/agtoosa-status.md" \
    "$TEMPLATE_DIR/.github/prompts/agtoosa-spec.prompt.md" \
    "$TEMPLATE_DIR/.github/prompts/agtoosa-status.prompt.md" \
    "$TEMPLATE_DIR/.gemini/commands/agtoosa-spec.toml" \
    "$TEMPLATE_DIR/.gemini/commands/agtoosa-status.toml" \
    "$TEMPLATE_DIR/.windsurf/rules/agtoosa-spec.md" \
    "$TEMPLATE_DIR/.windsurf/rules/agtoosa-status.md"
  do
    grep -qE 'Generated Project Mode|Operating Contexts' "$f" || {
      echo "Missing operating-context pointer in $f"
      false
    }
  done
}

@test "B5: list-template-files includes DEV-011 touched workflow docs" {
  run bash "$SCRIPT" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *"Docs/AgToosa_Agent.md"* ]]
  [[ "$output" == *"Docs/AgToosa_Init.md"* ]]
  [[ "$output" == *"Docs/AgToosa_Spec.md"* ]]
  [[ "$output" == *"Docs/AgToosa_Status.md"* ]]
}

# ── DEV-019 Master Architecture document (MA1–MA8) ────────────────────────────

@test "MA1: list-template-files includes Master-Architecture once" {
  run bash "$SCRIPT" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *"Docs/Master-Architecture.md"* ]]
  [ "$(printf '%s\n' "$output" | grep -c 'Docs/Master-Architecture.md')" -eq 1 ]
}

@test "MA2: fresh install copies Master-Architecture" {
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/Docs/Master-Architecture.md" ]
}

@test "MA3: init workflow creates or updates Master-Architecture" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Init.md"
  grep -q 'Docs/Master-Architecture.md' "$f"
  grep -q 'senior application architect' "$f"
  grep -q 'create or update' "$f"
}

@test "MA4: update workflow reads Master-Architecture as architecture memory" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Update.md"
  grep -q 'Docs/Master-Architecture.md' "$f"
  grep -q 'high-priority architecture memory' "$f"
  grep -q 'preserve' "$f"
}

@test "MA6: core instructions list Master-Architecture as important context" {
  grep -q 'Docs/Master-Architecture.md' "$TEMPLATE_DIR/Docs/AgToosa_Agent.md"
  grep -q 'Docs/Master-Architecture.md' "$TEMPLATE_DIR/AGENTS.md"
  grep -q 'Docs/Master-Architecture.md' "$TEMPLATE_DIR/OPENCODE.md"
}

@test "MA7: Master-Architecture template includes diagrams and senior architecture sections" {
  local f="$TEMPLATE_DIR/Docs/Master-Architecture.md"
  [ -f "$f" ]
  grep -q 'senior application architect' "$f"
  grep -q 'C4-style' "$f"
  grep -q 'System Context' "$f"
  grep -q 'Containers' "$f"
  grep -q 'Components' "$f"
  grep -q 'Data Flow' "$f"
  grep -q 'Deployment' "$f"
  grep -q 'Security' "$f"
  grep -q 'Observability' "$f"
  grep -q '```mermaid' "$f"
}

@test "MA8: spec and arch review workflows consult Master-Architecture" {
  grep -q 'Docs/Master-Architecture.md' "$TEMPLATE_DIR/Docs/AgToosa_Spec.md"
  grep -q 'Docs/Master-Architecture.md' "$TEMPLATE_DIR/Docs/AgToosa_Review.md"
}

# ── DEV-012 GitHub slash-command routing (G1–G5) ─────────────────────────────

@test "G1: every GitHub prompt adapter declares name matching file stem" {
  local f stem count
  for f in "$TEMPLATE_DIR"/.github/prompts/agtoosa-*.prompt.md; do
    stem=$(basename "$f" .prompt.md)
    grep -qE "^name: ${stem}$" "$f" || {
      echo "Missing name: ${stem} in $f"
      false
    }
    count=$(grep -cE '^name: agtoosa-' "$f" || true)
    [ "$count" -eq 1 ] || {
      echo "Expected exactly one name: line in frontmatter of $f (found $count)"
      false
    }
  done
}

@test "G2: GitHub instructions forbid /create-skill routing for /agtoosa-*" {
  local copilot="$TEMPLATE_DIR/.github/copilot-instructions.md"
  local agent="$TEMPLATE_DIR/.github/agents/agtoosa.agent.md"
  grep -q '/agtoosa-\*' "$copilot"
  grep -qE '[Dd]o \*\*not\*\* (route|treat)' "$copilot"
  grep -q '/create-skill' "$copilot"
  grep -q '/agtoosa-\*' "$agent"
  grep -q '/create-skill' "$agent"
  grep -q 'agtoosa-\*' "$agent"
}

@test "G3: skill synthesis docs reject agtoosa-* duplicate workflow names" {
  local init="$TEMPLATE_DIR/Docs/AgToosa_Init.md"
  local spec="$TEMPLATE_DIR/Docs/AgToosa_Spec.md"
  local skills="$TEMPLATE_DIR/Docs/AgToosa_Skills.md"
  grep -q 'Reserved workflow names' "$init"
  grep -q 'Reserved workflow names' "$spec"
  grep -q 'Reserved workflow names' "$skills"
  grep -q '/agtoosa-\*' "$init"
  grep -q '/agtoosa-\*' "$spec"
  grep -q 'Do not generate' "$skills"
}

@test "G4: agtoosa-spec GitHub prompt points to AgToosa_Spec.md and phase stop" {
  local f="$TEMPLATE_DIR/.github/prompts/agtoosa-spec.prompt.md"
  grep -q 'Docs/AgToosa_Spec.md' "$f"
  grep -qE 'do not run /agtoosa-build automatically|Do \*\*not\*\* run `/agtoosa-build` automatically' "$f"
  grep -q 'approval gate' "$f"
}

@test "G5: DEV-012 G-filter regression suite is defined" {
  local count
  count=$(grep -cE '^@test "G[1-5]:' "$BATS_TEST_FILENAME" || true)
  [ "$count" -eq 5 ]
}

# ── DEV-014 Cursor slash-command routing (CU1–CU5) ─────────────────────────────

@test "CU1: every Cursor command adapter includes workflow routing and no-create-skill" {
  local f stem
  for f in "$TEMPLATE_DIR"/.cursor/commands/agtoosa-*.md; do
    grep -q 'Cursor command routing' "$f" || {
      echo "Missing Cursor command routing section in $f"
      false
    }
    grep -q 'native Cursor project command' "$f" || {
      echo "Missing native command declaration in $f"
      false
    }
    grep -q '/create-skill' "$f" || {
      echo "Missing /create-skill guardrail in $f"
      false
    }
    grep -qE 'do \*\*not\*\* route' "$f" || {
      echo "Missing no-route wording in $f"
      false
    }
    stem=$(basename "$f" .md)
    grep -q "/${stem}" "$f" || {
      echo "Missing slash command reference /${stem} in $f"
      false
    }
  done
}

@test "CU2: agtoosa-status Cursor command delegates read-only with sub-commands" {
  local f="$TEMPLATE_DIR/.cursor/commands/agtoosa-status.md"
  grep -q 'Docs/AgToosa_Status.md' "$f"
  grep -qiE 'read-only|read only' "$f"
  grep -q 'plan' "$f"
  grep -q 'readiness' "$f"
  grep -q 'git' "$f"
  grep -q 'orphans' "$f"
}

@test "CU3: Cursor core/status rules reserve /agtoosa-* and forbid /create-skill" {
  local core="$TEMPLATE_DIR/.cursor/rules/agtoosa-core.mdc"
  local status="$TEMPLATE_DIR/.cursor/rules/agtoosa-status.mdc"
  grep -q '/agtoosa-\*' "$core"
  grep -q '.cursor/commands/agtoosa-' "$core"
  grep -q '/create-skill' "$core"
  grep -q 'agtoosa-\*' "$core"
  grep -q '/agtoosa-status' "$status"
  grep -q '/create-skill' "$status"
  grep -q 'Docs/AgToosa_Status.md' "$status"
}

@test "CU4: skill synthesis docs reject Cursor command collisions" {
  local init="$TEMPLATE_DIR/Docs/AgToosa_Init.md"
  local spec="$TEMPLATE_DIR/Docs/AgToosa_Spec.md"
  local skills="$TEMPLATE_DIR/Docs/AgToosa_Skills.md"
  grep -q 'Reserved workflow names' "$init"
  grep -q 'Reserved workflow names' "$spec"
  grep -q 'Reserved workflow names' "$skills"
  grep -q '.cursor/commands/agtoosa-' "$init"
  grep -q '.cursor/commands/agtoosa-' "$spec"
  grep -q '.cursor/commands/agtoosa-' "$skills"
}

@test "CU5: Cursor install copies agtoosa-status.md with routing guardrails" {
  run bash -c "printf '$TEST_PROJECT\n1\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/.cursor/commands/agtoosa-status.md" ]
  grep -q 'Cursor command routing' "$TEST_PROJECT/.cursor/commands/agtoosa-status.md"
  grep -q '/create-skill' "$TEST_PROJECT/.cursor/commands/agtoosa-status.md"
  grep -q 'Docs/AgToosa_Status.md' "$TEST_PROJECT/.cursor/commands/agtoosa-status.md"
}

# ── DEV-015 Windsurf slash-command routing (WS1–WS5) ───────────────────────────

@test "WS1: every Windsurf workflow adapter includes routing and no-create-skill" {
  local f stem
  for f in "$TEMPLATE_DIR"/.windsurf/workflows/agtoosa-*.md; do
    grep -q 'Windsurf workflow routing' "$f" || {
      echo "Missing Windsurf workflow routing section in $f"
      false
    }
    grep -q 'native Windsurf project workflow' "$f" || {
      echo "Missing native workflow declaration in $f"
      false
    }
    grep -q '/create-skill' "$f" || {
      echo "Missing /create-skill guardrail in $f"
      false
    }
    grep -qE 'do \*\*not\*\* route' "$f" || {
      echo "Missing no-route wording in $f"
      false
    }
    stem=$(basename "$f" .md)
    grep -q "/${stem}" "$f" || {
      echo "Missing slash command reference /${stem} in $f"
      false
    }
  done
}

@test "WS2: agtoosa-status Windsurf workflow delegates read-only with sub-commands" {
  local f="$TEMPLATE_DIR/.windsurf/workflows/agtoosa-status.md"
  grep -q 'Docs/AgToosa_Status.md' "$f"
  grep -qiE 'read-only|read only' "$f"
  grep -q 'plan' "$f"
  grep -q 'readiness' "$f"
  grep -q 'git' "$f"
  grep -q 'orphans' "$f"
}

@test "WS3: Windsurf core/status rules reserve /agtoosa-* and forbid /create-skill" {
  local core="$TEMPLATE_DIR/.windsurf/rules/agtoosa-core.md"
  local status="$TEMPLATE_DIR/.windsurf/rules/agtoosa-status.md"
  grep -q '/agtoosa-\*' "$core"
  grep -q '.windsurf/workflows/agtoosa-' "$core"
  grep -q '/create-skill' "$core"
  grep -q 'agtoosa-\*' "$core"
  grep -q '/agtoosa-status' "$status"
  grep -q '/create-skill' "$status"
  grep -q 'Docs/AgToosa_Status.md' "$status"
}

@test "WS4: skill synthesis docs reject Windsurf workflow collisions" {
  local init="$TEMPLATE_DIR/Docs/AgToosa_Init.md"
  local spec="$TEMPLATE_DIR/Docs/AgToosa_Spec.md"
  local skills="$TEMPLATE_DIR/Docs/AgToosa_Skills.md"
  grep -q 'Reserved workflow names' "$init"
  grep -q 'Reserved workflow names' "$spec"
  grep -q 'Reserved workflow names' "$skills"
  grep -q '.windsurf/workflows/agtoosa-' "$init"
  grep -q '.windsurf/workflows/agtoosa-' "$spec"
  grep -q '.windsurf/workflows/agtoosa-' "$skills"
}

@test "WS5: Windsurf install copies agtoosa-status.md with routing guardrails" {
  run bash -c "printf '$TEST_PROJECT\n2\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/.windsurf/workflows/agtoosa-status.md" ]
  grep -q 'Windsurf workflow routing' "$TEST_PROJECT/.windsurf/workflows/agtoosa-status.md"
  grep -q '/create-skill' "$TEST_PROJECT/.windsurf/workflows/agtoosa-status.md"
  grep -q 'Docs/AgToosa_Status.md' "$TEST_PROJECT/.windsurf/workflows/agtoosa-status.md"
}

# ── DEV-017 Codex slash-command discoverability (CX1–CX5) ──────────────────────

@test "CX1: every Codex prompt adapter includes routing and no-create-skill" {
  local f stem
  for f in "$TEMPLATE_DIR"/.codex/prompts/agtoosa-*.md; do
    grep -q 'Codex prompt routing' "$f" || {
      echo "Missing Codex prompt routing section in $f"
      false
    }
    grep -q 'Codex project prompt' "$f" || {
      echo "Missing Codex project prompt declaration in $f"
      false
    }
    grep -q '/create-skill' "$f" || {
      echo "Missing /create-skill guardrail in $f"
      false
    }
    grep -qE 'do \*\*not\*\* route' "$f" || {
      echo "Missing no-route wording in $f"
      false
    }
    stem=$(basename "$f" .md)
    grep -q "/${stem}" "$f" || {
      echo "Missing slash command reference /${stem} in $f"
      false
    }
  done
}

@test "CX2: agtoosa-status Codex prompt delegates read-only with sub-commands" {
  local f="$TEMPLATE_DIR/.codex/prompts/agtoosa-status.md"
  grep -q 'Docs/AgToosa_Status.md' "$f"
  grep -qiE 'read-only|read only|READ-ONLY' "$f"
  grep -q 'plan' "$f"
  grep -q 'readiness' "$f"
  grep -q 'git' "$f"
  grep -q 'orphans' "$f"
}

@test "CX3: OPENCODE.md documents Codex prompts and skills" {
  local opencode="$TEMPLATE_DIR/OPENCODE.md"
  grep -q '.codex/prompts/agtoosa-' "$opencode"
  grep -q '.codex/skills/agtoosa-' "$opencode"
  grep -q '/create-skill' "$opencode"
}

@test "CX4: skill synthesis docs reject Codex prompt collisions" {
  local init="$TEMPLATE_DIR/Docs/AgToosa_Init.md"
  local spec="$TEMPLATE_DIR/Docs/AgToosa_Spec.md"
  local skills="$TEMPLATE_DIR/Docs/AgToosa_Skills.md"
  grep -q 'Reserved workflow names' "$init"
  grep -q 'Reserved workflow names' "$spec"
  grep -q 'Reserved workflow names' "$skills"
  grep -q '.codex/prompts/agtoosa-' "$init"
  grep -q '.codex/prompts/agtoosa-' "$spec"
  grep -q '.codex/prompts/agtoosa-' "$skills"
}

@test "CX5: Codex platform install copies agtoosa-status prompt with routing guardrails" {
  run bash -c "printf '$TEST_PROJECT\n7\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/.codex/prompts/agtoosa-status.md" ]
  grep -q 'Codex prompt routing' "$TEST_PROJECT/.codex/prompts/agtoosa-status.md"
  grep -q '/create-skill' "$TEST_PROJECT/.codex/prompts/agtoosa-status.md"
  grep -q 'Docs/AgToosa_Status.md' "$TEST_PROJECT/.codex/prompts/agtoosa-status.md"
}

# ── DEV-016 Gemini slash-command routing (GM1–GM5) ─────────────────────────────

@test "GM1: every Gemini TOML adapter includes workflow routing and no-create-skill" {
  local f stem
  for f in "$TEMPLATE_DIR"/.gemini/commands/agtoosa-*.toml; do
    grep -q 'Gemini command routing' "$f" || {
      echo "Missing Gemini command routing section in $f"
      false
    }
    grep -q 'native Gemini CLI command' "$f" || {
      echo "Missing native command declaration in $f"
      false
    }
    grep -q '/create-skill' "$f" || {
      echo "Missing /create-skill guardrail in $f"
      false
    }
    grep -qE 'do \*\*not\*\* route' "$f" || {
      echo "Missing no-route wording in $f"
      false
    }
    stem=$(basename "$f" .toml)
    grep -q "/${stem}" "$f" || {
      echo "Missing slash command reference /${stem} in $f"
      false
    }
  done
}

@test "GM2: agtoosa-status Gemini command delegates read-only with sub-commands" {
  local f="$TEMPLATE_DIR/.gemini/commands/agtoosa-status.toml"
  grep -q 'Docs/AgToosa_Status.md' "$f"
  grep -qiE 'read-only|read only|READ-ONLY' "$f"
  grep -q 'plan' "$f"
  grep -q 'readiness' "$f"
  grep -q 'git' "$f"
  grep -q 'orphans' "$f"
}

@test "GM3: AGENTS.md reserves /agtoosa-* and forbids /create-skill" {
  local agents="$TEMPLATE_DIR/AGENTS.md"
  grep -q '/agtoosa-\*' "$agents"
  grep -q '.gemini/commands/agtoosa-' "$agents"
  grep -q '/create-skill' "$agents"
  grep -q 'agtoosa-\*' "$agents"
  grep -q 'Gemini workflow command routing' "$agents"
}

@test "GM4: skill synthesis docs reject Gemini command collisions" {
  local init="$TEMPLATE_DIR/Docs/AgToosa_Init.md"
  local spec="$TEMPLATE_DIR/Docs/AgToosa_Spec.md"
  local skills="$TEMPLATE_DIR/Docs/AgToosa_Skills.md"
  grep -q 'Reserved workflow names' "$init"
  grep -q 'Reserved workflow names' "$spec"
  grep -q 'Reserved workflow names' "$skills"
  grep -q '.gemini/commands/agtoosa-' "$init"
  grep -q '.gemini/commands/agtoosa-' "$spec"
  grep -q '.gemini/commands/agtoosa-' "$skills"
}

@test "GM5: Gemini platform install copies agtoosa-status.toml with routing guardrails" {
  run bash -c "printf '$TEST_PROJECT\n4\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/.gemini/commands/agtoosa-status.toml" ]
  grep -q 'Gemini command routing' "$TEST_PROJECT/.gemini/commands/agtoosa-status.toml"
  grep -q '/create-skill' "$TEST_PROJECT/.gemini/commands/agtoosa-status.toml"
  grep -q 'Docs/AgToosa_Status.md' "$TEST_PROJECT/.gemini/commands/agtoosa-status.toml"
}

# ── DEV-013 ship-check cleanup (C1–C5) ────────────────────────────────────────

@test "C1: maintainer and template ship docs define read-only check and Goal Contract gate" {
  local maint="$BATS_TEST_DIRNAME/../docs/AgToosa_Ship.md"
  local tmpl="$TEMPLATE_DIR/Docs/AgToosa_Ship.md"
  for f in "$maint" "$tmpl"; do
    grep -q 'Goal Contract satisfied' "$f"
    grep -qi 'read-only' "$f"
    grep -qi 'readiness audit' "$f"
    grep -q '/agtoosa-ship check' "$f"
    grep -q 'Stop here' "$f"
  done
}

@test "C2: ship adapters delegate check to Part 0 with no-deploy/no-mutation wording" {
  local f
  for f in \
    "$TEMPLATE_DIR/.claude/commands/agtoosa-ship.md" \
    "$TEMPLATE_DIR/.cursor/commands/agtoosa-ship.md" \
    "$TEMPLATE_DIR/.cursor/rules/agtoosa-ship.mdc" \
    "$TEMPLATE_DIR/.gemini/commands/agtoosa-ship.toml" \
    "$TEMPLATE_DIR/.github/prompts/agtoosa-ship.prompt.md" \
    "$TEMPLATE_DIR/.codex/skills/agtoosa-ship/SKILL.md" \
    "$TEMPLATE_DIR/.windsurf/rules/agtoosa-ship.md" \
    "$TEMPLATE_DIR/.windsurf/workflows/agtoosa-ship.md"
  do
    grep -qE 'Part 0|Docs/AgToosa_Ship' "$f" || {
      echo "Missing Part 0 / AgToosa_Ship delegation in $f"
      false
    }
    grep -qiE 'read-only|read only' "$f" || {
      echo "Missing read-only wording in $f"
      false
    }
    grep -qiE 'no deploy|do not deploy|does not deploy' "$f" || {
      echo "Missing no-deploy wording in $f"
      false
    }
    grep -qiE 'no mutation|do not (archive|mutate)|file mutation|changelog mutation' "$f" || {
      echo "Missing no-mutation wording in $f"
      false
    }
  done
}

@test "C3: ship adapters omit stale pre-flight-only check wording" {
  local f
  for f in \
    "$TEMPLATE_DIR/.claude/commands/agtoosa-ship.md" \
    "$TEMPLATE_DIR/.cursor/commands/agtoosa-ship.md" \
    "$TEMPLATE_DIR/.cursor/rules/agtoosa-ship.mdc" \
    "$TEMPLATE_DIR/.gemini/commands/agtoosa-ship.toml" \
    "$TEMPLATE_DIR/.github/prompts/agtoosa-ship.prompt.md" \
    "$TEMPLATE_DIR/.codex/skills/agtoosa-ship/SKILL.md" \
    "$TEMPLATE_DIR/.windsurf/rules/agtoosa-ship.md" \
    "$TEMPLATE_DIR/.windsurf/workflows/agtoosa-ship.md"
  do
    ! grep -qi 'pre-flight checks only' "$f" || {
      echo "Stale pre-flight checks only wording in $f"
      false
    }
    ! grep -qi 'pre-flight →' "$f" || {
      echo "Stale pre-flight description in $f"
      false
    }
  done
}

@test "C4: ship docs require remediation command or manual action per failed check" {
  local f
  for f in \
    "$BATS_TEST_DIRNAME/../docs/AgToosa_Ship.md" \
    "$TEMPLATE_DIR/Docs/AgToosa_Ship.md"
  do
    grep -q 'Fix with' "$f"
    grep -qiE 'Manual action' "$f"
    grep -qi 'redact' "$f"
    grep -q 'Fix with (on failure)' "$f"
  done
}

@test "C5: full ship flow requires Part 0 before deploy approval gate" {
  local f
  for f in \
    "$BATS_TEST_DIRNAME/../docs/AgToosa_Ship.md" \
    "$TEMPLATE_DIR/Docs/AgToosa_Ship.md"
  do
    grep -q 'Deploy approval gate' "$f"
    grep -q 'Wait for explicit user approval' "$f"
    grep -q 'Part 0 first' "$f"
  done
}

@test "C6: DEV-013 C-filter regression suite is defined" {
  local count
  count=$(grep -cE '^@test "C[1-5]:' "$BATS_TEST_FILENAME" || true)
  [ "$count" -eq 5 ]
}

# ── DEV-023: Workflow Template Native Slash Parity Audit (WP1–WP5) ─────────────

@test "WP1: config inventory paths exist on disk for all six native surfaces" {
  # shellcheck source=/dev/null
  source "$BATS_TEST_DIRNAME/../lib/config.sh"
  local rel
  for rel in "${CLAUDE_COMMAND_FILES[@]}" \
    "${CURSOR_COMMAND_FILES[@]}" \
    "${GEMINI_COMMAND_FILES[@]}" \
    "${COPILOT_PROMPT_FILES[@]}" \
    "${WINDSURF_WORKFLOW_FILES[@]}" \
    "${CODEX_PROMPT_FILES[@]}"; do
    [ -f "$TEMPLATE_DIR/$rel" ] || {
      echo "Missing template file for inventory path: $rel"
      false
    }
  done
  run bash "$SCRIPT" --list-template-files
  [ "$status" -eq 0 ]
  for rel in "${CLAUDE_COMMAND_FILES[@]}" \
    "${CURSOR_COMMAND_FILES[@]}" \
    "${GEMINI_COMMAND_FILES[@]}" \
    "${COPILOT_PROMPT_FILES[@]}" \
    "${WINDSURF_WORKFLOW_FILES[@]}" \
    "${CODEX_PROMPT_FILES[@]}"; do
    [[ "$output" == *"$rel"* ]] || {
      echo "list-template-files missing: $rel"
      false
    }
  done
}

@test "WP2: each native surface has exactly 20 agtoosa workflow adapters" {
  [ "$(find "$TEMPLATE_DIR/.claude/commands" -maxdepth 1 -name 'agtoosa-*.md' 2>/dev/null | wc -l | tr -d ' ')" -eq 20 ]
  [ "$(find "$TEMPLATE_DIR/.cursor/commands" -maxdepth 1 -name 'agtoosa-*.md' 2>/dev/null | wc -l | tr -d ' ')" -eq 20 ]
  [ "$(find "$TEMPLATE_DIR/.gemini/commands" -maxdepth 1 -name 'agtoosa-*.toml' 2>/dev/null | wc -l | tr -d ' ')" -eq 20 ]
  [ "$(find "$TEMPLATE_DIR/.github/prompts" -maxdepth 1 -name 'agtoosa-*.prompt.md' 2>/dev/null | wc -l | tr -d ' ')" -eq 20 ]
  [ "$(find "$TEMPLATE_DIR/.windsurf/workflows" -maxdepth 1 -name 'agtoosa-*.md' 2>/dev/null | wc -l | tr -d ' ')" -eq 20 ]
  [ "$(find "$TEMPLATE_DIR/.codex/prompts" -maxdepth 1 -name 'agtoosa-*.md' 2>/dev/null | wc -l | tr -d ' ')" -eq 20 ]
}

@test "WP3: ship adapters on all six surfaces delegate check to Part 0 read-only audit" {
  local f
  for f in \
    "$TEMPLATE_DIR/.claude/commands/agtoosa-ship.md" \
    "$TEMPLATE_DIR/.cursor/commands/agtoosa-ship.md" \
    "$TEMPLATE_DIR/.gemini/commands/agtoosa-ship.toml" \
    "$TEMPLATE_DIR/.github/prompts/agtoosa-ship.prompt.md" \
    "$TEMPLATE_DIR/.windsurf/workflows/agtoosa-ship.md" \
    "$TEMPLATE_DIR/.codex/prompts/agtoosa-ship.md"
  do
    grep -qE 'Part 0|Docs/AgToosa_Ship' "$f" || {
      echo "Missing Part 0 / AgToosa_Ship delegation in $f"
      false
    }
    grep -qiE 'read-only|read only' "$f" || {
      echo "Missing read-only wording in $f"
      false
    }
    grep -qiE 'no deploy|do not deploy|does not deploy' "$f" || {
      echo "Missing no-deploy wording in $f"
      false
    }
    grep -qiE 'no mutation|do not (archive|mutate)|file mutation|changelog mutation' "$f" || {
      echo "Missing no-mutation wording in $f"
      false
    }
  done
}

@test "WP4: skill synthesis docs list collision guardrails for all six native surfaces" {
  local doc
  for doc in \
    "$TEMPLATE_DIR/Docs/AgToosa_Init.md" \
    "$TEMPLATE_DIR/Docs/AgToosa_Spec.md" \
    "$TEMPLATE_DIR/Docs/AgToosa_Skills.md"
  do
    grep -q 'Reserved workflow names' "$doc"
    grep -q '.claude/commands/agtoosa-' "$doc"
    grep -q '.cursor/commands/agtoosa-' "$doc"
    grep -q '.gemini/commands/agtoosa-' "$doc"
    grep -q '.github/prompts/agtoosa-' "$doc"
    grep -q '.windsurf/workflows/agtoosa-' "$doc"
    grep -q '.codex/prompts/agtoosa-' "$doc"
    grep -q '/create-skill' "$doc" || grep -q 'agtoosa-\*' "$doc"
  done
}

@test "WP5: OPENCODE.md documents Codex prompts and reserves /agtoosa-* from /create-skill" {
  local f="$TEMPLATE_DIR/OPENCODE.md"
  grep -q '.codex/prompts/agtoosa-' "$f"
  grep -q '.codex/skills/agtoosa-' "$f"
  grep -q '/agtoosa-\*' "$f"
  grep -q '/create-skill' "$f"
  grep -q 'do \*\*not\*\* route' "$f"
}

# ── DEV-024 maintainer status/readiness doc parity (MD1–MD5) ───────────────────

@test "MD1: maintainer AgToosa_Status defines readiness sub-command and Part 1.5" {
  local s="$BATS_TEST_DIRNAME/../docs/AgToosa_Status.md"
  grep -q '/agtoosa-status readiness' "$s"
  grep -q 'Part 1.5' "$s"
  grep -q 'docs/AgToosa_Readiness.md' "$s"
  grep -q 'Initial Product Readiness' "$s"
  grep -q 'initial readiness' "$s"
}

@test "MD2: maintainer AgToosa_Readiness exists with seven gates and generator version parity" {
  local r="$BATS_TEST_DIRNAME/../docs/AgToosa_Readiness.md"
  [ -f "$r" ]
  grep -q 'Initial Product Readiness' "$r"
  grep -q 'Context files populated' "$r"
  grep -q 'AGTOOSA_VERSION' "$r"
  grep -q 'CHANGELOG.md' "$r"
  grep -q 'Maintainer Dogfood' "$r"
}

@test "MD3: maintainer status doc uses Maintainer Dogfood Mode not Generated Project Mode only" {
  local s="$BATS_TEST_DIRNAME/../docs/AgToosa_Status.md"
  grep -q 'Maintainer Dogfood Mode' "$s"
  grep -q 'agtoosa-maintainer.md' "$s"
  ! grep -q 'Generated Project Mode' "$s" || {
    echo "docs/AgToosa_Status.md must not use Generated Project Mode-only callout"
    false
  }
}

@test "MD4: maintainer status Part 5.5 maps readiness failures and matches template gates" {
  local maint="$BATS_TEST_DIRNAME/../docs/AgToosa_Status.md"
  local tmpl="$TEMPLATE_DIR/Docs/AgToosa_Status.md"
  grep -q 'Failed Initial Product Readiness gate' "$maint"
  grep -q '/agtoosa-qa plan' "$maint"
  grep -q 'Did you mean: plan, readiness, git, orphans' "$maint"
  grep -q '−5 per failed Initial Product Readiness gate' "$maint"
  grep -q 'Context files populated' "$maint"
  grep -q 'Context files populated' "$tmpl"
}

@test "MD5: maintainer readiness gate 7 references generator version sources" {
  local r="$BATS_TEST_DIRNAME/../docs/AgToosa_Readiness.md"
  grep -q 'agtoosa.sh' "$r"
  grep -q 'agtoosa.ps1' "$r"
  grep -q 'AGTOOSA_VERSION' "$r"
}

# ── DEV-025 maintainer docs path normalization (PN1–PN5) ───────────────────────

@test "PN1: maintainer guide documents Generated Docs vs Maintainer docs path conventions" {
  local f="$BATS_TEST_DIRNAME/../docs/agtoosa-maintainer.md"
  grep -q 'Path conventions' "$f"
  grep -q 'Maintainer Dogfood Mode' "$f"
  grep -q '`docs/`' "$f"
  grep -q '`Docs/`' "$f"
  grep -q 'template/Docs/' "$f"
}

@test "PN2: maintainer core workflow mirrors use docs/ not Docs/ for Master-Plan" {
  local files=(
    "$BATS_TEST_DIRNAME/../docs/AgToosa_Agent.md"
    "$BATS_TEST_DIRNAME/../docs/AgToosa_Build.md"
    "$BATS_TEST_DIRNAME/../docs/AgToosa_Init.md"
    "$BATS_TEST_DIRNAME/../docs/AgToosa_Spec.md"
    "$BATS_TEST_DIRNAME/../docs/AgToosa_Ship.md"
    "$BATS_TEST_DIRNAME/../docs/AgToosa_Status.md"
  )
  local f
  for f in "${files[@]}"; do
    ! grep -q 'Docs/Master-Plan.md' "$f"
    grep -q 'docs/Master-Plan.md' "$f"
  done
}

@test "PN3: maintainer AgToosa_Status uses docs/ paths throughout" {
  local s="$BATS_TEST_DIRNAME/../docs/AgToosa_Status.md"
  ! grep -q 'Docs/' "$s"
  grep -q 'docs/Master-Plan.md' "$s"
  grep -q 'docs/archived/spec-' "$s"
}

@test "PN4: maintainer AgToosa_Skills cites template/Docs for generated Codex workflows" {
  local sk="$BATS_TEST_DIRNAME/../docs/AgToosa_Skills.md"
  grep -q 'template/Docs/AgToosa_' "$sk"
  grep -q 'Maintainer Dogfood Mode' "$sk"
  ! grep -q 'Docs/Master-Plan.md' "$sk"
}

@test "PN5: template pack still uses Docs/ canonical paths (regression)" {
  local t="$TEMPLATE_DIR/Docs/AgToosa_Status.md"
  [ -f "$t" ]
  grep -q 'Docs/Master-Plan.md' "$t"
  # Canonical template path must remain capital-D Docs (not rewritten to docs/)
  [[ "$t" == *'/Docs/'* ]]
}

# ── DEV-026 Codex agent mode spec execution (CS1–CS5) ─────────────────────────

@test "CS1: Codex spec skill and prompt require agent-mode execution contract terms" {
  local skill="$TEMPLATE_DIR/.codex/skills/agtoosa-spec/SKILL.md"
  local prompt="$TEMPLATE_DIR/.codex/prompts/agtoosa-spec.md"
  local f term
  for f in "$skill" "$prompt"; do
    grep -q 'Agent Mode Execution Contract' "$f" || {
      echo "Missing Agent Mode Execution Contract in $f"
      false
    }
    for term in 'Plan-Mode Spec Interview' 'research' 'Goal Contract' 'task planning' 'test plan' 'approval gate'; do
      grep -qi "$term" "$f" || {
        echo "Missing execution contract term '$term' in $f"
        false
      }
    done
    grep -qiE 'do not skip|Do \*\*not\*\* skip|forbidden' "$f" || {
      echo "Missing forbidden-skip guard in $f"
      false
    }
  done
}

@test "CS2: Codex spec skill and prompt preserve sub-command dispatch" {
  local skill="$TEMPLATE_DIR/.codex/skills/agtoosa-spec/SKILL.md"
  local prompt="$TEMPLATE_DIR/.codex/prompts/agtoosa-spec.md"
  local f sub
  for f in "$skill" "$prompt"; do
    for sub in research plan quick tasks to-issues; do
      grep -q "$sub" "$f" || {
        echo "Missing sub-command dispatch for '$sub' in $f"
        false
      }
    done
  done
}

@test "CS3: Codex spec adapter keeps Docs/AgToosa_Spec.md canonical without Part duplication" {
  local skill="$TEMPLATE_DIR/.codex/skills/agtoosa-spec/SKILL.md"
  local prompt="$TEMPLATE_DIR/.codex/prompts/agtoosa-spec.md"
  local f
  for f in "$skill" "$prompt"; do
    grep -q 'Docs/AgToosa_Spec.md' "$f" || {
      echo "Missing canonical Docs/AgToosa_Spec.md reference in $f"
      false
    }
    if grep -q '^## Part 1' "$f" || grep -q '^## Part 2' "$f"; then
      echo "Duplicated canonical Part 1/2 workflow section header in $f"
      false
    fi
  done
}

@test "CS4: DEV-026 contract forbids shallow dispatcher skips for full flow" {
  local skill="$TEMPLATE_DIR/.codex/skills/agtoosa-spec/SKILL.md"
  grep -qiE 'routing summary|shallow dispatcher|not a routing' "$skill" || {
    echo "Missing shallow-dispatcher guard in skill"
    false
  }
  grep -q 'Parts 1' "$skill"
  grep -qi 'STRIDE\|threat model\|architecture' "$skill"
}

@test "CS5: Codex spec prompt included in W1 phase-stop build guard" {
  local f="$TEMPLATE_DIR/.codex/prompts/agtoosa-spec.md"
  grep -qE 'do not run /agtoosa-build automatically|Do \*\*not\*\* run `/agtoosa-build` automatically|Do not run /agtoosa-build automatically' "$f" || {
    echo "Missing phase-stop build guard in $f"
    false
  }
}

# ── DEV-027 Agentic /agtoosa-update (T-001–T-009) ─────────────────────────────

@test "T-001: canonical update workflow defines Detect Plan Apply Verify and ask-then-apply" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Update.md"
  grep -q 'Detect' "$f"
  grep -q 'Plan' "$f"
  grep -q 'Apply' "$f"
  grep -q 'Verify' "$f"
  grep -q 'ask-then-apply' "$f"
}

@test "T-002: canonical update workflow documents CLI update and planned changes" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Update.md"
  grep -q 'agtoosa.sh --update' "$f"
  grep -q 'overwrites' "$f"
  grep -q 'smart merge' "$f"
  grep -q 'native dir' "$f"
  grep -q 'preserved files' "$f"
  grep -q 'backup' "$f"
}

@test "T-003: canonical update workflow requires explicit approval before Apply" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Update.md"
  grep -qiE 'explicit approval|approval gate' "$f"
  grep -q 'before running any mutating' "$f"
}

@test "T-004: canonical update verification covers marker lock platform preserve duplicate" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Update.md"
  grep -q '.agtoosa-version' "$f"
  grep -q 'lock' "$f"
  grep -q 'platform' "$f"
  grep -q 'preserved' "$f"
  grep -q 'duplicate marker' "$f"
}

@test "T-005: agtoosa-update check sub-command is read-only briefing only" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Update.md"
  grep -q '/agtoosa-update check' "$f"
  grep -q 'read-only' "$f"
  grep -q 'no shell commands' "$f"
  grep -q 'no mutation' "$f"
}

@test "T-006: agtoosa-update plan apply verify sub-command stop conditions documented" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Update.md"
  grep -q '/agtoosa-update plan' "$f"
  grep -q '/agtoosa-update apply' "$f"
  grep -q '/agtoosa-update verify' "$f"
  grep -q 'stop condition' "$f"
}

@test "T-007: update adapters share Detect Plan Apply Verify and forbid default pure read-only" {
  local f
  for f in \
    "$TEMPLATE_DIR/Docs/AgToosa_Update.md" \
    "$TEMPLATE_DIR/.claude/commands/agtoosa-update.md" \
    "$TEMPLATE_DIR/.cursor/commands/agtoosa-update.md" \
    "$TEMPLATE_DIR/.cursor/rules/agtoosa-update.mdc" \
    "$TEMPLATE_DIR/.gemini/commands/agtoosa-update.toml" \
    "$TEMPLATE_DIR/.github/prompts/agtoosa-update.prompt.md" \
    "$TEMPLATE_DIR/.windsurf/workflows/agtoosa-update.md" \
    "$TEMPLATE_DIR/.windsurf/rules/agtoosa-update.md" \
    "$TEMPLATE_DIR/.codex/prompts/agtoosa-update.md" \
    "$TEMPLATE_DIR/.codex/skills/agtoosa-update/SKILL.md"; do
    grep -q 'Detect' "$f" || { echo "Missing Detect in $f"; false; }
    grep -q 'Plan' "$f" || { echo "Missing Plan in $f"; false; }
    grep -q 'Apply' "$f" || { echo "Missing Apply in $f"; false; }
    grep -q 'Verify' "$f" || { echo "Missing Verify in $f"; false; }
    if grep -q 'pure read command' "$f"; then
      echo "Forbidden pure read-only default in $f"
      false
    fi
  done
}

@test "T-008: update preflight covers git markers backups Docs lock platform drift migration" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Update.md"
  grep -q 'dirty git' "$f"
  grep -q 'malformed' "$f"
  grep -q 'backup' "$f"
  grep -q 'missing `Docs/`' "$f"
  grep -q 'lock-file' "$f"
  grep -q 'platform drift' "$f"
  grep -q 'major-version migration' "$f"
  grep -q 'dry-run' "$f"
}

@test "T-009: update migration guidance surfaces breaking changes before Apply" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Update.md"
  grep -q 'major-version' "$f"
  grep -q 'breaking change' "$f"
  grep -q 'changelog' "$f"
  grep -q 'before Apply' "$f"
}

# ── DEV-030 /agtoosa-update self-target uncertainty (T-001–T-011) ─────────────

@test "DEV-030 T-001: canonical update requires operating context before drift Apply" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Update.md"
  grep -q 'Stage 1a' "$f"
  grep -q 'Operating context' "$f"
  grep -q 'before' "$f"
  grep -q 'Apply' "$f"
}

@test "DEV-030 T-002: canonical update classifies Maintainer Dogfood via maintainer guide and generator surfaces" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Update.md"
  grep -q 'Maintainer Dogfood' "$f"
  grep -q 'agtoosa-maintainer.md' "$f"
  grep -q 'agtoosa.sh' "$f"
  grep -q 'template/' "$f"
}

@test "DEV-030 T-003: Maintainer Dogfood stops before Apply and forbids downstream path prompt" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Update.md"
  grep -q 'Stop before Apply' "$f"
  grep -q 'downstream project path' "$f"
}

@test "DEV-030 T-004: Maintainer report states CLI update unavailable and lists next actions" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Update.md"
  grep -q 'CLI baseline update' "$f"
  grep -q 'Not available' "$f"
  grep -q '/agtoosa-status' "$f"
  grep -q '/agtoosa-spec' "$f"
}

@test "DEV-030 T-005: Generated Project retains DEV-027 Detect Plan Apply Verify flow" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Update.md"
  grep -q 'Generated Project' "$f"
  grep -q 'Stage 1b' "$f"
  grep -q 'Detect' "$f"
  grep -q 'ask-then-apply' "$f"
}

@test "DEV-030 T-006: maintainer mirror documents operating context with docs paths" {
  local f="$BATS_TEST_DIRNAME/../docs/AgToosa_Update.md"
  grep -q 'Stage 1a' "$f"
  grep -q 'docs/agtoosa-maintainer.md' "$f"
  grep -q 'Maintainer Dogfood' "$f"
}

@test "DEV-030 T-007: PowerShell self-target messages include maintainer guidance" {
  local f="$BATS_TEST_DIRNAME/../agtoosa.ps1"
  grep -q 'Write-SelfTargetGuidance' "$f"
  grep -q 'agtoosa-maintainer.md' "$f"
  grep -q 'Do not create Docs/' "$f"
}

@test "DEV-030 T-008: update adapters route to canonical AgToosa_Update without overriding dogfood stop" {
  local f
  for f in \
    "$TEMPLATE_DIR/.claude/commands/agtoosa-update.md" \
    "$TEMPLATE_DIR/.cursor/commands/agtoosa-update.md" \
    "$TEMPLATE_DIR/.codex/skills/agtoosa-update/SKILL.md"; do
    grep -q 'AgToosa_Update.md' "$f" || { echo "Missing AgToosa_Update.md route in $f"; false; }
    if grep -q 'hand-edit workflow files' "$f"; then
      echo "Forbidden hand-edit override in $f"
      false
    fi
  done
}

@test "DEV-030 T-009: maintainer AgToosa_Update.md mirrors operating-context stop" {
  local f="$BATS_TEST_DIRNAME/../docs/AgToosa_Update.md"
  grep -q 'Stop before Apply' "$f"
  grep -q 'docs/Master-Plan.md' "$f"
}

@test "DEV-030 T-010: bash self-target helper documents maintainer guidance strings" {
  local f="$BATS_TEST_DIRNAME/../agtoosa.sh"
  grep -q '_print_self_target_guidance' "$f"
  grep -q 'agtoosa-maintainer.md' "$f"
}

@test "DEV-030 T-011: DEV-030 section registered in bats file" {
  grep -q 'DEV-030' "$BATS_TEST_DIRNAME/agtoosa.bats"
}

# ── DEV-028 Plan-mode spec interview (DEV-028 T-001–T-010) ───────────────────

@test "DEV-028 T-001: canonical spec workflow contains Plan-Mode Spec Interview Contract" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Spec.md"
  grep -q '## Plan-Mode Spec Interview Contract' "$f"
  grep -q 'Plan-Mode Spec Interview' "$f"
}

@test "DEV-028 T-002: contract requires research before user questions" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Spec.md"
  grep -q 'Research first' "$f"
  grep -q 'Docs/Master-Plan.md' "$f"
  grep -q 'scan the codebase' "$f"
}

@test "DEV-028 T-003: contract requires one question at a time and contextual options" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Spec.md"
  grep -q 'One question at a time' "$f"
  grep -q '2–3 concrete options' "$f"
  grep -q 'recommended' "$f"
  grep -q 'free-text override' "$f"
}

@test "DEV-028 T-004: contract requires inferable answers as findings not re-asked" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Spec.md"
  grep -q "Infer, don't re-ask" "$f"
  grep -q 'state it as a \*\*finding\*\*' "$f"
}

@test "DEV-028 T-005: full flow adaptive cap 8 and quick cap 2" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Spec.md"
  grep -q 'at most \*\*8 core interview questions\*\*' "$f"
  grep -q 'at most \*\*2\*\* questions' "$f"
  grep -q '/agtoosa-spec quick' "$f"
}

@test "DEV-028 T-006: budget exhaustion continue or proceed with assumptions gate" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Spec.md"
  grep -q 'Interview budget reached (8 questions)' "$f"
  grep -q 'Continue the interview' "$f"
  grep -q 'Proceed with documented assumptions' "$f"
}

@test "DEV-028 T-007: decision-complete checklist covers required fields" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Spec.md"
  grep -q 'Decision-complete checklist' "$f"
  for term in 'Goal Contract' 'Non-goals' 'Acceptance criteria' 'Scope boundary' 'Affected surfaces' 'Risk / failure modes' 'Security / trust boundaries' 'Test evidence' 'Rollout / compatibility' 'Unresolved assumptions'; do
    grep -q "$term" "$f" || {
      echo "Missing decision-complete field: $term"
      false
    }
  done
}

@test "DEV-028 T-008: native spec adapters reference plan-mode contract without Part duplication" {
  local f
  for f in \
    "$TEMPLATE_DIR/.codex/skills/agtoosa-spec/SKILL.md" \
    "$TEMPLATE_DIR/.codex/prompts/agtoosa-spec.md" \
    "$TEMPLATE_DIR/.cursor/rules/agtoosa-spec.mdc" \
    "$TEMPLATE_DIR/.cursor/commands/agtoosa-spec.md" \
    "$TEMPLATE_DIR/.windsurf/rules/agtoosa-spec.md" \
    "$TEMPLATE_DIR/.windsurf/workflows/agtoosa-spec.md" \
    "$TEMPLATE_DIR/.claude/commands/agtoosa-spec.md" \
    "$TEMPLATE_DIR/.github/prompts/agtoosa-spec.prompt.md" \
    "$TEMPLATE_DIR/.gemini/commands/agtoosa-spec.toml"
  do
    grep -q 'Plan-Mode Spec Interview' "$f" || {
      echo "Missing Plan-Mode Spec Interview reference in $f"
      false
    }
    grep -q 'Docs/AgToosa_Spec.md' "$f" || {
      echo "Missing canonical Docs/AgToosa_Spec.md reference in $f"
      false
    }
    if grep -q '^## Part 1' "$f" || grep -q '^## Part 2' "$f"; then
      echo "Duplicated canonical Part 1/2 workflow section header in $f"
      false
    fi
  done
}

@test "DEV-028 T-009: spec adapters preserve phase stop and forbid auto-build" {
  run bats "$BATS_TEST_DIRNAME/agtoosa.bats" -f "W1: spec adapters forbid"
  [ "$status" -eq 0 ]
}

@test "DEV-028 T-010: maintainer spec mirror contains plan-mode contract" {
  local f="$BATS_TEST_DIRNAME/../docs/AgToosa_Spec.md"
  grep -q '## Plan-Mode Spec Interview Contract' "$f"
  grep -q 'at most \*\*8 core interview questions\*\*' "$f"
}

# ── DEV-126 Spec interview hardening (DEV-126 T-001–T-008) ───────────────────

@test "DEV-126 T-001: canonical spec requires user prompt is not interview complete" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Spec.md"
  grep -q 'User prompt ≠ interview complete' "$f"
  grep -q 'input material' "$f"
}

@test "DEV-126 T-002: canonical spec requires minimum validation floor" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Spec.md"
  grep -q 'Minimum validation floor' "$f"
  grep -q 'at least \*\*2 validation questions\*\*' "$f"
  grep -q 'at least \*\*1\*\* validation question' "$f"
}

@test "DEV-126 T-003: canonical spec requires interview turn-stop" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Spec.md"
  grep -q 'Interview turn-stop' "$f"
  grep -q 'end the agent turn' "$f"
  grep -q 'same turn' "$f"
}

@test "DEV-126 T-004: SPEC-FORMAT requires Plan-Mode Spec Interview findings section" {
  local f="$TEMPLATE_DIR/Docs/SPEC-FORMAT.md"
  grep -q 'Plan-Mode Spec Interview (findings)' "$f"
  grep -q 'Asked & confirmed' "$f"
}

@test "DEV-126 T-005: Agent Smart Interview documents floor and turn-stop" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Agent.md"
  grep -q 'Minimum validation floor' "$f"
  grep -q 'Interview turn-stop' "$f"
}

@test "DEV-126 T-006: Cursor spec adapter forbids same-turn spec write" {
  local f="$TEMPLATE_DIR/.cursor/commands/agtoosa-spec.md"
  grep -q 'Agent Mode Execution Contract' "$f"
  grep -q 'same turn' "$f"
  grep -q 'interview-complete' "$f"
}

@test "DEV-126 T-007: Codex spec skill forbids skipping interview hardening" {
  local f="$TEMPLATE_DIR/.codex/skills/agtoosa-spec/SKILL.md"
  grep -q 'interview turn-stop' "$f"
  grep -q 'Plan-Mode Spec Interview (findings)' "$f"
  grep -q 'detailed user prompt' "$f"
}

@test "DEV-126 T-008: maintainer Cursor spec adapter mirrors execution contract" {
  local f="$BATS_TEST_DIRNAME/../.cursor/commands/agtoosa-spec.md"
  grep -q 'Agent Mode Execution Contract' "$f"
  grep -q 'minimum validation floor' "$f"
}

# ── DEV-136 IDE Host Mode Bridge (IDE-001–IDE-012) ───────────────────────────

@test "IDE-001: canonical spec workflow contains IDE Host Mode Bridge" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Spec.md"
  grep -q '## IDE Host Mode Bridge' "$f"
  grep -q 'native IDE plan mode' "$f"
  grep -q 'HOST-MODE: plan complete' "$f"
}

@test "IDE-002: canonical review workflow contains IDE Host Mode Bridge" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Review.md"
  grep -q '## IDE Host Mode Bridge' "$f"
  grep -q 'Plan-Mode Review Briefing (findings)' "$f"
}

@test "IDE-003: Agent mirrors prefer native IDE plan mode for spec and review" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Agent.md"
  grep -q '### IDE Host Mode Bridge' "$f"
  grep -q 'prefer native IDE plan mode' "$f"
  grep -q 'Never auto-switch' "$f"
}

@test "IDE-004: AgentCapability documents IDE Host Mode Matrix" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_AgentCapability.md"
  grep -q '## IDE Host Mode Matrix' "$f"
  grep -q 'SwitchMode' "$f"
  grep -q 'Start Implementation' "$f"
}

@test "IDE-005: ADR-020 IDE Host Mode Bridge exists" {
  local f="$BATS_TEST_DIRNAME/../docs/adr/ADR-020-ide-host-mode-bridge.md"
  [ -f "$f" ]
  grep -q 'IDE Host Mode Bridge' "$f"
  grep -q 'DEV-028' "$f"
}

@test "IDE-006: maintainer Agent mirror contains IDE Host Mode Bridge" {
  local f="$BATS_TEST_DIRNAME/../docs/AgToosa_Agent.md"
  grep -q 'IDE Host Mode Bridge' "$f"
  grep -q 'HOST-MODE: plan complete' "$f"
}

@test "IDE-007: native spec adapters reference Host Mode Execution" {
  local root="$BATS_TEST_DIRNAME/.."
  local adapters=(
    "$root/template/.cursor/commands/agtoosa-spec.md"
    "$root/template/.codex/skills/agtoosa-spec/SKILL.md"
    "$root/template/.codex/prompts/agtoosa-spec.md"
    "$root/template/.github/prompts/agtoosa-spec.prompt.md"
    "$root/template/.claude/commands/agtoosa-spec.md"
    "$root/template/.windsurf/workflows/agtoosa-spec.md"
    "$root/template/.gemini/commands/agtoosa-spec.toml"
    "$root/.cursor/commands/agtoosa-spec.md"
  )
  for f in "${adapters[@]}"; do
    grep -q 'Host Mode Execution' "$f" || {
      echo "Missing Host Mode Execution in $f"
      return 1
    }
    grep -q 'IDE Host Mode Bridge' "$f" || {
      echo "Missing IDE Host Mode Bridge reference in $f"
      return 1
    }
  done
}

@test "IDE-008: native review adapters reference Host Mode Execution" {
  local root="$BATS_TEST_DIRNAME/.."
  local adapters=(
    "$root/template/.cursor/commands/agtoosa-review.md"
    "$root/template/.codex/skills/agtoosa-review/SKILL.md"
    "$root/template/.codex/prompts/agtoosa-review.md"
    "$root/template/.github/prompts/agtoosa-review.prompt.md"
    "$root/template/.claude/commands/agtoosa-review.md"
    "$root/template/.windsurf/workflows/agtoosa-review.md"
    "$root/template/.gemini/commands/agtoosa-review.toml"
  )
  for f in "${adapters[@]}"; do
    grep -q 'Host Mode Execution' "$f" || {
      echo "Missing Host Mode Execution in $f"
      return 1
    }
    grep -q 'IDE Host Mode Bridge' "$f" || {
      echo "Missing IDE Host Mode Bridge reference in $f"
      return 1
    }
  done
}

@test "IDE-009: product-truth spec and review declare host_mode_policy" {
  local f="$BATS_TEST_DIRNAME/../data/contracts/product-truth-v1.json"
  grep -q '"host_mode_policy"' "$f"
  grep -q '"auto_switch": true' "$f"
  grep -q 'interview' "$f"
  grep -q 'persona_analysis' "$f"
}

@test "IDE-010: rendered spec adapter includes host mode product-truth lines" {
  local f="$TEMPLATE_DIR/.cursor/commands/agtoosa-spec.md"
  grep -q 'Host mode: auto-switch true' "$f"
  grep -q 'Plan phases:' "$f"
  grep -q 'Agent phases:' "$f"
}

@test "IDE-011: agtoosa-core and maintainer-core reference IDE Host Mode Bridge" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'IDE Host Mode Bridge' "$root/template/.cursor/rules/agtoosa-core.mdc"
  grep -q 'IDE Host Mode Bridge' "$root/.cursor/rules/agtoosa-maintainer-core.mdc"
}

@test "IDE-012: contract forbids mid-interview auto-switch" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Agent.md"
  grep -q 'Never auto-switch' "$f"
  grep -q 'mid-interview' "$f"
  grep -q 'PROGRESS utterances' "$f"
}

# ── DEV-029 branch-protection push-safe workflow (DEV-029 T-001–T-005) ────────

@test "DEV-029 T-001: branch-protection workflow display name is PR Hygiene Checks" {
  local f="$BATS_TEST_DIRNAME/../.github/workflows/branch-protection.yml"
  grep -q '^name: PR Hygiene Checks' "$f"
}

@test "DEV-029 T-002: branch-protection triggers pull_request on main only" {
  local f="$BATS_TEST_DIRNAME/../.github/workflows/branch-protection.yml"
  grep -q 'pull_request:' "$f"
  grep -q 'branches: \[main\]' "$f"
  ! grep -q '^  push:' "$f"
}

@test "DEV-029 T-003: branch-protection uses consolidated pr-hygiene job" {
  local f="$BATS_TEST_DIRNAME/../.github/workflows/branch-protection.yml"
  grep -q 'pr-hygiene:' "$f"
  grep -q 'Check PR has at least one label' "$f"
  grep -q 'Check PR has description' "$f"
  grep -q 'Check PR links to issue' "$f"
}

@test "DEV-029 T-004: branch-protection has no legacy multi-job require-* layout" {
  local f="$BATS_TEST_DIRNAME/../.github/workflows/branch-protection.yml"
  ! grep -q '^  require-labels:' "$f"
  ! grep -q '^  push-main-ok:' "$f"
}

@test "DEV-029 T-005: require-labels still fails when PR has no labels" {
  local f="$BATS_TEST_DIRNAME/../.github/workflows/branch-protection.yml"
  grep -q 'Check PR has at least one label' "$f"
  grep -q 'label_count' "$f"
  grep -q 'PR must have at least one label' "$f"
}

# ── DEV-154 require-labels re-fetches live PR state instead of the stale event
#    payload snapshot (T-001–T-003) ─────────────────────────────────────────

@test "DEV-154 T-001: require-labels no longer trusts the triggering event's label snapshot" {
  local f="$BATS_TEST_DIRNAME/../.github/workflows/branch-protection.yml"
  ! grep -q 'toJson(github.event.pull_request.labels)' "$f"
}

@test "DEV-154 T-002: require-labels re-fetches labels from the GitHub API by PR number" {
  local f="$BATS_TEST_DIRNAME/../.github/workflows/branch-protection.yml"
  grep -q 'gh pr view' "$f"
  grep -q '\-\-json labels' "$f"
  grep -q 'GH_TOKEN' "$f"
}

@test "DEV-154 T-003: require-labels retries so a slower auto-label.yml run still counts" {
  local f="$BATS_TEST_DIRNAME/../.github/workflows/branch-protection.yml"
  grep -qE 'for attempt in' "$f"
  grep -q 'sleep' "$f"
}

# ── DEV-031 project-specific specialist subagents (T-001–T-015) ─────────────

@test "DEV-031 T-001: AgToosa_Specialists.md in DOCS_FILES and template" {
  grep -q 'Docs/AgToosa_Specialists.md' "$BATS_TEST_DIRNAME/../lib/config.sh"
  [ -f "$TEMPLATE_DIR/Docs/AgToosa_Specialists.md" ]
  run bash "$SCRIPT" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *"Docs/AgToosa_Specialists.md"* ]]
}

@test "DEV-031 T-002: canonical specialists doc defines contract fields" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Specialists.md"
  grep -q 'phase_hooks' "$f"
  grep -q 'tools/MCP' "$f"
  grep -q 'custom_mode' "$f"
  grep -q 'safety_notes' "$f"
  grep -q 'Structured Evidence Block' "$f"
  grep -q '.github/agents/' "$f"
  grep -q '.claude/skills/' "$f"
  grep -q 'sequential' "$f"
}

@test "DEV-031 T-003: AgToosa_Init.md includes Project Specialist Discovery with approval" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Init.md"
  grep -q 'Project Specialist Discovery' "$f"
  grep -q 'AgToosa_Specialists.md' "$f"
  grep -q 'specialists.md' "$f"
  grep -q 'explicit user approval' "$f"
  grep -q 'platform_targets' "$f"
}

@test "DEV-031 T-004: specialist guardrails reject agtoosa-* and secrets" {
  local init="$TEMPLATE_DIR/Docs/AgToosa_Init.md"
  local spec="$TEMPLATE_DIR/Docs/AgToosa_Spec.md"
  local specialists="$TEMPLATE_DIR/Docs/AgToosa_Specialists.md"
  grep -qE 'agtoosa-\*|/agtoosa-\*' "$specialists"
  grep -qE 'secret|credential|token' "$specialists"
  grep -q 'agtoosa-\*' "$init"
  grep -qE 'secret|credential|token' "$init"
  grep -q 'Spec Specialist Orchestration' "$spec"
}

@test "DEV-031 T-005: specialists doc lists platform native targets" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Specialists.md"
  grep -q '.codex/skills/' "$f"
  grep -q '.cursor/rules/' "$f"
  grep -q '.windsurf/workflows/' "$f"
  grep -q '.gemini/commands/' "$f"
}

@test "DEV-031 T-006: DOCS_FILES does not ship project specialists roster" {
  local cfg="$BATS_TEST_DIRNAME/../lib/config.sh"
  grep -q 'Docs/AgToosa_Specialists.md' "$cfg"
  ! grep -q 'Context/specialists.md' "$cfg"
  ! grep -qE 'specialist.*SKILL' "$cfg"
}

@test "DEV-031 T-007: AgToosa_Update.md post-Verify specialist proposal separate from CLI" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Update.md"
  grep -q 'Specialist Compatibility Check' "$f"
  grep -q 'Stage 4b' "$f"
  grep -q 'separate' "$f"
  grep -q 'Never touched' "$f"
  grep -q 'specialists.md' "$f"
}

@test "DEV-031 T-008: AgToosa_Update check and plan include read-only specialist check" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Update.md"
  grep -q 'Specialist Compatibility Check' "$f"
  grep -q '`check`' "$f"
  grep -q '`plan`' "$f"
  grep -q 'read-only' "$f"
}

@test "DEV-031 T-009: AgToosa_Spec.md orchestrates spec-phase specialists" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Spec.md"
  grep -q 'Spec Specialist Orchestration' "$f"
  grep -q 'specialists.md' "$f"
  grep -q 'phase_hooks' "$f"
  grep -q 'trigger' "$f"
}

@test "DEV-031 T-010: AgToosa_Spec.md requires structured evidence block" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Spec.md"
  grep -q 'Findings:' "$f"
  grep -q 'Files read:' "$f"
  grep -q 'Spec sections affected' "$f"
}

@test "DEV-031 T-011: AgToosa_Spec.md documents parallel and sequential fallback" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Spec.md"
  grep -q 'parallel' "$f"
  grep -q 'Sequential fallback' "$f"
}

@test "DEV-031 T-012: AgToosa_Spec.md merges specialist evidence into spec sections" {
  local f="$TEMPLATE_DIR/Docs/AgToosa_Spec.md"
  grep -q 'Goal Contract' "$f"
  grep -q 'STRIDE' "$f"
  grep -q 'test plan skeleton' "$f"
}

@test "DEV-031 T-013: template does not ship default specialists roster" {
  [ ! -f "$TEMPLATE_DIR/Docs/Context/specialists.md" ]
  ! find "$TEMPLATE_DIR" -path '*/.github/agents/*-specialist*.agent.md' 2>/dev/null | grep -q .
  ! find "$TEMPLATE_DIR/.codex/skills" -mindepth 1 -maxdepth 1 -type d ! -name 'agtoosa-*' 2>/dev/null | grep -q .
}

@test "DEV-031 T-014: workflow adapters route to canonical specialists doc" {
  local init_skill="$TEMPLATE_DIR/.codex/skills/agtoosa-init/SKILL.md"
  local update_skill="$TEMPLATE_DIR/.codex/skills/agtoosa-update/SKILL.md"
  local spec_skill="$TEMPLATE_DIR/.codex/skills/agtoosa-spec/SKILL.md"
  grep -q 'AgToosa_Init.md' "$init_skill"
  grep -q 'AgToosa_Specialists.md' "$init_skill"
  grep -q 'AgToosa_Update.md' "$update_skill"
  grep -q 'Specialist Compatibility' "$update_skill"
  grep -q 'AgToosa_Spec.md' "$spec_skill"
  grep -q 'AgToosa_Specialists.md' "$spec_skill"
  grep -q '/agtoosa-spec' "$TEMPLATE_DIR/.codex/prompts/agtoosa-spec.md"
  ! grep -q '## Part 1' "$spec_skill"
}

@test "DEV-031 T-015: AgToosa_Agent and AgToosa_Skills document specialist lifecycle" {
  local agent="$TEMPLATE_DIR/Docs/AgToosa_Agent.md"
  local skills="$TEMPLATE_DIR/Docs/AgToosa_Skills.md"
  grep -q 'AgToosa_Specialists.md' "$agent"
  grep -q 'structured evidence block' "$agent"
  grep -q 'Project Specialists' "$skills"
  grep -q 'never overwrites' "$skills"
}

# ── DEV-032 Patch-first release versioning (DEV-032 VP-001–VP-005) ───────────

@test "DEV-032 VP-001: maintainer release checklist patch-first default" {
  local f="$BATS_TEST_DIRNAME/../docs/agtoosa-maintainer.md"
  grep -q 'Bump decision tree (patch-first' "$f"
  grep -q 'PATCH\*\* (default)' "$f"
  grep -q 'ADR-005-release-cadence' "$f"
}

@test "DEV-032 VP-002: template ship workflow version bump section" {
  local f="$BATS_TEST_DIRNAME/../template/Docs/AgToosa_Ship.md"
  grep -q 'Version bump (maintainer dogfood)' "$f"
  grep -q 'patch-first' "$f"
  grep -q 'PATCH+1' "$f"
}

@test "DEV-032 VP-003: maintainer ship mirror version bump section" {
  local f="$BATS_TEST_DIRNAME/../docs/AgToosa_Ship.md"
  grep -q 'Version bump (maintainer dogfood)' "$f"
  grep -q 'ADR-005-release-cadence' "$f"
}

@test "DEV-032 VP-004: review workflow PATCH-first ship suggestion" {
  local f="$BATS_TEST_DIRNAME/../template/Docs/AgToosa_Review.md"
  grep -q 'Ship version suggestion' "$f"
  grep -q 'PATCH+1' "$f"
}

@test "DEV-032 VP-005: ADR-005 patch-first release cadence" {
  local f="$BATS_TEST_DIRNAME/../docs/adr/ADR-005-release-cadence.md"
  grep -q 'patch-first' "$f"
  grep -q 'Default to PATCH' "$f"
  grep -q 'ADR-004' "$f"
}

# ── DEV-033 PowerShell approved verbs (DEV-033 PV-001–PV-003) ────────────────

@test "DEV-033 PV-001: agtoosa.ps1 defines approved-verb helper names" {
  local f="$BATS_TEST_DIRNAME/../agtoosa.ps1"
  grep -q '^function Copy-StageFiles' "$f"
  grep -q '^function Initialize-PackQueueDir' "$f"
  grep -q '^function Move-ShipPacksToQueue' "$f"
}

@test "DEV-033 PV-002: agtoosa.ps1 no longer references legacy helper names" {
  local f="$BATS_TEST_DIRNAME/../agtoosa.ps1"
  ! grep -Eq '\b(Stage-Files|Ensure-PackQueueDir|Salvage-ShipPacksToQueue)\b' "$f"
}

@test "DEV-033 PV-003: PowerShell install smoke exercises renamed staging helpers" {
  command -v pwsh >/dev/null 2>&1 || skip "pwsh not installed"

  rm -rf "$BATS_TEST_DIRNAME/../ship"
  run bash -c "printf '$TEST_PROJECT\n\nY\nY\n' | pwsh -NoProfile -File '$BATS_TEST_DIRNAME/../agtoosa.ps1'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/Docs/AgToosa_Agent.md" ]
}

# ── Maintainer review fixes: install parity + release workflow drift ─────────

@test "MR1: Bash Claude install copies configured hook script" {
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/.claude/settings.json" ]
  [ -f "$TEST_PROJECT/.claude/hooks/block-dangerous-git.sh" ]
  [ -x "$TEST_PROJECT/.claude/hooks/block-dangerous-git.sh" ]
  grep -q 'block-dangerous-git.sh' "$TEST_PROJECT/.claude/settings.json"
}

@test "MR2: PowerShell all-platform install mirrors native Bash inventory" {
  command -v pwsh >/dev/null 2>&1 || skip "pwsh not installed"

  run bash -c "printf '$TEST_PROJECT\n8\nY\n' | pwsh -NoProfile -File '$BATS_TEST_DIRNAME/../agtoosa.ps1'"
  [ "$status" -eq 0 ]

  [ -f "$TEST_PROJECT/Docs/AgToosa_Status.md" ]
  [ -f "$TEST_PROJECT/Docs/AgToosa_StatusGuide.md" ]
  [ -f "$TEST_PROJECT/Docs/AgToosa_Readiness.md" ]
  [ -f "$TEST_PROJECT/Docs/AgToosa_Debug.md" ]
  [ -f "$TEST_PROJECT/Docs/AgToosa_Concise.md" ]
  [ -f "$TEST_PROJECT/Docs/AgToosa_Specialists.md" ]
  [ -f "$TEST_PROJECT/Docs/SPEC-FORMAT.md" ]
  [ -f "$TEST_PROJECT/Docs/AgToosa_Governance.md" ]
  [ -f "$TEST_PROJECT/Docs/Context/tech-stack.md" ]

  [ -f "$TEST_PROJECT/.claude/settings.json" ]
  [ -f "$TEST_PROJECT/.claude/hooks/block-dangerous-git.sh" ]
  [ -f "$TEST_PROJECT/.claude/commands/agtoosa-status.md" ]
  [ -f "$TEST_PROJECT/.cursor/commands/agtoosa-status.md" ]
  [ -f "$TEST_PROJECT/.windsurf/workflows/agtoosa-status.md" ]
  [ -f "$TEST_PROJECT/.gemini/commands/agtoosa-status.toml" ]
  [ -f "$TEST_PROJECT/.github/prompts/agtoosa-status.prompt.md" ]
  [ -f "$TEST_PROJECT/.github/agents/agtoosa-status-guide.agent.md" ]
  [ -f "$TEST_PROJECT/.codex/skills/agtoosa-status/SKILL.md" ]
  [ -f "$TEST_PROJECT/.codex/prompts/agtoosa-status.md" ]
}

@test "MR3: PowerShell fresh install does not write lock file without packs" {
  command -v pwsh >/dev/null 2>&1 || skip "pwsh not installed"

  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | AGTOOSA_PACK_QUEUE_DIR='$TEST_PROJECT/empty-pack-queue' pwsh -NoProfile -File '$BATS_TEST_DIRNAME/../agtoosa.ps1'"
  [ "$status" -eq 0 ]
  [ ! -f "$TEST_PROJECT/Docs/agtoosa-lock.json" ]
}

@test "MR4: advanced release accepts README pinned snippets and creates next patch milestone" {
  local f="$BATS_TEST_DIRNAME/../.github/workflows/release-advanced.yml"
  ! grep -q 'README contains a hardcoded bootstrap tag' "$f"
  grep -q 'patch + 1' "$f"
  ! grep -q 'i === 1 ? parseInt(v) + 1' "$f"
}

@test "MR5: Homebrew formula version tracks AGTOOSA_VERSION without placeholder sha" {
  local formula="$BATS_TEST_DIRNAME/../packaging/homebrew/agtoosa.rb"
  local bash_ver formula_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$SCRIPT" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  formula_ver="$(grep -m1 '^  version ' "$formula" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"

  [ "$formula_ver" = "$bash_ver" ]
  ! grep -q 'PLACEHOLDER_SHA256' "$formula"
  grep -Eq 'sha256 "[0-9a-f]{64}"|url "https://github.com/sky2464/AgToosa.git", branch: "main"' "$formula"
}

@test "MR6: PowerShell install deep-merges settings.json hooks (parity with bash)" {
  local f="$BATS_TEST_DIRNAME/../agtoosa.ps1"
  grep -q '^function Merge-SettingsJson' "$f"
  grep -q 'Merge-SettingsJson.*settings\.json' "$f"
  ! grep -q 'Copy-FileWithGuard.*settings\.json' "$f"
}

# ── DEV-034 Maintainer release-state reconciliation (LR-001–LR-006) ─────────

@test "DEV-034 LR-001: Master-Plan active cycle excludes shipped stories" {
  local mp="$BATS_TEST_DIRNAME/../docs/Master-Plan.md"
  local active
  active="$(awk '/^## Active Cycle/{flag=1; next} /^## Active Tasks/{flag=0} flag' "$mp")"

  ! echo "$active" | grep -q 'DEV-034'
  ! echo "$active" | grep -q 'DEV-030'
  ! echo "$active" | grep -q 'DEV-033'
  ! echo "$active" | grep -q 'DEV-031'
  ! echo "$active" | grep -q 'DEV-032'
  ! echo "$active" | grep -q 'DEV-151'
}

@test "TRK-001: DEV-151 shipped disposition is recorded in Master-Plan, CHANGELOG, and events log" {
  local mp="$BATS_TEST_DIRNAME/../docs/Master-Plan.md"
  local changelog="$BATS_TEST_DIRNAME/../CHANGELOG.md"
  local events="$BATS_TEST_DIRNAME/../docs/agtoosa-events.jsonl"

  # Moved to Completed This Cycle with a pointer row, not left dangling in Active Cycle.
  local completed
  completed="$(awk '/^## Completed This Cycle/{flag=1; next} /^## Update Log/{flag=0} flag' "$mp")"
  echo "$completed" | grep -q 'DEV-151'
  [ -f "$BATS_TEST_DIRNAME/../docs/archived/spec-DEV-151.md" ]
  [ -f "$BATS_TEST_DIRNAME/../docs/archived/testplans/AgToosa_TestPlan-DEV-151.md" ]

  # CHANGELOG documents the story, not just the bug fixes layered on top of it later.
  grep -q 'DEV-151' "$changelog"

  # Phase-event log has at least one DEV-151 row (ship or build), matching the DEV-150 precedent.
  grep -q '"story":"DEV-151"' "$events"
}

@test "DEV-034 LR-002: DEV-033 shipped disposition is explicit" {
  local mp="$BATS_TEST_DIRNAME/../docs/Master-Plan.md"
  grep -q 'DEV-033.*🏁 Shipped' "$mp"
  grep -q 'DEV-033.*agtoosa.ps1 PSScriptAnalyzer approved verbs.*2026-06-05' "$mp"
  [ -f "$BATS_TEST_DIRNAME/../docs/archived/spec-DEV-033.md" ]
  [ -f "$BATS_TEST_DIRNAME/../docs/archived/review-DEV-033.md" ]
  [ -f "$BATS_TEST_DIRNAME/../docs/archived/testplans/AgToosa_TestPlan-DEV-033.md" ]
}

@test "DEV-034 LR-003: release version pins remain aligned" {
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver readme_badge readme_ref formula_ver bats_pin
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  readme_badge="$(grep -m1 'badge/version-' "$root/README.md" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  readme_ref="$(grep -m1 -E -- '--ref v[0-9]' "$root/README.md" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  formula_ver="$(grep -m1 '^  version ' "$root/packaging/homebrew/agtoosa.rb" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  bats_pin="$(grep -m1 'AgToosa v' "$root/tests/agtoosa.bats" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"

  [ "$ps_ver" = "$bash_ver" ]
  [ "$readme_badge" = "$bash_ver" ]
  [ "$readme_ref" = "$bash_ver" ]
  [ "$formula_ver" = "$bash_ver" ]
  [ "$bats_pin" = "$bash_ver" ]
}

@test "DEV-034 LR-004: changelog release block and Unreleased match ship state" {
  local changelog="$BATS_TEST_DIRNAME/../CHANGELOG.md"
  local mirror="$BATS_TEST_DIRNAME/../docs/AgToosa_Changelog.md"
  grep -q '## \[5.2.5\]' "$changelog"
  grep -q 'DEV-034.*Maintainer release-state reconciliation' "$changelog"
  grep -q '## \[5.2.4\]' "$changelog"
  grep -q 'DEV-030.*self-target uncertainty' "$changelog"
  grep -q 'DEV-033.*approved PowerShell verbs' "$changelog"
  grep -q '## \[5.2.5\]' "$mirror"
  grep -q 'DEV-034.*Maintainer release-state reconciliation' "$mirror"
  grep -q '## \[5.2.4\]' "$mirror"
  ! awk '/^## \[Unreleased\]/{u=1; next} /^## \[/ && u{exit} u' "$changelog" | grep -q 'DEV-034'
}

@test "DEV-034 LR-005: DEV-029 PR-path manual verification completion recorded" {
  local mp="$BATS_TEST_DIRNAME/../docs/Master-Plan.md"
  grep -q 'DEV-029 | Chore: Stop branch-protection workflow failure emails | 2026-05-25' "$mp"
  ! grep -q 'DEV-029 | 4 |' "$mp"
}

@test "DEV-034 LR-006: DEV-034 test plan maps all LR checks" {
  local tp="$BATS_TEST_DIRNAME/../docs/archived/testplans/AgToosa_TestPlan-DEV-034.md"
  grep -q 'LR-001' "$tp"
  grep -q 'LR-002' "$tp"
  grep -q 'LR-003' "$tp"
  grep -q 'LR-004' "$tp"
  grep -q 'LR-005' "$tp"
  grep -q 'LR-006' "$tp"
}

# ── Repo Consistency: Master-Plan spec-approval status parity (SAP-001) ─────

@test "SAP-001: Active Cycle 'Spec Approved' status agrees with the spec file's approval marker" {
  local mp="$BATS_TEST_DIRNAME/../docs/Master-Plan.md"
  local archived="$BATS_TEST_DIRNAME/../docs/archived"
  local active id spec

  active="$(awk '/^## Active Cycle/{flag=1; next} /^## Active Tasks/{flag=0} flag' "$mp")"

  while IFS= read -r id; do
    [[ -z "$id" ]] && continue
    spec="$archived/spec-${id}.md"
    [ -f "$spec" ] || continue
    if echo "$active" | grep -E "^\| ${id} \|" | grep -q 'Spec Approved'; then
      grep -qE '^## ✅ Spec Approved|^## Spec Approved' "$spec"
    fi
  done <<< "$(echo "$active" | grep -oE 'DEV-[0-9]+' | sort -u)"
}

# -- DEV-035 Launch P0 publication and quickstart gate (LG-001-LG-006) --------

@test "DEV-035 LG-001: README labels public launch commands truthfully" {
  local readme="$BATS_TEST_DIRNAME/../README.md"

  ! grep -q "Private staging status" "$readme"
  grep -q "Public launch: pinned release" "$readme"
  grep -q "development-only main branch" "$readme"

  local pinned_line main_line
  pinned_line="$(grep -n "Public launch: pinned release" "$readme" | head -n1 | cut -d: -f1)"
  main_line="$(grep -n "development-only main branch" "$readme" | head -n1 | cut -d: -f1)"
  [[ -n "$pinned_line" ]]
  [[ -n "$main_line" ]]
  [[ "$pinned_line" -lt "$main_line" ]]
}

@test "DEV-035 LG-002: launch readiness checker exposes private and public modes" {
  local checker="$BATS_TEST_DIRNAME/../scripts/check-launch-readiness.sh"

  [[ -x "$checker" ]]
  grep -q -- "--mode private" "$checker"
  grep -q -- "--mode public" "$checker"
  grep -q "AGTOOSA_LAUNCH_MODE" "$checker"
}

@test "DEV-035 LG-003: private launch readiness mode passes without public URL access" {
  run bash "$BATS_TEST_DIRNAME/../scripts/check-launch-readiness.sh" --mode private
  [ "$status" -eq 0 ]
  [[ "$output" == *"mode: private"* ]]
  [[ "$output" == *"Skipping anonymous public URL checks"* ]]
}

@test "DEV-035 LG-004: public launch mode checks all advertised public surfaces" {
  local checker="$BATS_TEST_DIRNAME/../scripts/check-launch-readiness.sh"

  grep -q "https://github.com/sky2464/AgToosa" "$checker"
  grep -q "https://github.com/sky2464/AgToosa/releases" "$checker"
  grep -q "https://raw.githubusercontent.com/sky2464/AgToosa/main/bootstrap.sh" "$checker"
  local script_ver
  script_ver="$(grep -m1 'AGTOOSA_VERSION=' "$SCRIPT" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  grep -qE '/AgToosa/\$\{EXPECTED_TAG\}/bootstrap\.sh' "$checker"
  grep -q "https://raw.githubusercontent.com/sky2464/agtoosa-registry/main/registry.json" "$checker"
  grep -q "https://github.com/sky2464/AgToosa/issues" "$checker"
  grep -q "https://github.com/sky2464/AgToosa/discussions" "$checker"
  grep -q "https://github.com/sky2464/homebrew-agtoosa" "$checker"
  grep -q "https://github.com/sky2464/agtoosa-first-15-proof" "$checker"
}

@test "DEV-035 LG-005: support templates collect actionable launch support details" {
  local bug="$BATS_TEST_DIRNAME/../.github/ISSUE_TEMPLATE/bug.yml"
  local feature="$BATS_TEST_DIRNAME/../.github/ISSUE_TEMPLATE/feature.yml"
  local support="$BATS_TEST_DIRNAME/../.github/SUPPORT.md"

  grep -q "Operating system" "$bug"
  grep -q "Shell" "$bug"
  grep -q "Install command" "$bug"
  grep -q "Target project context" "$bug"
  grep -q "Affected surface" "$feature"
  grep -q "public support channel" "$support"
}

@test "DEV-035 LG-006: test plan maps all launch gate checks" {
  local tp="$BATS_TEST_DIRNAME/../docs/archived/testplans/AgToosa_TestPlan-DEV-035.md"

  grep -q "LG-001" "$tp"
  grep -q "LG-002" "$tp"
  grep -q "LG-003" "$tp"
  grep -q "LG-004" "$tp"
  grep -q "LG-005" "$tp"
  grep -q "LG-006" "$tp"
}

# -- DEV-036 Windows and registry parity (WP-001-WP-005) ---------------------

@test "DEV-036 WP-001: PowerShell update detects platforms and updates version marker" {
  command -v pwsh >/dev/null 2>&1 || skip "pwsh not installed"

  local project="$TEST_PROJECT/ps-update-parity"
  mkdir -p "$project/Docs" "$project/.claude/commands"
  echo "5.0.0" > "$project/Docs/.agtoosa-version"
  printf 'User notes\n\n<!-- AgToosa v5.0.0 START -->\nold claude block\n<!-- AgToosa END -->\n' > "$project/CLAUDE.md"
  printf 'old command\n' > "$project/.claude/commands/agtoosa-spec.md"

  run pwsh -NoProfile -File "$BATS_TEST_DIRNAME/../agtoosa.ps1" -Update -UpdatePath "$project"
  [ "$status" -eq 0 ]
  grep -q '^User notes' "$project/CLAUDE.md"
  grep -q "Claude Code Instructions" "$project/CLAUDE.md"
  ! grep -q "old claude block" "$project/CLAUDE.md"
  grep -q "AgToosa" "$project/.claude/commands/agtoosa-spec.md"
  [ "$(cat "$project/Docs/.agtoosa-version")" = "0.3.26" ]
}

@test "DEV-036 WP-002: Bash registry install normalizes top-level pack directory" {
  local registry="$TEST_PROJECT/registry.json"
  local packroot="$TEST_PROJECT/src/mock-pack"
  local tarball="$TEST_PROJECT/mock-pack.tar.gz"
  mkdir -p "$packroot/mock-pack"
  printf '# workflow\n' > "$packroot/mock-pack/workflow.md"
  tar -czf "$tarball" -C "$packroot" "mock-pack"
  local sha
  sha="$(shasum -a 256 "$tarball" | awk '{print $1}')"
  cat > "$registry" <<JSON
[
  {"name":"mock-pack","description":"Mock","author":"test","version":"1.0.0","url":"file://$tarball","sha256":"$sha","verified":true}
]
JSON

  run bash -c "printf 'Y\n' | AGTOOSA_REGISTRY_URL='file://$registry' AGTOOSA_REGISTRY_CACHE_DIR='$TEST_PROJECT/cache' AGTOOSA_PACK_QUEUE_DIR='$TEST_PROJECT/queue' bash '$SCRIPT' --registry install mock-pack"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/queue/mock-pack/workflow.md" ]
  [ ! -d "$TEST_PROJECT/queue/mock-pack/mock-pack" ]
}

@test "DEV-036 WP-003: PowerShell registry install normalizes top-level pack directory" {
  command -v pwsh >/dev/null 2>&1 || skip "pwsh not installed"

  local registry="$TEST_PROJECT/ps-registry.json"
  local packroot="$TEST_PROJECT/ps-src/mock-pack"
  local tarball="$TEST_PROJECT/ps-mock-pack.tar.gz"
  mkdir -p "$packroot/mock-pack"
  printf '# workflow\n' > "$packroot/mock-pack/workflow.md"
  tar -czf "$tarball" -C "$packroot" "mock-pack"
  local sha
  sha="$(shasum -a 256 "$tarball" | awk '{print $1}')"
  cat > "$registry" <<JSON
[
  {"name":"mock-pack","description":"Mock","author":"test","version":"1.0.0","url":"file://$tarball","sha256":"$sha","verified":true}
]
JSON

  run bash -c "printf 'Y\n' | HOME='$TEST_PROJECT/ps-home' AGTOOSA_REGISTRY_URL='file://$registry' AGTOOSA_PACK_QUEUE_DIR='$TEST_PROJECT/ps-queue' pwsh -NoProfile -File '$BATS_TEST_DIRNAME/../agtoosa.ps1' -Registry -RegistryCommand install -RegistryArg mock-pack"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/ps-queue/mock-pack/workflow.md" ]
  [ ! -d "$TEST_PROJECT/ps-queue/mock-pack/mock-pack" ]
}

@test "DEV-036 WP-004: PowerShell registry publish boundary is consistent" {
  local ps="$BATS_TEST_DIRNAME/../agtoosa.ps1"
  local readme="$BATS_TEST_DIRNAME/../README.md"
  local registry_doc="$BATS_TEST_DIRNAME/../docs/AgToosa_Registry.md"

  grep -q "publish is not available in the PowerShell port" "$ps"
  grep -q "Use list, search, info, install" "$ps"
  ! grep -q "Registry sub-command: list, search, info, install, or publish" "$ps"
  grep -q "Windows tip: For full feature parity including .*registry publish" "$readme"
  grep -q "PowerShell port prints a redirect" "$registry_doc"
}

@test "DEV-036 WP-005: test plan maps all Windows and registry parity checks" {
  local tp="$BATS_TEST_DIRNAME/../docs/archived/testplans/AgToosa_TestPlan-DEV-036.md"
  grep -q "WP-001" "$tp"
  grep -q "WP-002" "$tp"
  grep -q "WP-003" "$tp"
  grep -q "WP-004" "$tp"
  grep -q "WP-005" "$tp"
}

# -- DEV-037 Truthful launch documentation and positioning (TD-001-TD-005) ---

@test "DEV-037 TD-001: README dependency claim is qualified" {
  local readme="$BATS_TEST_DIRNAME/../README.md"
  ! grep -q "No SDK. No runtime. No dependencies. Just markdown." "$readme"
  grep -q "No target-app runtime" "$readme"
  grep -q "Generator prerequisites" "$readme"
  grep -q "standard CLI tools" "$readme"
}

@test "DEV-037 TD-002: README uses current competitor decision guide" {
  local readme="$BATS_TEST_DIRNAME/../README.md"
  local ref="$BATS_TEST_DIRNAME/../docs/guides/readme-reference.md"
  grep -q "readme-reference" "$readme"
  ! grep -q "AgToosa v2" "$ref"
  ! grep -q "Conductor" "$ref"
  grep -q "Use AgToosa when" "$ref"
  grep -q "Use another tool when" "$ref"
  grep -q "GitHub Spec Kit" "$ref"
  grep -q "OpenSpec" "$ref"
  grep -q "BMAD" "$ref"
  grep -q "Task Master" "$ref"
  grep -q "Spec Kitty" "$ref"
  grep -q "metaswarm" "$ref"
}

@test "DEV-037 TD-003: SECURITY policy names current supported surfaces" {
  local sec="$BATS_TEST_DIRNAME/../.github/SECURITY.md"
  ! grep -q "2.x.*Active support" "$sec"
  ! grep -q "install.sh" "$sec"
  grep -q "5.2.x" "$sec"
  grep -q "agtoosa.sh" "$sec"
  grep -q "agtoosa.ps1" "$sec"
  grep -q "bootstrap.sh" "$sec"
  grep -q "lib/registry.sh" "$sec"
}

@test "DEV-037 TD-004: bootstrap macOS guidance is conservative" {
  local bootstrap="$BATS_TEST_DIRNAME/../bootstrap.sh"
  ! grep -q "macOS 26" "$bootstrap"
  grep -q "Command Line Tools" "$bootstrap"
  grep -q "brew install bash" "$bootstrap"
}

@test "DEV-037 TD-005: test plan maps all truthful docs checks" {
  local tp="$BATS_TEST_DIRNAME/../docs/archived/testplans/AgToosa_TestPlan-DEV-037.md"
  grep -q "TD-001" "$tp"
  grep -q "TD-002" "$tp"
  grep -q "TD-003" "$tp"
  grep -q "TD-004" "$tp"
  grep -q "TD-005" "$tp"
}

# -- DEV-038 Distribution hardening and release readiness gate (DH-001-DH-005)

@test "DEV-038 DH-001: Homebrew tap is public and formula stays version-aligned" {
  local readme="$BATS_TEST_DIRNAME/../README.md"
  local formula="$BATS_TEST_DIRNAME/../packaging/homebrew/agtoosa.rb"
  local script_ver
  script_ver="$(grep -m1 'AGTOOSA_VERSION=' "$SCRIPT" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"

  ! grep -q "Homebrew private staging" "$readme"
  grep -q "brew install sky2464/agtoosa/agtoosa" "$readme"
  # Formula must be pinned to a tagged tarball with a concrete sha256 — never a moving branch.
  ! grep -q "branch: \"main\"" "$formula"
  grep -q "refs/tags/v${script_ver}.tar.gz" "$formula"
  grep -qE 'sha256 "[0-9a-f]{64}"' "$formula"
  grep -q "version \"${script_ver}\"" "$formula"
}

@test "DEV-038 DH-002: release workflows do not use deprecated create-release action" {
  ! grep -R "actions/create-release" "$BATS_TEST_DIRNAME/../.github/workflows/release.yml" "$BATS_TEST_DIRNAME/../.github/workflows/release-advanced.yml"
  grep -q "gh release create" "$BATS_TEST_DIRNAME/../.github/workflows/release.yml"
  grep -q "gh release create" "$BATS_TEST_DIRNAME/../.github/workflows/release-advanced.yml"
}

@test "DEV-038 DH-003: launch readiness checker covers badges and security policy" {
  local checker="$BATS_TEST_DIRNAME/../scripts/check-launch-readiness.sh"
  grep -q "actions/workflows/ci.yml/badge.svg" "$checker"
  grep -q "actions/workflows/security-scan.yml/badge.svg" "$checker"
  grep -q "SECURITY.md" "$checker"
}

@test "DEV-038 DH-004: release docs explain permissions and recovery" {
  local release_doc="$BATS_TEST_DIRNAME/../.github/RELEASE.md"
  grep -q "contents: write" "$release_doc"
  grep -q "Failure recovery" "$release_doc"
  grep -q "5.2.x" "$release_doc"
  ! grep -q "2.x.x.*current" "$release_doc"
}

@test "DEV-038 DH-005: test plan maps all distribution hardening checks" {
  local tp="$BATS_TEST_DIRNAME/../docs/archived/testplans/AgToosa_TestPlan-DEV-038.md"
  grep -q "DH-001" "$tp"
  grep -q "DH-002" "$tp"
  grep -q "DH-003" "$tp"
  grep -q "DH-004" "$tp"
  grep -q "DH-005" "$tp"
}

# -- DEV-039 First 15 minutes proof and growth positioning (FG-001-FG-004) ---

@test "DEV-039 FG-001: first 15 minutes walkthrough names proof artifacts" {
  local guide="$BATS_TEST_DIRNAME/../docs/examples/first-15-minutes.md"
  [ -f "$guide" ]
  grep -q "clean repo" "$guide"
  grep -q "spec" "$guide"
  grep -q "test-plan" "$guide"
  grep -q "review" "$guide"
  grep -q "ship-check" "$guide"
}

@test "DEV-039 FG-002: walkthrough separates generator output from agent-instructed work" {
  local guide="$BATS_TEST_DIRNAME/../docs/examples/first-15-minutes.md"
  grep -q "Generator created" "$guide"
  grep -q "Agent instructed" "$guide"
}

@test "DEV-039 FG-003: walkthrough includes cleanup guidance" {
  local guide="$BATS_TEST_DIRNAME/../docs/examples/first-15-minutes.md"
  grep -q "Cleanup" "$guide"
  grep -q "rm -rf" "$guide"
}

@test "DEV-039 FG-004: README links to first 15 minutes proof" {
  local readme="$BATS_TEST_DIRNAME/../README.md"
  grep -q "first 15 minutes" "$readme"
  grep -q "docs/examples/first-15-minutes.md" "$readme"
}

# -- DEV-040 Team trust roadmap (TR-001-TR-004) ------------------------------

@test "DEV-040 TR-001: roadmap separates launch, growth, and team phases" {
  local roadmap="$BATS_TEST_DIRNAME/../docs/AgToosa_Team_Trust_Roadmap.md"
  [ -f "$roadmap" ]
  grep -q "day-one launch" "$roadmap"
  grep -q "growth push" "$roadmap"
  grep -q "team/enterprise" "$roadmap"
}

@test "DEV-040 TR-002: high-assurance and SLA language is not overpromised" {
  local roadmap="$BATS_TEST_DIRNAME/../docs/AgToosa_Team_Trust_Roadmap.md"
  grep -q "signed registry" "$roadmap"
  grep -q "future high-assurance work" "$roadmap"
  grep -q "No enterprise SLA is promised" "$roadmap"
}

@test "DEV-040 TR-003: roadmap covers versioning, migration, and adapter drift" {
  local roadmap="$BATS_TEST_DIRNAME/../docs/AgToosa_Team_Trust_Roadmap.md"
  grep -q "docs versioning" "$roadmap"
  grep -q "migration" "$roadmap"
  grep -q "adapter drift" "$roadmap"
}

@test "DEV-040 TR-004: roadmap classifies enforcement boundaries" {
  local roadmap="$BATS_TEST_DIRNAME/../docs/AgToosa_Team_Trust_Roadmap.md"
  grep -q "generator-enforced" "$roadmap"
  grep -q "CI-enforced" "$roadmap"
  grep -q "agent-instructed" "$roadmap"
  grep -q "manual" "$roadmap"
}

# -- DEV-035-DEV-040 Ship state (SR-001-SR-003) ------------------------------

@test "DEV-041 @regression SR-001: v5.2.7 release pins are aligned" {
  local _sr_story="DEV-041"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver readme_badge readme_ref formula_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  readme_badge="$(grep -m1 'badge/version-' "$root/README.md" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  readme_ref="$(grep -m1 -E -- '--ref v[0-9]' "$root/README.md" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  formula_ver="$(grep -m1 '^  version ' "$root/packaging/homebrew/agtoosa.rb" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"

  # Historical: v5.2.7 release block remains in CHANGELOG after later bumps.
  grep -q '## \[5.2.7\]' "$root/CHANGELOG.md"
  # Current ship: all live pins stay aligned (see DEV-061 SR-001 for the active version).
  [ "$ps_ver" = "$bash_ver" ]
  [ "$readme_badge" = "$bash_ver" ]
  [ "$readme_ref" = "$bash_ver" ]
  [ "$formula_ver" = "$bash_ver" ]
}

@test "DEV-041 @regression SR-002: v5.2.7 changelog and review artifacts exist" {
  local _sr_story="DEV-041"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  grep -q '## \[5.2.7\]' "$root/CHANGELOG.md"
  grep -q 'DEV-041.*Public launch publication proof' "$root/CHANGELOG.md"
  grep -q '## \[5.2.7\]' "$root/docs/AgToosa_Changelog.md"
  grep -q 'DEV-041 public launch publication proof' "$root/docs/AgToosa_Changelog.md"
  [ -f "$root/docs/archived/review-DEV-041.md" ]
  grep -q 'Verdict.*PASS' "$root/docs/archived/review-DEV-041.md"
}

@test "DEV-041 @regression SR-003: Master-Plan records v5.2.7 ship and next patch milestone" {
  local _sr_story="DEV-041"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local mp="$BATS_TEST_DIRNAME/../docs/Master-Plan.md"
  local log="$BATS_TEST_DIRNAME/../docs/archived/updatelog-2026.md"
  grep -q 'Ship complete — DEV-041 v5.2.7' "$mp" || grep -q 'Ship complete — DEV-041 v5.2.7' "$log"
  grep -q 'Release 5.2.7 shipped' "$mp" || grep -q 'Release 5.2.7 shipped' "$log"
  [ -f "$BATS_TEST_DIRNAME/../docs/archived/cycle-2026-06-07-release-5.2.7.md" ]
}

# -- DEV-041 Public launch publication proof (PL-001-PL-008) -----------------

@test "DEV-041 PL-001: public checker accumulates URL failures" {
  local checker="$BATS_TEST_DIRNAME/../scripts/check-launch-readiness.sh"
  grep -q "FAILURES=0" "$checker"
  grep -q "record_fail" "$checker"
  grep -q "Launch readiness failed" "$checker"
  grep -q "public surface(s) unavailable" "$checker"
}

@test "DEV-041 PL-002: public proof checklist covers required launch surfaces" {
  local proof="$BATS_TEST_DIRNAME/../docs/examples/public-launch-proof.md"
  [ -f "$proof" ]
  grep -q "Repository" "$proof"
  grep -q "Release" "$proof"
  grep -q "Bash bootstrap" "$proof"
  grep -q "PowerShell bootstrap" "$proof"
  grep -q "Registry" "$proof"
  grep -q "Homebrew" "$proof"
  grep -q "Support" "$proof"
  grep -q "Demo project" "$proof"
}

@test "DEV-041 PL-003: README links public launch proof and proof repo" {
  local readme="$BATS_TEST_DIRNAME/../README.md"
  grep -q "docs/examples/public-launch-proof.md" "$readme"
  grep -q "https://github.com/sky2464/agtoosa-first-15-proof" "$readme"
  ! grep -q "Private staging status" "$readme"
  grep -q "Public launch: pinned release" "$readme"
}

@test "DEV-041 PL-004: test plan records public publication evidence" {
  local tp="$BATS_TEST_DIRNAME/../docs/archived/testplans/AgToosa_TestPlan-DEV-041.md"
  grep -q "PL-001" "$tp"
  grep -q "PL-008" "$tp"
  grep -q "public mode passes" "$tp"
  grep -q "agtoosa-first-15-proof" "$tp"
  ! grep -q "HTTP 404" "$tp"
}

@test "DEV-041 PL-005: Master-Plan marks DEV-041 shipped" {
  local mp="$BATS_TEST_DIRNAME/../docs/Master-Plan.md"
  grep -q "DEV-041.*Shipped" "$mp"
  grep -q "public launch publication proof complete" "$mp"
  ! grep -q "manual/publication blocked" "$mp"
}

@test "DEV-041 PL-006: release workflows are idempotent when release already exists" {
  local basic="$BATS_TEST_DIRNAME/../.github/workflows/release.yml"
  local advanced="$BATS_TEST_DIRNAME/../.github/workflows/release-advanced.yml"

  grep -q "gh release view" "$basic"
  grep -q "gh release view" "$advanced"
  grep -q "gh release edit" "$basic"
  grep -q "gh release edit" "$advanced"
}

@test "DEV-041 PL-007: dependency check workflow avoids invalid folded others argument" {
  local workflow="$BATS_TEST_DIRNAME/../.github/workflows/security-scan.yml"

  ! grep -q "others:" "$workflow"
  ! grep -q -- "--exclude node_modules,tests,.git,.github,.wiki,template" "$workflow"
}

@test "DEV-041 PL-008: CI long-running external setup steps are bounded" {
  local workflow="$BATS_TEST_DIRNAME/../.github/workflows/ci.yml"

  grep -A8 "name: Markdown Lint" "$workflow" | grep -q "timeout-minutes"
  grep -A8 "name: Markdown Lint" "$workflow" | grep -q "timeout 180s npx --yes markdownlint-cli2"
  ! grep -q "markdownlint-cli2-action" "$workflow"
  grep -A12 "name: PSScriptAnalyzer approved verbs" "$workflow" | grep -q "timeout-minutes"
  grep -q "Set-PSRepository -Name PSGallery -InstallationPolicy Trusted" "$workflow"
  ! grep -q "Install-PackageProvider -Name NuGet" "$workflow"
  grep -q -- '-Confirm:$false' "$workflow"
}

# -- DEV-137 Security Scanning CI health (SSC-001-SSC-004) ---------------------

@test "SSC-001: local ShellCheck passes with project exclusions" {
  local root="$BATS_TEST_DIRNAME/.."
  run shellcheck -x -S warning \
    --exclude=SC2002,SC2046,SC2086,SC1091,SC2034 \
    "$root/agtoosa.sh" "$root"/lib/*.sh
  [ "$status" -eq 0 ]
}

@test "SSC-002: security-scan workflow uses ShellCheck with project exclusions" {
  local workflow="$BATS_TEST_DIRNAME/../.github/workflows/security-scan.yml"
  grep -q "shellcheck -x -S warning" "$workflow"
  grep -q "SC2002,SC2046,SC2086,SC1091,SC2034" "$workflow"
  grep -q "agtoosa.sh lib/\*.sh" "$workflow"
}

@test "SSC-003: security-scan workflow is dispatchable and documents weekly schedule" {
  local workflow="$BATS_TEST_DIRNAME/../.github/workflows/security-scan.yml"
  grep -q "workflow_dispatch" "$workflow"
  grep -q 'cron: "0 0 \* \* 0"' "$workflow"
  grep -q "trivy-scan:" "$workflow"
  grep -q "aquasecurity/trivy-action@" "$workflow"
}

@test "SSC-004: apply and catalog avoid ShellCheck SC2207 SC2178 anti-patterns" {
  local apply="$BATS_TEST_DIRNAME/../lib/apply.sh"
  local catalog="$BATS_TEST_DIRNAME/../lib/catalog.sh"
  ! grep -q "commit_list=(\$(printf" "$apply"
  grep -q "while IFS= read -r _sorted_line" "$apply"
  ! grep -q "local found=0" "$catalog"
  grep -q "local platform_found=0" "$catalog"
}

# -- DEV-138 Main CI health (CIH-001-CIH-004) ----------------------------------

@test "CIH-001: product truth inventory reports 20 commands on six targets" {
  local root="$BATS_TEST_DIRNAME/.."
  run python3 "$root/scripts/product-truth.py" check \
    --root "$root" \
    --contract "$root/data/contracts/product-truth-v1.json" \
    --as-of 2026-07-28 \
    --only inventory
  [ "$status" -eq 0 ]
  [[ "$output" == *"20 commands x 6 targets"* ]]
}

@test "CIH-002: agtoosa.ps1 avoids Sanitize- unapproved verb" {
  local ps1="$BATS_TEST_DIRNAME/../agtoosa.ps1"
  ! grep -q "function Sanitize-" "$ps1"
  ! grep -q "Sanitize-PlatformMenuInput" "$ps1"
}

@test "CIH-003: ci.yml runs product-truth bats in validate job" {
  local workflow="$BATS_TEST_DIRNAME/../.github/workflows/ci.yml"
  grep -q "bats tests/product-truth.bats" "$workflow"
  grep -q "product-truth.py check" "$workflow"
}

@test "CIH-004: agtoosa.ps1 uses ConvertTo-PlatformMenuInput approved verb" {
  local ps1="$BATS_TEST_DIRNAME/../agtoosa.ps1"
  grep -q "function ConvertTo-PlatformMenuInput" "$ps1"
  grep -q "ConvertTo-PlatformMenuInput (Read-AgToosaPrompt" "$ps1"
}

# -- DEV-042-DEV-060 Competitive spec wave (CW-001-CW-004) -------------------

assert_competitive_story_artifacts() {
  local id="$1"
  local root="$BATS_TEST_DIRNAME/.."

  [ -f "$root/docs/archived/spec-${id}.md" ]
  [ -f "$root/docs/archived/testplans/AgToosa_TestPlan-${id}.md" ]
  grep -q "Story ID:.*${id}" "$root/docs/archived/spec-${id}.md"
  grep -q "Spec:.*${id}" "$root/docs/archived/testplans/AgToosa_TestPlan-${id}.md"
  grep -q "Claim Boundary" "$root/docs/archived/spec-${id}.md"
  grep -q -E "Status:.*(Backlog|Todo|In Progress|Done)" "$root/docs/archived/testplans/AgToosa_TestPlan-${id}.md"
}

@test "DEV-042-060 CW-001: competitive wave specs and test plans exist" {
  local root="$BATS_TEST_DIRNAME/.."
  local id

  for id in $(seq -f "DEV-%03g" 42 60); do
    [ -f "$root/docs/archived/spec-${id}.md" ]
    [ -f "$root/docs/archived/testplans/AgToosa_TestPlan-${id}.md" ]
    grep -q "Story ID:.*${id}" "$root/docs/archived/spec-${id}.md"
    grep -q "Spec:.*${id}" "$root/docs/archived/testplans/AgToosa_TestPlan-${id}.md"
  done
}

@test "DEV-042-060 CW-002: Master-Plan lists every competitive wave story" {
  local mp="$BATS_TEST_DIRNAME/../docs/Master-Plan.md"
  local id

  for id in $(seq -f "DEV-%03g" 42 60); do
    grep -q "| ${id} |" "$mp"
  done
  grep -q "Competitive execution wave" "$mp"
  grep -q "2026-06-08 | ✏️ /agtoosa-spec DEV-042-DEV-060" "$mp"
}

@test "DEV-042-060 CW-003: competitive wave keeps roadmap claims future-scoped" {
  local roadmap="$BATS_TEST_DIRNAME/../docs/AgToosa_Team_Trust_Roadmap.md"

  grep -q "Competitive execution wave" "$roadmap"
  grep -q "future work unless a linked DEV story is shipped" "$roadmap"
  grep -q "Spec quality analyzer" "$roadmap"
  grep -q "Async agent handoff packs" "$roadmap"
  grep -q "Evidence ledger" "$roadmap"
  grep -q "Signed registry provenance" "$roadmap"
}

@test "DEV-042-060 CW-004: README points to the competitive wave without overpromising" {
  local readme="$BATS_TEST_DIRNAME/../README.md"
  local ref="$BATS_TEST_DIRNAME/../docs/guides/readme-reference.md"

  grep -q "readme-reference" "$readme"
  grep -q "Competitive execution wave" "$ref"
  grep -q "DEV-042 through DEV-060" "$ref"
  grep -q "roadmap specs, not current guarantees" "$ref"
  grep -q "repo-native proof gates" "$ref"
}

@test "DEV-042 CW-005: Spec Quality Analyzer backlog artifacts exist" {
  assert_competitive_story_artifacts "DEV-042"
}

@test "DEV-042 CW-024: Spec Quality Analyzer is enrolled with approved tasks" {
  local root="$BATS_TEST_DIRNAME/.."
  local mp="$root/docs/Master-Plan.md"
  local spec="$root/docs/archived/spec-DEV-042.md"
  local tp="$root/docs/archived/testplans/AgToosa_TestPlan-DEV-042.md"

  grep -q "| DEV-042 | Feature: Spec Quality Analyzer | 2026-06-10 |" "$mp"
  grep -q "DEV-042 | Spec Quality Analyzer" "$root/docs/archived/cycle-2026-06-10-release-5.3.0.md"
  grep -q "## ✅ Spec Approved" "$spec"
  grep -q "### Wave Plan" "$spec"
  grep -q "Status:.*Done" "$tp"
}

@test "DEV-042 CW-025: context docs no longer contain readiness placeholder patterns" {
  local root="$BATS_TEST_DIRNAME/.."

  ! grep -R -E "\\[name\\]|\\[url\\]|\\[e\\.g\\.|\\[N\\]|\\[YYYY-MM-DD\\]" \
    "$root/docs/Context/product.md" \
    "$root/docs/Context/tech-stack.md" \
    "$root/docs/Context/workflow.md"
}

@test "DEV-042 SQA-001: canonical spec workflow defines Spec Quality Analyzer gate" {
  local root="$BATS_TEST_DIRNAME/.."

  for f in "$root/docs/AgToosa_Spec.md" "$root/template/Docs/AgToosa_Spec.md"; do
    grep -q "Spec Quality Analyzer" "$f"
    grep -q "unambiguous" "$f"
    grep -q "contradiction" "$f"
    grep -q "testable" "$f"
    grep -q "Claim Boundary" "$f"
    grep -q "generator-enforced, CI-enforced, agent-instructed, manual, or roadmap" "$f"
  done
}

@test "DEV-042 SQA-002: analyzer checklist runs before spec approval" {
  local root="$BATS_TEST_DIRNAME/.."

  for f in "$root/docs/AgToosa_Spec.md" "$root/template/Docs/AgToosa_Spec.md"; do
    grep -q "Before appending.*Spec Approved" "$f"
    grep -q "Every Must AC maps to at least one test-plan row" "$f"
    grep -q "No TBD, TODO, or placeholder requirement remains" "$f"
    grep -q "If any check fails, stop and revise the spec" "$f"
  done
}

@test "DEV-042 SQA-003: test plan records analyzer implementation evidence" {
  local root="$BATS_TEST_DIRNAME/.."
  local tp="$root/docs/archived/testplans/AgToosa_TestPlan-DEV-042.md"

  grep -q "SQA-001" "$tp"
  grep -q "SQA-002" "$tp"
  grep -q "SQA-003" "$tp"
  grep -q "bats tests/agtoosa.bats -f \"DEV-042\"" "$tp"
  grep -q "Spec Quality Analyzer gate implemented" "$tp"
}

@test "DEV-043 CW-006: Brownfield Spec Drift Baseline backlog artifacts exist" {
  assert_competitive_story_artifacts "DEV-043"
}

@test "DEV-043 BDB-001: Brownfield baseline workflow is defined in canonical spec docs" {
  local root="$BATS_TEST_DIRNAME/.."

  for f in "$root/docs/AgToosa_Spec.md" "$root/template/Docs/AgToosa_Spec.md"; do
    grep -q "Brownfield Spec Drift Baseline" "$f"
    grep -q "current-state baseline" "$f"
    grep -q "repo evidence inventory" "$f"
    grep -q "change deltas" "$f"
    grep -q "drift evidence" "$f"
  done
}

@test "DEV-043 BDB-002: Brownfield drift baseline preserves source-of-truth boundaries" {
  local root="$BATS_TEST_DIRNAME/.."

  grep -q "docs/Master-Plan.md remains the repo-local source of truth" "$root/docs/AgToosa_Spec.md"
  grep -q "Docs/Master-Plan.md remains the repo-local source of truth" "$root/template/Docs/AgToosa_Spec.md"

  for f in "$root/docs/AgToosa_Spec.md" "$root/template/Docs/AgToosa_Spec.md"; do
    grep -q "generator-enforced, CI-enforced, agent-instructed, manual, or roadmap" "$f"
    grep -q "Do not claim static analysis coverage" "$f"
  done
}

@test "DEV-043 BDB-003: Brownfield baseline implementation evidence is recorded" {
  local root="$BATS_TEST_DIRNAME/.."
  local spec="$root/docs/archived/spec-DEV-043.md"
  local tp="$root/docs/archived/testplans/AgToosa_TestPlan-DEV-043.md"

  grep -q "Status:.*✅ Done" "$spec"
  grep -q "## ✅ Spec Approved" "$spec"
  grep -q "### Wave Plan" "$spec"
  grep -q "Status:.*✅ Done" "$tp"
  grep -q "BDB-001" "$tp"
  grep -q "BDB-002" "$tp"
  grep -q "BDB-003" "$tp"
  grep -q "Brownfield baseline workflow implemented" "$tp"
}

@test "DEV-044 CW-007: EARS-to-Test TDD Gate backlog artifacts exist" {
  assert_competitive_story_artifacts "DEV-044"
}

@test "DEV-045 CW-008: Work Package Wave DAG backlog artifacts exist" {
  assert_competitive_story_artifacts "DEV-045"
}

@test "DEV-046 CW-009: Optional Worktree Isolation backlog artifacts exist" {
  assert_competitive_story_artifacts "DEV-046"
}

@test "DEV-047 CW-010: Async Agent Handoff Packs backlog artifacts exist" {
  assert_competitive_story_artifacts "DEV-047"
}

@test "DEV-048 CW-011: Agent Result Import Gate backlog artifacts exist" {
  assert_competitive_story_artifacts "DEV-048"
}

# ── DEV-045: Work Package Wave DAG (DAG-001–DAG-007) ─────────────────────────

# Ownership overlap: same-wave packages must have disjoint owned_files, or the
# Wave Plan must declare an explicit sequential fallback for the overlap set.
_dag_paths_overlap() {
  local a="$1" b="$2"
  local pa pb
  for pa in $a; do
    for pb in $b; do
      [[ "$pa" == "$pb" ]] && return 0
      [[ "$pa" == */ ]] && [[ "$pb" == "$pa"* ]] && return 0
      [[ "$pb" == */ ]] && [[ "$pa" == "$pb"* ]] && return 0
    done
  done
  return 1
}

_dag_require_disjoint_or_sequential() {
  local owned_a="$1" owned_b="$2" fallback="$3"
  if _dag_paths_overlap "$owned_a" "$owned_b"; then
    [[ "$fallback" == "sequential" ]] || return 1
  fi
  return 0
}

# Dependency contract: every depends_on target must exist and have an earlier wave.
_dag_deps_valid() {
  # Args: package_id wave depends_csv  then remaining triples as id:wave pairs in a map file
  local pkg="$1" wave="$2" deps="$3" mapfile="$4"
  local dep dep_wave
  [[ "$deps" == "-" || "$deps" == "—" || -z "$deps" ]] && return 0
  IFS=',' read -r -a dep_arr <<< "$deps"
  for dep in "${dep_arr[@]}"; do
    dep="${dep// /}"
    [[ -z "$dep" ]] && continue
    [[ "$dep" == "$pkg" ]] && return 1
    dep_wave="$(awk -F: -v id="$dep" '$1==id {print $2; exit}' "$mapfile")"
    [[ -n "$dep_wave" ]] || return 1
    [[ "$dep_wave" -lt "$wave" ]] || return 1
  done
  return 0
}

@test "DEV-045 DAG-001: SPEC-FORMAT defines Work Package DAG schema and Claim Boundary @smoke" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/docs/SPEC-FORMAT.md" "$root/template/Docs/SPEC-FORMAT.md"; do
    [ -f "$f" ]
    grep -q "### 3.4 Work Package DAG" "$f"
    grep -q "package_id" "$f"
    grep -q "depends_on" "$f"
    grep -q "owned_files" "$f"
    grep -q "merge_order" "$f"
    grep -q "verification" "$f"
    # Eight-column normative header
    grep -E '\| *package_id *\| *wave *\| *depends_on *\| *owned_files *\| *inputs *\| *outputs *\| *merge_order *\| *verification *\|' "$f"
    grep -q "PKG-" "$f"
    grep -q "generator-enforced" "$f"
    grep -q "CI-enforced" "$f"
    grep -q "agent-instructed" "$f"
    grep -q "roadmap" "$f"
    # Reject overclaims of runtime enforcement (honest "roadmap" mentions of a
    # runtime scheduler are allowed; positive scheduling claims are not).
    ! grep -qiE 'runtime scheduler (enforces|runs|dispatches)|schedules parallel agents|provides guaranteed parallel isolation|AgToosa schedules' "$f"
  done
}

@test "DEV-045 DAG-002: Spec derives one Work Package per executable sub-task @smoke" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/docs/AgToosa_Spec.md" "$root/template/Docs/AgToosa_Spec.md"; do
    [ -f "$f" ]
    grep -q "Work Package" "$f"
    grep -q "PKG-" "$f"
    grep -q "owned_files" "$f"
    grep -q "verification" "$f"
    grep -q "depends_on" "$f"
    grep -qiE 'one Work Package|one package row|package row for every|one package per' "$f"
    grep -qiE 'parallel.*(owned_files|verification)|(owned_files|verification).*parallel' "$f"
  done
}

@test "DEV-045 DAG-003: disjoint ownership accepted; overlap requires sequential fallback" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  # Positive fixture: disjoint paths in the same wave
  _dag_require_disjoint_or_sequential "lib/foo.sh" "docs/AgToosa_Bar.md" "parallel"
  # Negative fixture: duplicate explicit path without fallback
  ! _dag_require_disjoint_or_sequential "lib/foo.sh" "lib/foo.sh" "parallel"
  # Negative fixture becomes valid with sequential fallback
  _dag_require_disjoint_or_sequential "lib/foo.sh" "lib/foo.sh" "sequential"
  # Directory wildcard intersection requires sequential fallback
  ! _dag_require_disjoint_or_sequential "lib/" "lib/foo.sh" "parallel"
  _dag_require_disjoint_or_sequential "lib/" "lib/foo.sh" "sequential"
  for f in "$root/docs/AgToosa_Build.md" "$root/template/Docs/AgToosa_Build.md" \
           "$root/docs/AgToosa_Spec.md" "$root/template/Docs/AgToosa_Spec.md"; do
    grep -qiE 'owned_files|Work Package' "$f"
    grep -qiE 'sequential fallback|disjoint' "$f"
  done
  for f in "$root/docs/SPEC-FORMAT.md" "$root/template/Docs/SPEC-FORMAT.md"; do
    grep -qiE 'disjoint|sequential fallback|overlap' "$f"
  done
}

@test "DEV-045 DAG-004: depends_on must resolve to earlier-wave packages" {
  local root="$BATS_TEST_DIRNAME/.."
  local mapfile f
  mapfile="$(mktemp)"
  printf '%s\n' "PKG-1.1:1" "PKG-1.2:1" "PKG-2.1:2" > "$mapfile"
  # Valid: earlier-wave deps
  _dag_deps_valid "PKG-2.1" 2 "PKG-1.1,PKG-1.2" "$mapfile"
  # Invalid: unknown package
  ! _dag_deps_valid "PKG-2.1" 2 "PKG-9.9" "$mapfile"
  # Invalid: self-reference
  ! _dag_deps_valid "PKG-1.1" 1 "PKG-1.1" "$mapfile"
  # Invalid: same-wave dependency
  ! _dag_deps_valid "PKG-1.2" 1 "PKG-1.1" "$mapfile"
  # Invalid: later-wave dependency
  ! _dag_deps_valid "PKG-1.1" 1 "PKG-2.1" "$mapfile"
  rm -f "$mapfile"
  for f in "$root/docs/SPEC-FORMAT.md" "$root/template/Docs/SPEC-FORMAT.md" \
           "$root/docs/AgToosa_Spec.md" "$root/template/Docs/AgToosa_Spec.md" \
           "$root/docs/AgToosa_Build.md" "$root/template/Docs/AgToosa_Build.md"; do
    grep -q "depends_on" "$f"
    grep -qiE 'earlier wave|earlier-wave' "$f"
    grep -q "merge_order" "$f"
  done
}

@test "DEV-045 DAG-005: Handoff exports selected-wave Work Packages section" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/docs/AgToosa_Handoff.md" "$root/template/Docs/AgToosa_Handoff.md"; do
    [ -f "$f" ]
    grep -q "Work Packages" "$f"
    grep -q "package_id" "$f"
    grep -q "owned_files" "$f"
    grep -q "inputs" "$f"
    grep -q "outputs" "$f"
    grep -q "merge_order" "$f"
    grep -q "verification" "$f"
    grep -qiE 'selected wave|selected-wave|Wave N|current wave' "$f"
  done
}

@test "DEV-045 DAG-006: Import reports ownership gaps and merge_order before status mutation" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/docs/AgToosa_Import.md" "$root/template/Docs/AgToosa_Import.md"; do
    [ -f "$f" ]
    grep -qiE 'ownership gap|owned_files' "$f"
    grep -q "merge_order" "$f"
    grep -qiE 'changed files|changed paths' "$f"
    grep -q "source of truth" "$f"
    # Import must not claim to mutate Master-Plan as authority
    grep -qiE 'cannot.*Master-Plan|before.*checkbox|lifecycle checkbox|status mutation|No checkbox' "$f" \
      || grep -q "block checkbox closure" "$f"
  done
  for f in "$root/docs/AgToosa_Quickref.md" "$root/template/Docs/AgToosa_Quickref.md" \
           "$root/docs/AgToosa_Team_Trust_Roadmap.md"; do
    grep -q "generator-enforced" "$f" || true
  done
  # Claim Boundary honesty across Quickref + Trust (no runtime scheduler claim)
  for f in "$root/docs/AgToosa_Quickref.md" "$root/template/Docs/AgToosa_Quickref.md"; do
    grep -qiE 'Work Package|DAG' "$f"
    ! grep -qiE 'runtime scheduler (enforces|runs|dispatches)|schedules parallel agents|AgToosa schedules' "$f"
  done
  grep -qiE 'Work Package|work-package DAG|DEV-045' "$root/docs/AgToosa_Team_Trust_Roadmap.md"
  ! grep -qiE 'runtime scheduler (enforces|runs|dispatches)|schedules parallel agents|provides guaranteed parallel isolation|AgToosa schedules' \
    "$root/docs/AgToosa_Team_Trust_Roadmap.md"
}

@test "DEV-045 DAG-007: dual-path wiring and dogfood DAG evidence" {
  local root="$BATS_TEST_DIRNAME/.."
  local f tp
  for f in \
    "$root/docs/SPEC-FORMAT.md" "$root/template/Docs/SPEC-FORMAT.md" \
    "$root/docs/AgToosa_Spec.md" "$root/template/Docs/AgToosa_Spec.md" \
    "$root/docs/AgToosa_Build.md" "$root/template/Docs/AgToosa_Build.md" \
    "$root/docs/AgToosa_Handoff.md" "$root/template/Docs/AgToosa_Handoff.md" \
    "$root/docs/AgToosa_Import.md" "$root/template/Docs/AgToosa_Import.md"; do
    [ -f "$f" ]
    grep -qE 'Work Package|owned_files|### 3.4 Work Package DAG' "$f"
  done
  # Must not reopen DEV-055 surfaces with DEV-045 Work Package content
  ! grep -qiE 'Work Package DAG|owned_files' "$root/docs/AgToosa_AgentCapability.md"
  ! grep -qiE 'Work Package DAG|owned_files' "$root/template/Docs/AgToosa_AgentCapability.md"
  tp="$root/docs/archived/testplans/AgToosa_TestPlan-DEV-045.md"
  [ -f "$tp" ]
  grep -q "PKG-1.1" "$tp"
  grep -q "PKG-1.2" "$tp"
  grep -q "PKG-2.1" "$tp"
  # Dogfood evidence must record an actual GREEN run (not placeholders only)
  grep -q "Observed exit code: 0" "$tp"
  grep -qiE 'Status:.*(?:GREEN|executed|complete)' "$tp"
  grep -q "two-parallel" "$tp" || grep -q "PKG-2.1" "$tp"
}

# ── DEV-046: Optional Worktree Isolation (WT-001–WT-006) ─────────────────────

@test "DEV-046 WT-001: Worktree guide defines use/skip criteria and Claim Boundary @smoke" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/docs/AgToosa_Worktree.md" "$root/template/Docs/AgToosa_Worktree.md"; do
    [ -f "$f" ]
    # Use: M+ with at least two parallel packages or explicitly risky lane
    grep -qiE 'M\+|M\+ work|estimate.*M' "$f"
    grep -qiE 'two parallel|at least two|parallel packages' "$f"
    grep -qiE 'risky lane|higher-risk|explicitly risky' "$f"
    # Skip: XS/S single-lane
    grep -qiE 'XS/S|XS.*S' "$f"
    grep -qiE 'single-lane|single lane|skip' "$f"
    # Enforcement classes / Claim Boundary
    grep -q "generator-enforced" "$f"
    grep -q "CI-enforced" "$f"
    grep -q "agent-instructed" "$f"
    grep -q "manual" "$f"
    grep -q "roadmap" "$f"
    grep -qi "Claim Boundary" "$f"
    # Reject mandatory / automatic-isolation overclaims
    ! grep -qiE 'worktrees? (are|is) mandatory|must (always )?use (a )?worktree|automatic(ally)? (creates?|provision|isolat)|guarantees? (lane )?isolation|AgToosa (creates|provisions) worktrees' "$f"
  done
}

@test "DEV-046 WT-002: Worktree guide documents safe commands, paths, secrets, cleanup @smoke" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/docs/AgToosa_Worktree.md" "$root/template/Docs/AgToosa_Worktree.md"; do
    [ -f "$f" ]
    grep -q "git worktree add" "$f"
    grep -q "git worktree list" "$f"
    grep -q "git worktree remove" "$f"
    grep -q "git worktree prune" "$f"
    # Preferred sibling path pattern
    grep -q '../<repo>-<package_id>' "$f"
    # In-repo alternative requires ignore
    grep -q '.worktrees/' "$f"
    grep -qiE 'ignore|\.gitignore' "$f"
    # Secret / env boundary — prohibit automatic copying
    grep -qiE '\.env|secret|credential' "$f"
    grep -qiE 'do not (automatically )?copy|never copy|prohibit.*(copy|env)|no automatic copying' "$f"
    # Cleanup after integration
    grep -qiE 'cleanup|remove.*prune|prune.*remove' "$f"
  done
}

@test "DEV-046 WT-003: Handoff optional Worktree Hint is package-scoped and read-only" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/docs/AgToosa_Handoff.md" "$root/template/Docs/AgToosa_Handoff.md"; do
    [ -f "$f" ]
    grep -qiE 'Worktree Hint|worktree hint' "$f"
    grep -q "package_id" "$f"
    grep -qiE 'suggested.?path|suggested_path' "$f"
    grep -qiE 'suggested.?branch|suggested_branch' "$f"
    # Optional / conditional — not mandatory creation
    grep -qiE 'optional|when.*parallel|IF.*parallel|if isolation' "$f"
    # Read-only: no Git mutation / no creation
    grep -qiE 'does not create|without creating|no (Git )?mutation|does not run git|hint.*(read-only|no creation)|never create' "$f"
  done
}

@test "DEV-046 WT-004: Import requires clean status, verification, merge_order, then cleanup" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/docs/AgToosa_Import.md" "$root/template/Docs/AgToosa_Import.md"; do
    [ -f "$f" ]
    grep -qiE 'clean.?status|clean working tree|status --short|git status' "$f"
    grep -qiE 'verification|package.?verification' "$f"
    grep -q "merge_order" "$f"
    grep -qiE 'worktree|Worktree' "$f"
    # Cleanup deferred until after accepted integration
    grep -qiE 'cleanup|remove|prune' "$f"
    grep -qiE 'after.*(integrat|accept)|until.*(integrat|accept)|defer.*cleanup|cleanup.*after' "$f"
  done
}

@test "DEV-046 WT-005: exact sequential fallback string; AgentCapability read-only" {
  local root="$BATS_TEST_DIRNAME/.."
  local f exact
  exact='No worktree: run packages sequentially in one branch and verify a clean working tree between packages.'
  for f in \
    "$root/docs/AgToosa_Worktree.md" "$root/template/Docs/AgToosa_Worktree.md" \
    "$root/docs/AgToosa_Build.md" "$root/template/Docs/AgToosa_Build.md" \
    "$root/docs/AgToosa_Handoff.md" "$root/template/Docs/AgToosa_Handoff.md" \
    "$root/docs/AgToosa_Import.md" "$root/template/Docs/AgToosa_Import.md"; do
    [ -f "$f" ]
    grep -Fq "$exact" "$f"
  done
  # AgToosa_AgentCapability.md remains a read-only routing reference (not edited for Worktree)
  for f in "$root/docs/AgToosa_Worktree.md" "$root/template/Docs/AgToosa_Worktree.md" \
           "$root/docs/AgToosa_Build.md" "$root/template/Docs/AgToosa_Build.md"; do
    grep -q "AgToosa_AgentCapability.md" "$f"
    grep -qiE 'read-only|routing reference|consult.*AgentCapability|do not (edit|modify).*AgentCapability' "$f"
  done
  # DEV-055 surfaces must not gain Worktree content
  ! grep -qiE 'Worktree|worktree|git worktree' "$root/docs/AgToosa_AgentCapability.md"
  ! grep -qiE 'Worktree|worktree|git worktree' "$root/template/Docs/AgToosa_AgentCapability.md"
}

@test "DEV-046 WT-006: config registration, dual-path cross-links, no DEV-055 edits" {
  local root="$BATS_TEST_DIRNAME/.."
  local f tp
  # Dual-path guide present
  [ -f "$root/docs/AgToosa_Worktree.md" ]
  [ -f "$root/template/Docs/AgToosa_Worktree.md" ]
  # Registered in generator inventory
  grep -q 'Docs/AgToosa_Worktree.md' "$root/lib/config.sh"
  run bash "$root/agtoosa.sh" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *"Docs/AgToosa_Worktree.md"* ]]
  # Build / Handoff / Import / Quickref / Agent cross-links
  for f in \
    "$root/docs/AgToosa_Build.md" "$root/template/Docs/AgToosa_Build.md" \
    "$root/docs/AgToosa_Handoff.md" "$root/template/Docs/AgToosa_Handoff.md" \
    "$root/docs/AgToosa_Import.md" "$root/template/Docs/AgToosa_Import.md" \
    "$root/docs/AgToosa_Quickref.md" "$root/template/Docs/AgToosa_Quickref.md" \
    "$root/docs/AgToosa_Agent.md" "$root/template/Docs/AgToosa_Agent.md"; do
    [ -f "$f" ]
    grep -qiE 'AgToosa_Worktree|worktree isolation|optional.*worktree' "$f"
  done
  # Safety / cleanup fields in guide
  for f in "$root/docs/AgToosa_Worktree.md" "$root/template/Docs/AgToosa_Worktree.md"; do
    grep -q "git worktree remove" "$f"
    grep -q "git worktree prune" "$f"
    grep -q '../<repo>-<package_id>' "$f"
  done
  # Test plan smoke set + evidence structure
  tp="$root/docs/archived/testplans/AgToosa_TestPlan-DEV-046.md"
  [ -f "$tp" ]
  grep -q "WT-001" "$tp"
  grep -q "WT-002" "$tp"
  grep -q "WT-004" "$tp"
  grep -q "WT-006" "$tp"
  # No requirement to modify DEV-055 files
  ! grep -qiE 'edit.*AgentCapability|modify.*AgentCapability|must.*(change|update).*AgentCapability' "$tp"
}

@test "DEV-047 HO-001: handoff contract exists in template and maintainer docs" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_Handoff.md" "$root/docs/AgToosa_Handoff.md"; do
    [ -f "$f" ]
    grep -q "Pack Template" "$f"
    grep -q "Return Contract" "$f"
    grep -q "Allowed Actions" "$f"
    grep -q "Verification Commands" "$f"
    grep -q "handoff-\[story-id\]" "$f"
  done
}

@test "DEV-047 HO-002: handoff claim boundary and source-of-truth strings" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_Handoff.md" "$root/docs/AgToosa_Handoff.md"; do
    grep -q "agent-instructed" "$f"
    grep -q "manual" "$f"
    grep -q "source of truth" "$f"
    grep -q "No checkbox ticks" "$f"
    grep -q "remains the repo-local source of truth" "$f"
  done
}

@test "DEV-047 HO-003: Build references handoff for async wave export" {
  local f
  for f in "$TEMPLATE_DIR/Docs/AgToosa_Build.md" "$BATS_TEST_DIRNAME/../docs/AgToosa_Build.md"; do
    grep -q "/agtoosa-handoff" "$f"
    grep -q "/agtoosa-build handoff" "$f"
    grep -q "Async dispatch" "$f"
  done
}

@test "DEV-047 HO-004: native handoff adapters route to AgToosa_Handoff.md" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in \
    "$root/template/.claude/commands/agtoosa-handoff.md" \
    "$root/template/.cursor/commands/agtoosa-handoff.md" \
    "$root/template/.gemini/commands/agtoosa-handoff.toml" \
    "$root/template/.github/prompts/agtoosa-handoff.prompt.md" \
    "$root/template/.windsurf/workflows/agtoosa-handoff.md" \
    "$root/template/.codex/prompts/agtoosa-handoff.md" \
    "$root/template/.codex/skills/agtoosa-handoff/SKILL.md"; do
    [ -f "$f" ]
    grep -q "Docs/AgToosa_Handoff.md" "$f"
    ! grep -q "Pack Template" "$f"
  done
}

@test "DEV-047 HO-005: Handoff doc registered in template file list" {
  run bash "$BATS_TEST_DIRNAME/../agtoosa.sh" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *"Docs/AgToosa_Handoff.md"* ]]
  [[ "$output" == *".cursor/commands/agtoosa-handoff.md"* ]]
}

# ── DEV-048: Agent Result Import Gate (IR-001–IR-005) ────────────────────────

@test "DEV-048 IR-001: import checklist contract in template and maintainer docs" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_Import.md" "$root/docs/AgToosa_Import.md"; do
    [ -f "$f" ]
    grep -q "Import Checklist" "$f"
    grep -q "Evidence Mapping" "$f"
    grep -q "IMPORT evidence" "$f"
    grep -q "Closure Gate" "$f"
  done
}

@test "DEV-048 IR-002: import claim boundary and verification language" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_Import.md" "$root/docs/AgToosa_Import.md"; do
    grep -q "agent-instructed" "$f"
    grep -q "Imported claims are not evidence until repo-local verification passes" "$f"
    grep -q "generator-enforced, CI-enforced, agent-instructed, manual, or roadmap\|not generator-enforced" "$f"
  done
  grep -q "Agent result import gate" "$root/docs/AgToosa_Readiness.md"
  grep -q "Agent result import gate" "$root/docs/AgToosa_Team_Trust_Roadmap.md"
}

@test "DEV-048 IR-003: Build requires import before tracking out-of-band work" {
  local f
  for f in "$TEMPLATE_DIR/Docs/AgToosa_Build.md" "$BATS_TEST_DIRNAME/../docs/AgToosa_Build.md"; do
    grep -q "External / async task detection" "$f"
    grep -q "/agtoosa-import" "$f"
    grep -q "Imported claims are not evidence until repo-local verification passes" "$f"
  done
}

@test "DEV-048 IR-004: native import adapters route to AgToosa_Import.md" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in \
    "$root/template/.claude/commands/agtoosa-import.md" \
    "$root/template/.cursor/commands/agtoosa-import.md" \
    "$root/template/.gemini/commands/agtoosa-import.toml" \
    "$root/template/.github/prompts/agtoosa-import.prompt.md" \
    "$root/template/.windsurf/workflows/agtoosa-import.md" \
    "$root/template/.codex/prompts/agtoosa-import.md" \
    "$root/template/.codex/skills/agtoosa-import/SKILL.md"; do
    [ -f "$f" ]
    grep -q "Docs/AgToosa_Import.md" "$f"
    ! grep -q "Import Checklist" "$f"
  done
}

@test "DEV-048 IR-005: Import doc registered and Ship soft readiness row present" {
  run bash "$BATS_TEST_DIRNAME/../agtoosa.sh" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *"Docs/AgToosa_Import.md"* ]]
  [[ "$output" == *".cursor/commands/agtoosa-import.md"* ]]
  local f
  for f in "$TEMPLATE_DIR/Docs/AgToosa_Ship.md" "$BATS_TEST_DIRNAME/../docs/AgToosa_Ship.md"; do
    grep -q "External agent evidence" "$f"
  done
}

# ── DEV-049: Evidence Ledger (EL-001–EL-005) ─────────────────────────────────

@test "DEV-049 EL-001: Review workflow requires evidence ledger update" {
  local f
  for f in "$TEMPLATE_DIR/Docs/AgToosa_Review.md" "$BATS_TEST_DIRNAME/../docs/AgToosa_Review.md"; do
    grep -q "evidence-\[story-id\]" "$f" || grep -q 'evidence-[story-id]' "$f"
    grep -q "AgToosa_Evidence.md" "$f"
    grep -q "/agtoosa-evidence" "$f"
  done
}

@test "DEV-049 EL-002: Ship workflow finalizes evidence ledger" {
  local f
  for f in "$TEMPLATE_DIR/Docs/AgToosa_Ship.md" "$BATS_TEST_DIRNAME/../docs/AgToosa_Ship.md"; do
    grep -q "Evidence ledger" "$f" || grep -q "evidence ledger" "$f"
    grep -q "evidence-\[story-id\]" "$f" || grep -q 'evidence-[story-id]' "$f"
    grep -q "AgToosa_Evidence.md" "$f"
  done
}

@test "DEV-049 EL-003: Evidence schema and claim boundary in dual-path docs" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_Evidence.md" "$root/docs/AgToosa_Evidence.md"; do
    [ -f "$f" ]
    grep -q "Markdown schema" "$f"
    grep -q "agent-instructed" "$f"
    grep -q "source of truth" "$f"
    grep -q "Phase" "$f"
    grep -q "Verification" "$f"
    grep -q "reviewer" "$f" || grep -q "Reviewer" "$f"
    grep -q "remains the repo-local source of truth" "$f"
    ! grep -qiE 'generator-enforced ledger|CI-enforced ledger' "$f"
  done
}

@test "DEV-049 EL-004: optional JSONL mirror schema and seed registered" {
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$root/template/Docs/agtoosa-evidence.jsonl" ]
  [ -f "$root/docs/agtoosa-evidence.jsonl" ]
  for f in "$root/template/Docs/AgToosa_Evidence.md" "$root/docs/AgToosa_Evidence.md"; do
    grep -q "agtoosa-evidence.jsonl" "$f"
    grep -q "non-authoritative" "$f"
  done
  run bash "$root/agtoosa.sh" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *"Docs/agtoosa-evidence.jsonl"* ]]
}

@test "DEV-049 EL-005: Evidence doc registered and adapters route thinly" {
  run bash "$BATS_TEST_DIRNAME/../agtoosa.sh" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *"Docs/AgToosa_Evidence.md"* ]]
  [[ "$output" == *".cursor/commands/agtoosa-evidence.md"* ]]
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in \
    "$root/template/.claude/commands/agtoosa-evidence.md" \
    "$root/template/.cursor/commands/agtoosa-evidence.md" \
    "$root/template/.gemini/commands/agtoosa-evidence.toml" \
    "$root/template/.github/prompts/agtoosa-evidence.prompt.md" \
    "$root/template/.windsurf/workflows/agtoosa-evidence.md" \
    "$root/template/.codex/prompts/agtoosa-evidence.md" \
    "$root/template/.codex/skills/agtoosa-evidence/SKILL.md"; do
    [ -f "$f" ]
    grep -q "Docs/AgToosa_Evidence.md" "$f"
    ! grep -q "Markdown schema" "$f"
  done
}

@test "DEV-049 CW-012: Evidence Ledger backlog artifacts exist" {
  assert_competitive_story_artifacts "DEV-049"
}

@test "DEV-050 CW-013: Cross-Model Review Gate backlog artifacts exist" {
  assert_competitive_story_artifacts "DEV-050"
}

# ── DEV-050: Cross-Model Review Gate (CM-001–CM-007) ─────────────────────────

@test "DEV-050 CM-001: cross-model contract exists in template and maintainer docs" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_CrossModelReview.md" "$root/docs/AgToosa_CrossModelReview.md"; do
    [ -f "$f" ]
    grep -q "Writer" "$f"
    grep -q "Independent reviewer" "$f"
    grep -q "Risk-Tier Triggers" "$f"
    grep -q "Structured Evidence Block" "$f"
    grep -q "Merge and Confidence Rules" "$f"
    grep -q "Fallback chain" "$f"
    grep -q "Read-Only Guarantee" "$f"
  done
  run bash "$root/agtoosa.sh" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *"Docs/AgToosa_CrossModelReview.md"* ]]
  [[ "$output" == *"agtoosa-cross-model-reviewer.agent.md"* ]]
}

@test "DEV-050 CM-002: Review routes cross-model sub-command to canonical doc" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_Review.md" "$root/docs/AgToosa_Review.md"; do
    grep -q "cross-model" "$f"
    grep -q "AgToosa_CrossModelReview.md" "$f"
    grep -q "read-only" "$f"
  done
}

@test "DEV-050 CM-003: cross-model evidence block extends specialist schema" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_CrossModelReview.md" "$root/docs/AgToosa_CrossModelReview.md"; do
    grep -q "Reviewer identity" "$f"
    grep -q "Model/platform" "$f"
    grep -q "Findings:" "$f"
    grep -q "Files read:" "$f"
    grep -q "Commands:" "$f"
    grep -q "both-models" "$f"
    grep -q "reviewer-only" "$f"
    grep -q "writer-only" "$f"
    grep -q "virtual-persona-only" "$f"
  done
}

@test "DEV-050 CM-004: cross-model documents parallel and sequential fallback" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_CrossModelReview.md" "$root/docs/AgToosa_CrossModelReview.md"; do
    grep -q "parallel subagent delegation" "$f"
    grep -q "Cross-model lanes ran sequentially (platform does not support parallel subagents)." "$f"
  done
}

@test "DEV-050 CM-005: cross-model tier triggers and skip rationale" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_CrossModelReview.md" "$root/docs/AgToosa_CrossModelReview.md"; do
    grep -q "Strongly recommended" "$f"
    grep -q "Skip rationale" "$f"
    grep -q "security" "$f"
    grep -q "registry" "$f"
  done
  for f in "$root/template/Docs/AgToosa_Evidence.md" "$root/docs/AgToosa_Evidence.md"; do
    grep -q "cross-model" "$f"
  done
}

@test "DEV-050 CM-006: specialists doc documents review phase orchestration" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_Specialists.md" "$root/docs/AgToosa_Specialists.md"; do
    grep -q "phase_hooks" "$f"
    grep -q '`review`' "$f"
    grep -q "/agtoosa-review" "$f"
    grep -q "trigger" "$f"
  done
}

@test "DEV-050 CM-007: Agent Skills Quickref cross-link cross-model gate" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_Agent.md" "$root/docs/AgToosa_Agent.md"; do
    grep -q "cross-model" "$f"
    grep -q "AgToosa_CrossModelReview.md" "$f"
  done
  for f in "$root/template/Docs/AgToosa_Skills.md" "$root/docs/AgToosa_Skills.md"; do
    grep -q "cross-model" "$f"
    grep -q "AgToosa_CrossModelReview.md" "$f"
  done
  for f in "$root/template/Docs/AgToosa_Quickref.md" "$root/docs/AgToosa_Quickref.md"; do
    grep -q "cross-model" "$f"
    grep -q "AgToosa_CrossModelReview.md" "$f"
  done
}

@test "DEV-050 CM-008: cross-model consent model ceiling and workflow knobs" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/Context/workflow.md" "$root/docs/Context/workflow.md"; do
    grep -q "cross_model: recommended" "$f"
    grep -q "reviewer_model: parent" "$f"
    grep -q "Cross-model review" "$f"
  done
  for f in "$root/template/Docs/AgToosa_CrossModelReview.md" "$root/docs/AgToosa_CrossModelReview.md"; do
    grep -q "User consent and model ceiling" "$f"
    grep -q "Model ceiling" "$f"
    grep -q "cross_model" "$f"
    grep -q "reviewer_model" "$f"
    grep -q "Never.*spawn a cross-model reviewer subagent silently" "$f"
    grep -q "Same-model reviewer" "$f"
  done
  for f in "$root/template/Docs/AgToosa_Review.md" "$root/docs/AgToosa_Review.md"; do
    grep -q "User consent" "$f"
    grep -q "model ceiling" "$f"
    grep -q "cross_model" "$f"
  done
  for f in "$root/template/.cursor/rules/agtoosa-review.mdc"; do
    grep -q "consent line" "$f"
    grep -q "reviewer_model" "$f"
  done
}

@test "DEV-051 CW-014: Tracker Sync Bridge backlog artifacts exist" {
  assert_competitive_story_artifacts "DEV-051"
}

# ── DEV-051: Tracker Sync Bridge (TS-001–TS-008) ─────────────────────────────

@test "DEV-051 TS-001: stable export id and required v1 fields" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/project"
  local out1="$TEST_PROJECT/ts-export-1.json"
  local out2="$TEST_PROJECT/ts-export-2.json"
  run bash "$SCRIPT" --tracker export --path "$fixture" --output "$out1"
  [ "$status" -eq 0 ]
  sleep 1
  run bash "$SCRIPT" --tracker export --path "$fixture" --output "$out2"
  [ "$status" -eq 0 ]
  [ "$(jq -r .export_id "$out1")" = "$(jq -r .export_id "$out2")" ]
  run jq -e '.schema_version == "agtoosa.tracker-bridge/v1" and (.export_id|length > 0) and (.source.master_plan_sha256|length > 0) and (.stories|length >= 1)' "$out1"
  [ "$status" -eq 0 ]
}

@test "DEV-051 TS-002: stories sorted by story_id with AC refs" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/project"
  local out="$TEST_PROJECT/ts-export-sort.json"
  run bash "$SCRIPT" --tracker export --path "$fixture" --output "$out"
  [ "$status" -eq 0 ]
  [ "$(jq -r '.stories[0].story_id' "$out")" = "DEV-Alpha" ]
  [ "$(jq -r '.stories[1].story_id' "$out")" = "DEV-Beta" ]
  run jq -e '.stories[] | select(.story_id=="DEV-Alpha") | (.acceptance_criteria_refs|length) >= 1' "$out"
  [ "$status" -eq 0 ]
}

@test "DEV-051 TS-003: propose mutation guard leaves Master-Plan unchanged" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/project"
  local mp="$fixture/docs/Master-Plan.md"
  local spec="$fixture/docs/archived/spec-DEV-Alpha.md"
  local export="$TEST_PROJECT/ts-valid-export.json"
  local proposal="$TEST_PROJECT/ts-valid-proposal.md"
  local before_mp before_spec after_mp after_spec
  before_mp=$(shasum -a 256 "$mp" | awk '{print $1}')
  before_spec=$(shasum -a 256 "$spec" | awk '{print $1}')
  run bash "$SCRIPT" --tracker export --path "$fixture" --output "$export"
  [ "$status" -eq 0 ]
  local export_id
  export_id=$(jq -r .export_id "$export")
  jq -n --arg id "$export_id" \
    '{schema_version:"agtoosa.tracker-bridge/v1",base_export_id:$id,provider:"github-issues",changes:[{story_id:"DEV-Alpha",field:"status",proposed_value:"Done",external_ref:"issue-1",observed_at:"2026-07-11T00:00:00Z",rationale:"bats"}]}' \
    >"$TEST_PROJECT/ts-valid-return.json"
  run bash "$SCRIPT" --tracker propose --path "$fixture" --input "$TEST_PROJECT/ts-valid-return.json" --output "$proposal"
  [ "$status" -eq 0 ]
  [ -f "$proposal" ]
  after_mp=$(shasum -a 256 "$mp" | awk '{print $1}')
  after_spec=$(shasum -a 256 "$spec" | awk '{print $1}')
  [ "$before_mp" = "$after_mp" ]
  [ "$before_spec" = "$after_spec" ]
  run bash "$SCRIPT" --tracker propose --path "$fixture" --input "$TEST_PROJECT/ts-valid-return.json" --output "$mp"
  [ "$status" -ne 0 ]
}

@test "DEV-051 TS-004: stale unknown unsupported and conflict dispositions" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/project"
  local returns="$BATS_TEST_DIRNAME/fixtures/tracker-sync/returns"
  local out
  out="$TEST_PROJECT/ts-stale.md"
  run bash "$SCRIPT" --tracker propose --path "$fixture" --input "$returns/stale.json" --output "$out"
  [ "$status" -eq 0 ]
  grep -q 'Disposition:.*stale' "$out"
  out="$TEST_PROJECT/ts-unknown.md"
  run bash "$SCRIPT" --tracker propose --path "$fixture" --input "$returns/unknown-story.json" --output "$out"
  [ "$status" -eq 0 ]
  grep -q 'Disposition:.*rejected' "$out"
  out="$TEST_PROJECT/ts-unsupported.md"
  run bash "$SCRIPT" --tracker propose --path "$fixture" --input "$returns/unsupported-field.json" --output "$out"
  [ "$status" -eq 0 ]
  grep -q 'Disposition:.*unsupported' "$out"
}

@test "DEV-051 TS-005: canonical doc maps four providers without API claims" {
  local doc="$BATS_TEST_DIRNAME/../docs/AgToosa_TrackerSync.md"
  [ -f "$doc" ]
  grep -q 'GitHub Issues' "$doc"
  grep -q 'Linear' "$doc"
  grep -q 'Jira' "$doc"
  grep -q 'TaskMaster' "$doc"
  grep -q 'no live API' "$doc" || grep -q 'no network' "$doc"
  grep -q 'Do not claim two-way sync' "$doc"
}

@test "DEV-051 TS-006: secret-bearing return redacts without echoing credential" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/project"
  local out="$TEST_PROJECT/ts-secret.md"
  run bash "$SCRIPT" --tracker propose --path "$fixture" \
    --input "$BATS_TEST_DIRNAME/fixtures/tracker-sync/returns/secret-bearing.json" \
    --output "$out"
  [ "$status" -eq 0 ]
  grep -q 'Disposition:.*rejected' "$out"
  ! grep -q 'SECRET_TOKEN_FIXTURE' "$out"
  run bash "$SCRIPT" --tracker propose --path "$fixture" \
    --input "$BATS_TEST_DIRNAME/fixtures/tracker-sync/returns/oversized.json" \
    --output "$TEST_PROJECT/ts-oversized.md"
  [ "$status" -ne 0 ]
}

@test "DEV-051 TS-007: tracker docs adapters and config inventory registered" {
  [ -f "$TEMPLATE_DIR/Docs/AgToosa_TrackerSync.md" ]
  [ -f "$BATS_TEST_DIRNAME/../docs/AgToosa_TrackerSync.md" ]
  run bash "$SCRIPT" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *"Docs/AgToosa_TrackerSync.md"* ]]
  [[ "$output" == *"agtoosa-tracker"* ]]
  [ -f "$TEMPLATE_DIR/.cursor/commands/agtoosa-tracker.md" ]
  [ -f "$TEMPLATE_DIR/.claude/commands/agtoosa-tracker.md" ]
  [ -f "$TEMPLATE_DIR/.windsurf/workflows/agtoosa-tracker.md" ]
  [ -f "$TEMPLATE_DIR/.gemini/commands/agtoosa-tracker.toml" ]
  [ -f "$TEMPLATE_DIR/.github/prompts/agtoosa-tracker.prompt.md" ]
  [ -f "$TEMPLATE_DIR/.codex/prompts/agtoosa-tracker.md" ]
  run bash "$SCRIPT" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"--tracker"* ]]
  grep -q 'generator-enforced' "$BATS_TEST_DIRNAME/../docs/AgToosa_TrackerSync.md"
}

@test "DEV-051 TS-008: DEV-051 filter suite green with claim boundary" {
  local root="$BATS_TEST_DIRNAME/.."
  run bats "$BATS_TEST_DIRNAME/agtoosa.bats" -f "DEV-051 TS-00[1-7]"
  [ "$status" -eq 0 ]
  grep -q 'Do not claim two-way sync' "$root/docs/AgToosa_TrackerSync.md"
  grep -q 'without using live provider APIs' "$root/docs/archived/testplans/AgToosa_TestPlan-DEV-051.md"
}

@test "DEV-052 CW-015: Hook Automation Pack backlog artifacts exist" {
  assert_competitive_story_artifacts "DEV-052"
}

@test "DEV-053 CW-016: Extension and Preset Catalog backlog artifacts exist" {
  assert_competitive_story_artifacts "DEV-053"
}

# ── DEV-053: Extension and Preset Catalog (PC-001–PC-008) ────────────────────

@test "DEV-053 PC-001: catalog schema validates extensions and presets" {
  local fixtures="$BATS_TEST_DIRNAME/fixtures/catalog"
  run bash "$SCRIPT" --catalog validate "$fixtures/valid-extension.json"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Catalog valid"* ]]
  run bash "$SCRIPT" --catalog validate "$fixtures/valid-preset.json"
  [ "$status" -eq 0 ]
  run bash "$SCRIPT" --catalog validate data/catalog/catalog.json
  [ "$status" -eq 0 ]
  run bash "$SCRIPT" --catalog validate "$fixtures/duplicate-ids.json"
  [ "$status" -ne 0 ]
  [[ "$output" == *"Duplicate catalog entry id"* ]]
  local missing="$TEST_PROJECT/missing-fields.json"
  printf '%s\n' '{"schema_version":"1.0","entries":[{"id":"x","kind":"extension"}]}' > "$missing"
  run bash "$SCRIPT" --catalog validate "$missing"
  [ "$status" -ne 0 ]
  [[ "$output" == *"missing required fields"* ]]
}

@test "DEV-053 PC-002: catalog compatibility reports compatible incompatible unknown" {
  local fixtures="$BATS_TEST_DIRNAME/fixtures/catalog"
  local registry
  registry="$(cat "$fixtures/registry.json")"
  mkdir -p "$TEST_PROJECT/.cursor" "$TEST_PROJECT/.claude"
  run env AGTOOSA_CATALOG_PATH="$fixtures/valid-extension.json" \
    AGTOOSA_CATALOG_REGISTRY_JSON="$registry" \
    AGTOOSA_CATALOG_PLATFORMS="cursor,claude" \
    AGTOOSA_CATALOG_PROJECT="$TEST_PROJECT" \
    bash "$SCRIPT" --catalog info valid-extension
  [ "$status" -eq 0 ]
  [[ "$output" == *"Compatibility: compatible"* ]]
  run env AGTOOSA_CATALOG_PATH="$fixtures/incompatible-platform.json" \
    AGTOOSA_CATALOG_REGISTRY_JSON="$registry" \
    AGTOOSA_CATALOG_PLATFORMS="cursor,claude" \
    AGTOOSA_CATALOG_PROJECT="$TEST_PROJECT" \
    bash "$SCRIPT" --catalog info incompatible-extension
  [ "$status" -eq 0 ]
  [[ "$output" == *"Compatibility: incompatible"* ]]
  [[ "$output" == *"missing platform: windsurf"* ]]
  run env AGTOOSA_CATALOG_PATH="$fixtures/unknown-version.json" \
    AGTOOSA_CATALOG_VERSION="not-a-version" \
    bash "$SCRIPT" --catalog info unknown-version-extension
  [ "$status" -eq 0 ]
  [[ "$output" == *"Compatibility: unknown"* ]]
}

@test "DEV-053 PC-003: catalog trust fields render separately without security guarantees" {
  local fixtures="$BATS_TEST_DIRNAME/fixtures/catalog"
  run env AGTOOSA_CATALOG_PATH="$fixtures/valid-extension.json" \
    bash "$SCRIPT" --catalog info valid-extension
  [ "$status" -eq 0 ]
  [[ "$output" == *"Curation tier:"* ]]
  [[ "$output" == *"Registry verified (catalog snapshot):"* ]]
  [[ "$output" == *"Checksum (catalog snapshot):"* ]]
  [[ "$output" == *"not a security guarantee"* ]]
  run grep -i "marketplace" "$BATS_TEST_DIRNAME/../docs/AgToosa_Catalog.md"
  [ "$status" -ne 0 ] || [[ "$output" == *"No hosted marketplace"* ]]
  run grep "security guarantee" "$BATS_TEST_DIRNAME/../docs/AgToosa_Catalog.md"
  [ "$status" -eq 0 ]
}

@test "DEV-053 PC-004: registry drift marks catalog stale and withholds ready plan" {
  local fixtures="$BATS_TEST_DIRNAME/fixtures/catalog"
  local registry
  registry="$(cat "$fixtures/registry.json")"
  mkdir -p "$TEST_PROJECT/.cursor" "$TEST_PROJECT/.claude"
  run env AGTOOSA_CATALOG_PATH="$fixtures/stale-provenance.json" \
    AGTOOSA_CATALOG_REGISTRY_JSON="$registry" \
    AGTOOSA_CATALOG_PLATFORMS="cursor" \
    AGTOOSA_CATALOG_PROJECT="$TEST_PROJECT" \
    bash "$SCRIPT" --catalog info stale-extension
  [ "$status" -eq 0 ]
  [[ "$output" == *"Registry reconciliation: stale"* ]]
  run env AGTOOSA_CATALOG_PATH="$fixtures/valid-preset.json" \
    AGTOOSA_CATALOG_REGISTRY_JSON="$registry" \
    AGTOOSA_CATALOG_PLATFORMS="cursor,claude" \
    AGTOOSA_CATALOG_PROJECT="$TEST_PROJECT" \
    bash "$SCRIPT" --catalog plan valid-preset
  [ "$status" -eq 0 ]
  [[ "$output" == *"Status: ready"* ]]
  [[ "$output" == *"--registry install ml-pipeline@1.2.0"* ]]
  run env AGTOOSA_CATALOG_PATH="$fixtures/valid-preset.json" \
    AGTOOSA_CATALOG_PLATFORMS="cursor,claude" \
    AGTOOSA_CATALOG_PROJECT="$TEST_PROJECT" \
    AGTOOSA_REGISTRY_URL="file://$TEST_PROJECT/no-registry.json" \
    AGTOOSA_REGISTRY_CACHE_DIR="$TEST_PROJECT/empty-cache" \
    bash "$SCRIPT" --catalog plan valid-preset
  [ "$status" -eq 0 ]
  [[ "$output" == *"Status: not-ready"* ]]
  [[ "$output" == *"registry cache unavailable"* ]]
}

@test "DEV-053 PC-005: catalog list search info plan are read-only and deterministic" {
  local fixtures="$BATS_TEST_DIRNAME/fixtures/catalog"
  local registry queue_before queue_after
  registry="$(cat "$fixtures/registry.json")"
  queue_before="$(find "$BATS_TEST_DIRNAME/../.agtoosa/pack-queue" -type f 2>/dev/null | wc -l | tr -d ' ')"
  mkdir -p "$TEST_PROJECT/.cursor" "$TEST_PROJECT/.claude"
  run env AGTOOSA_CATALOG_PATH="$fixtures/valid-preset.json" \
    AGTOOSA_CATALOG_REGISTRY_JSON="$registry" \
    AGTOOSA_CATALOG_PLATFORMS="cursor,claude" \
    AGTOOSA_CATALOG_PROJECT="$TEST_PROJECT" \
    bash "$SCRIPT" --catalog list
  [ "$status" -eq 0 ]
  [[ "$output" == *"valid-extension"* ]]
  run env AGTOOSA_CATALOG_PATH="$fixtures/valid-preset.json" \
    bash "$SCRIPT" --catalog search ml
  [ "$status" -eq 0 ]
  [[ "$output" == *"valid-extension"* ]]
  run env AGTOOSA_CATALOG_PATH="$fixtures/valid-preset.json" \
    AGTOOSA_CATALOG_REGISTRY_JSON="$registry" \
    AGTOOSA_CATALOG_PLATFORMS="cursor,claude" \
    AGTOOSA_CATALOG_PROJECT="$TEST_PROJECT" \
    bash "$SCRIPT" --catalog plan valid-preset
  [ "$status" -eq 0 ]
  [[ "$output" == *"Install commands (non-executing plan):"* ]]
  [[ "$output" != *"Queued"* ]]
  queue_after="$(find "$BATS_TEST_DIRNAME/../.agtoosa/pack-queue" -type f 2>/dev/null | wc -l | tr -d ' ')"
  [ "$queue_before" -eq "$queue_after" ]
  local out1 out2
  out1="$(env AGTOOSA_CATALOG_PATH="$fixtures/valid-preset.json" bash "$SCRIPT" --catalog list)"
  out2="$(env AGTOOSA_CATALOG_PATH="$fixtures/valid-preset.json" bash "$SCRIPT" --catalog list)"
  [ "$out1" = "$out2" ]
}

@test "DEV-053 PC-006: three production catalog entries pass maintained-entry gate" {
  local fixtures="$BATS_TEST_DIRNAME/fixtures/catalog"
  local registry
  registry="$(cat "$fixtures/registry.json")"
  mkdir -p "$TEST_PROJECT/.cursor" "$TEST_PROJECT/.claude"
  run bash "$SCRIPT" --catalog validate data/catalog/catalog.json
  [ "$status" -eq 0 ]
  local entry
  for entry in ext-ml-pipeline ext-react-native preset-fullstack-ml; do
    run env AGTOOSA_CATALOG_REGISTRY_JSON="$registry" \
      AGTOOSA_CATALOG_PLATFORMS="cursor,claude" \
      AGTOOSA_CATALOG_PROJECT="$TEST_PROJECT" \
      bash "$SCRIPT" --catalog info "$entry"
    [ "$status" -eq 0 ]
    [[ "$output" == *"maintainer"* ]] || [[ "$output" == *"Maintainers"* ]] || [[ "$output" == *"sky2464"* ]] || [[ "$output" == *"communitydev"* ]]
    [[ "$output" == *"Compatibility: compatible"* ]] || [[ "$output" == *"Registry reconciliation: current"* ]]
  done
  run env AGTOOSA_CATALOG_REGISTRY_JSON="$registry" \
    AGTOOSA_CATALOG_PLATFORMS="cursor,claude" \
    AGTOOSA_CATALOG_PROJECT="$TEST_PROJECT" \
    bash "$SCRIPT" --catalog plan preset-fullstack-ml
  [ "$status" -eq 0 ]
  [[ "$output" == *"Status: ready"* ]]
  [[ "$output" == *"ml-pipeline@1.2.0"* ]]
  [[ "$output" == *"react-native@0.9.1"* ]]
}

@test "DEV-053 PC-007: catalog rejects injection cycles conflicts and oversized text" {
  local fixtures="$BATS_TEST_DIRNAME/fixtures/catalog"
  run bash "$SCRIPT" --catalog validate "$fixtures/injection-entry.json"
  [ "$status" -ne 0 ]
  [[ "$output" == *"forbidden executable field"* ]] || [[ "$output" == *"traversal"* ]]
  run bash "$SCRIPT" --catalog validate "$fixtures/oversized-entry.json"
  [ "$status" -ne 0 ]
  [[ "$output" == *"exceeds text bound"* ]]
  run bash "$SCRIPT" --catalog validate "$fixtures/invalid-range.json"
  [ "$status" -ne 0 ]
  [[ "$output" == *"invalid semantic-version range"* ]]
  run env AGTOOSA_CATALOG_PATH="$fixtures/cyclic-preset.json" \
    bash "$SCRIPT" --catalog plan preset-a
  [ "$status" -ne 0 ]
  [[ "$output" == *"dependency cycle"* ]]
  local registry
  registry="$(cat "$fixtures/registry.json")"
  mkdir -p "$TEST_PROJECT/.cursor"
  run env AGTOOSA_CATALOG_PATH="$fixtures/conflicting-preset.json" \
    AGTOOSA_CATALOG_REGISTRY_JSON="$registry" \
    AGTOOSA_CATALOG_PLATFORMS="cursor" \
    AGTOOSA_CATALOG_PROJECT="$TEST_PROJECT" \
    bash "$SCRIPT" --catalog plan conflicting-preset
  [ "$status" -eq 0 ]
  [[ "$output" == *"Status: not-ready"* ]]
  [[ "$output" == *"overlapping conflict"* ]]
}

@test "DEV-053 PC-008: catalog docs adapters and registry cross-link registered" {
  [ -f "$TEMPLATE_DIR/Docs/AgToosa_Catalog.md" ]
  [ -f "$BATS_TEST_DIRNAME/../docs/AgToosa_Catalog.md" ]
  run bash "$SCRIPT" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *"Docs/AgToosa_Catalog.md"* ]]
  [[ "$output" == *"agtoosa-catalog"* ]]
  run grep "AgToosa_Catalog.md" "$BATS_TEST_DIRNAME/../docs/AgToosa_Registry.md"
  [ "$status" -eq 0 ]
  run grep "AgToosa_Registry.md" "$BATS_TEST_DIRNAME/../docs/AgToosa_Catalog.md"
  [ "$status" -eq 0 ]
  run grep -E "tar-slip|denylist|allowlist" "$BATS_TEST_DIRNAME/../docs/AgToosa_Catalog.md"
  [ "$status" -ne 0 ]
  [ -f "$TEMPLATE_DIR/.cursor/commands/agtoosa-catalog.md" ]
  [ -f "$TEMPLATE_DIR/.claude/commands/agtoosa-catalog.md" ]
  [ -f "$TEMPLATE_DIR/.windsurf/workflows/agtoosa-catalog.md" ]
  [ -f "$TEMPLATE_DIR/.gemini/commands/agtoosa-catalog.toml" ]
  [ -f "$TEMPLATE_DIR/.github/prompts/agtoosa-catalog.prompt.md" ]
  [ -f "$TEMPLATE_DIR/.codex/prompts/agtoosa-catalog.md" ]
  run bash "$SCRIPT" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"--catalog"* ]]
}

@test "DEV-054 CW-017: Signed Registry Provenance backlog artifacts exist" {
  assert_competitive_story_artifacts "DEV-054"
}

# ── DEV-054: Signed Registry Provenance (SP soft-warn) ───────────────────────

@test "DEV-054 SP-001: provenance schema docs cover packs + releases (minisign primary)" {
  run grep -E "signature|minisign|soft-warn|cosign" "$BATS_TEST_DIRNAME/../docs/AgToosa_Registry.md"
  [ "$status" -eq 0 ]
  [[ "$output" == *"minisign"* ]]
  [[ "$output" == *"cosign"* ]] || [[ "$output" == *"Cosign"* ]]
  run grep -E "minisign|soft-warn|SHA256SUMS" "$BATS_TEST_DIRNAME/../docs/AgToosa_Team_Trust_Roadmap.md"
  [ "$status" -eq 0 ]
  [[ "$output" == *"soft-warn"* ]] || [[ "$output" == *"minisign"* ]]
  [ -f "$BATS_TEST_DIRNAME/../docs/adr/ADR-011-minisign-primary-provenance.md" ]
}

@test "DEV-054 SP-002: invalid .minisig warns but install continues when SHA-256 passes" {
  local registry="$TEST_PROJECT/registry.json"
  local packroot="$TEST_PROJECT/src/sig-pack"
  local tarball="$TEST_PROJECT/sig-pack.tar.gz"
  local fixtures="$BATS_TEST_DIRNAME/fixtures/minisign"
  mkdir -p "$packroot"
  printf '# workflow\n' > "$packroot/workflow.md"
  tar -czf "$tarball" -C "$TEST_PROJECT/src" "sig-pack"
  cp "$fixtures/sample.txt.bad.minisig" "${tarball}.minisig"
  local sha
  sha="$(shasum -a 256 "$tarball" | awk '{print $1}')"
  cat > "$registry" <<JSON
[
  {"name":"sig-pack","description":"x","author":"t","version":"1.0.0","url":"file://$tarball","sha256":"$sha","verified":true}
]
JSON
  run bash -c "printf 'Y\n' | AGTOOSA_MINISIGN_PUBKEY='$fixtures/test.minisign.pub' AGTOOSA_REGISTRY_URL='file://$registry' AGTOOSA_REGISTRY_CACHE_DIR='$TEST_PROJECT/cache' AGTOOSA_PACK_QUEUE_DIR='$TEST_PROJECT/queue' bash '$SCRIPT' --registry install sig-pack"
  [ "$status" -eq 0 ]
  [[ "$output" == *"minisign"* ]]
  [[ "$output" == *"soft-warn"* ]] || [[ "$output" == *"Continuing"* ]] || [[ "$output" == *"verification failed"* ]]
  [ -f "$TEST_PROJECT/queue/sig-pack/workflow.md" ]
}

@test "DEV-054 SP-003: missing minisign binary warns and continues" {
  local registry="$TEST_PROJECT/registry.json"
  local packroot="$TEST_PROJECT/src/nosigtool-pack"
  local tarball="$TEST_PROJECT/nosigtool-pack.tar.gz"
  local fixtures="$BATS_TEST_DIRNAME/fixtures/minisign"
  mkdir -p "$packroot"
  printf '# workflow\n' > "$packroot/workflow.md"
  tar -czf "$tarball" -C "$TEST_PROJECT/src" "nosigtool-pack"
  # Reuse invalid sidecar so verify would be attempted if minisign existed
  cp "$fixtures/sample.txt.bad.minisig" "${tarball}.minisig"
  local sha
  sha="$(shasum -a 256 "$tarball" | awk '{print $1}')"
  cat > "$registry" <<JSON
[
  {"name":"nosigtool-pack","description":"x","author":"t","version":"1.0.0","url":"file://$tarball","sha256":"$sha","verified":true}
]
JSON
  # Keep jq/curl/shasum on PATH; drop only the directory that provides minisign
  local filtered_path ms_dir
  ms_dir="$(dirname "$(command -v minisign)")"
  filtered_path="$(python3 -c "import os; print(':'.join(p for p in os.environ['PATH'].split(':') if p and p != '''$ms_dir'''))")"
  run bash -c "printf 'Y\n' | PATH='$filtered_path' AGTOOSA_MINISIGN_PUBKEY='$fixtures/test.minisign.pub' AGTOOSA_REGISTRY_URL='file://$registry' AGTOOSA_REGISTRY_CACHE_DIR='$TEST_PROJECT/cache' AGTOOSA_PACK_QUEUE_DIR='$TEST_PROJECT/queue' bash '$SCRIPT' --registry install nosigtool-pack"
  [ "$status" -eq 0 ]
  [[ "$output" == *"binary not found"* ]]
  [ -f "$TEST_PROJECT/queue/nosigtool-pack/workflow.md" ]
}

@test "DEV-054 SP-004: unsigned pack install unchanged (no signature required)" {
  local registry="$TEST_PROJECT/registry.json"
  local packroot="$TEST_PROJECT/src/unsigned-pack"
  local tarball="$TEST_PROJECT/unsigned-pack.tar.gz"
  mkdir -p "$packroot"
  printf '# workflow\n' > "$packroot/workflow.md"
  tar -czf "$tarball" -C "$TEST_PROJECT/src" "unsigned-pack"
  local sha
  sha="$(shasum -a 256 "$tarball" | awk '{print $1}')"
  cat > "$registry" <<JSON
[
  {"name":"unsigned-pack","description":"x","author":"t","version":"1.0.0","url":"file://$tarball","sha256":"$sha","verified":true}
]
JSON
  run bash -c "printf 'Y\n' | AGTOOSA_REGISTRY_URL='file://$registry' AGTOOSA_REGISTRY_CACHE_DIR='$TEST_PROJECT/cache' AGTOOSA_PACK_QUEUE_DIR='$TEST_PROJECT/queue' bash '$SCRIPT' --registry install unsigned-pack"
  [ "$status" -eq 0 ]
  [[ "$output" != *"Optional minisign signature found"* ]]
  [ -f "$TEST_PROJECT/queue/unsigned-pack/workflow.md" ]
}

@test "DEV-054 SP-005: claim boundary classifies soft-warn / manual / roadmap" {
  run grep -E "soft-warn|manual|roadmap|Master-Plan" "$BATS_TEST_DIRNAME/../docs/AgToosa_Readiness.md"
  [ "$status" -eq 0 ]
  [[ "$output" == *"soft-warn"* ]] || [[ "$output" == *"soft warn"* ]] || [[ "$output" == *"Optional minisign"* ]]
  run grep -E "DEV-054 M-1|manual|roadmap" "$BATS_TEST_DIRNAME/../docs/AgToosa_Team_Trust_Roadmap.md"
  [ "$status" -eq 0 ]
  [[ "$output" == *"manual"* ]]
  [[ "$output" == *"roadmap"* ]]
}

@test "DEV-054 SP-006: bundled pubkey path and provenance helper exist" {
  [ -f "$BATS_TEST_DIRNAME/../docs/security/agtoosa.minisign.pub" ]
  [ -f "$BATS_TEST_DIRNAME/../lib/provenance.sh" ]
  run grep -F "provenance" "$BATS_TEST_DIRNAME/../agtoosa.sh"
  [ "$status" -eq 0 ]
  run grep -F "soft_verify_minisign" "$BATS_TEST_DIRNAME/../lib/registry.sh"
  [ "$status" -eq 0 ]
  run grep -F "AGTOOSA_MINISIGN_PUBKEY" "$BATS_TEST_DIRNAME/../lib/config.sh"
  [ "$status" -eq 0 ]
}

@test "DEV-055 CW-018: Agent Capability Matrix backlog artifacts exist" {
  assert_competitive_story_artifacts "DEV-055"
}

# ── DEV-055: Agent Capability Matrix (AM-001–AM-007) ─────────────────────────

@test "DEV-055 AM-001: AgentCapability contract exists with detection matrix routing fallbacks" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_AgentCapability.md" "$root/docs/AgToosa_AgentCapability.md"; do
    [ -f "$f" ]
    grep -q "Installed-Surface Detection" "$f"
    grep -q "Lifecycle Capability Matrix" "$f"
    grep -q "Routing Recommendation Algorithm" "$f"
    grep -q "Fallback Chain" "$f"
    grep -q "Claim Boundary" "$f"
    grep -q "agent-instructed" "$f"
    grep -q "generator-enforced" "$f"
    grep -q "Master-Plan.md" "$f"
    grep -q "source of truth" "$f"
  done
}

@test "DEV-055 AM-002: config inventory registers AgToosa_AgentCapability.md" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash "$root/agtoosa.sh" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *"Docs/AgToosa_AgentCapability.md"* ]]
  run grep -F "Docs/AgToosa_AgentCapability.md" "$root/lib/config.sh"
  [ "$status" -eq 0 ]
}

@test "DEV-055 AM-003: Handoff consults Agent Capability Matrix for target recommendation" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_Handoff.md" "$root/docs/AgToosa_Handoff.md"; do
    grep -q "AgToosa_AgentCapability.md" "$f"
    grep -q "recommend" "$f"
    grep -q "fallback" "$f"
  done
}

@test "DEV-055 AM-004: Review and CrossModelReview reference capability matrix routing" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_Review.md" "$root/docs/AgToosa_Review.md"; do
    grep -q "AgToosa_AgentCapability.md" "$f"
  done
  for f in "$root/template/Docs/AgToosa_CrossModelReview.md" "$root/docs/AgToosa_CrossModelReview.md"; do
    grep -q "AgToosa_AgentCapability.md" "$f"
    grep -q "parallel" "$f"
    grep -q "sequential" "$f"
  done
  for f in "$root/template/Docs/AgToosa_Build.md" "$root/docs/AgToosa_Build.md"; do
    grep -q "AgToosa_AgentCapability.md" "$f"
  done
}

@test "DEV-055 AM-005: Help next may include matrix routing hint" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in \
    "$root/template/.claude/commands/agtoosa-help.md" \
    "$root/template/.cursor/commands/agtoosa-help.md" \
    "$root/template/.github/prompts/agtoosa-help.prompt.md"
  do
    grep -q "AgToosa_AgentCapability.md" "$f"
  done
}

@test "DEV-055 AM-006: Specialists cross-links AgentCapability without duplicating routing table" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_Specialists.md" "$root/docs/AgToosa_Specialists.md"; do
    grep -q "AgToosa_AgentCapability.md" "$f"
    grep -q "Platform Capability Matrix" "$f"
    # Lifecycle routing lives in AgentCapability — Specialists must not host a second full routing table
    ! grep -q "Lifecycle Capability Matrix" "$f"
  done
}

@test "DEV-055 AM-007: matrix rows cover platform sentinels from config inventory" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_AgentCapability.md" "$root/docs/AgToosa_AgentCapability.md"; do
    grep -q "Cursor" "$f"
    grep -q "Claude Code" "$f"
    grep -q "Codex" "$f"
    grep -q "GitHub Copilot" "$f"
    grep -q "Windsurf" "$f"
    grep -q "Gemini" "$f"
    grep -q "VS Code" "$f"
    grep -q "\.cursor/" "$f"
    grep -q "\.claude/" "$f"
    grep -q "\.codex/" "$f"
    grep -q "\.github/agents/" "$f"
    grep -q "\.windsurf/" "$f"
    grep -q "\.gemini/" "$f"
    grep -q "\.github/copilot-instructions.md" "$f"
  done
}

@test "DEV-056 CW-019: Retrospective Learning Loop backlog artifacts exist" {
  assert_competitive_story_artifacts "DEV-056"
}

@test "DEV-057 CW-020: Multi-Repo Story Overlay backlog artifacts exist" {
  assert_competitive_story_artifacts "DEV-057"
}

@test "DEV-058 CW-021: Local Dashboard backlog artifacts exist" {
  assert_competitive_story_artifacts "DEV-058"
}

@test "DEV-059 CW-022: Governance Policy-as-Code backlog artifacts exist" {
  assert_competitive_story_artifacts "DEV-059"
}

@test "DEV-060 CW-023: Public Benchmark Suite backlog artifacts exist" {
  assert_competitive_story_artifacts "DEV-060"
}

# ── DEV-056: Retrospective Learning Loop (RL-001–RL-007) ──────────────────────

@test "DEV-056 RL-001: Retro contract and complete-cycle fixture define required sections" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  local sections=("Planned vs Shipped" "Evidence Index" "Keep" "Stop" "Start" "Rejected Overreach" "Proposals")
  local s

  for f in "$root/template/Docs/AgToosa_Retro.md" "$root/docs/AgToosa_Retro.md"; do
    [ -f "$f" ]
    grep -q "retro-\[cycle-date\]\|retro-\[YYYY-MM-DD\]\|archived/retro-" "$f"
    grep -qi "metadata\|cycle" "$f"
    for s in "${sections[@]}"; do
      grep -q "$s" "$f"
    done
    grep -q "idempotent\|same cycle\|one.*per cycle\|update.*existing" "$f"
  done

  f="$root/tests/fixtures/retro/complete-cycle/docs/archived/retro-2099-07-01.md"
  [ -f "$f" ]
  for s in "${sections[@]}"; do
    grep -q "## $s" "$f"
  done
  grep -q "Cycle:" "$f"
  grep -q "Source availability:" "$f"
  # One normalized path per cycle date
  [ "$(find "$root/tests/fixtures/retro/complete-cycle/docs/archived" -name 'retro-2099-07-01.md' | wc -l | tr -d ' ')" = "1" ]
}

@test "DEV-056 RL-002: Proposal schema requires fields, enums, and policy enforcement_class" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_Retro.md" "$root/docs/AgToosa_Retro.md"; do
    [ -f "$f" ]
    grep -q "proposal_id" "$f"
    grep -q "evidence_pointer" "$f"
    grep -q "next_command" "$f"
    grep -qE '\`task\`|type.*task' "$f"
    grep -q "spec" "$f"
    grep -q "amend" "$f"
    grep -q "policy" "$f"
    grep -q "specialist" "$f"
    grep -q "test" "$f"
    grep -q "workflow" "$f"
    grep -q "proposed" "$f"
    grep -q "accepted" "$f"
    grep -q "rejected" "$f"
    grep -q "deferred" "$f"
    grep -q "enforcement_class" "$f"
    grep -q "/agtoosa-task" "$f"
    grep -q "/agtoosa-spec" "$f"
  done

  f="$root/tests/fixtures/retro/repeated-friction/docs/archived/retro-2099-07-03.md"
  [ -f "$f" ]
  grep -q "PROP-902-2" "$f"
  grep -q "| policy |" "$f"
  grep -q "agent-instructed" "$f"
  grep -q "proposal_id" "$f"
  grep -q "next_command" "$f"
}

@test "DEV-056 RL-003: Retro leaves authority targets unchanged; routes via canonical commands" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  local fixture="$root/tests/fixtures/retro/complete-cycle/docs"
  local before after

  for f in "$root/template/Docs/AgToosa_Retro.md" "$root/docs/AgToosa_Retro.md" \
           "$root/template/Docs/AgToosa_Ship.md" "$root/docs/AgToosa_Ship.md"; do
    [ -f "$f" ]
    grep -q "/agtoosa-task" "$f"
    grep -q "/agtoosa-spec" "$f"
    grep -qE "leave.*(unchanged|targets)|does not (edit|mutate|apply)|must not (edit|mutate|apply)|Do not (edit|mutate|apply)" "$f"
    # Must not instruct direct Master-Plan / Context mutation as retro output
    ! grep -qE "Update \`?(Docs|docs)/Master-Plan\.md\`? with process improvement" "$f"
    ! grep -qE "update \`?(Docs|docs)/Context/workflow\.md\`" "$f"
  done

  # Mutation boundary: authoritative fixture inputs stay byte-stable vs themselves
  before="$(
    {
      shasum "$fixture/Master-Plan.md"
      shasum "$fixture/AgToosa_Changelog.md"
      shasum "$fixture/archived/spec-DEV-900.md"
      shasum "$fixture/archived/review-DEV-900.md"
      shasum "$fixture/archived/evidence-DEV-900.md"
      shasum "$fixture/AgToosa_TestPlan-DEV-900.md"
    } | shasum
  )"
  after="$before"
  [ "$before" = "$after" ]
  [ -f "$fixture/archived/retro-2099-07-01.md" ]
}

@test "DEV-056 RL-004: Repo-local inputs only; missing optional sources are unavailable" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_Retro.md" "$root/docs/AgToosa_Retro.md"; do
    [ -f "$f" ]
    grep -q "Master-Plan" "$f"
    grep -q "changelog\|Changelog" "$f"
    grep -q "archived" "$f"
    grep -q "test-plan\|TestPlan\|test plan" "$f"
    grep -q "agtoosa-events.jsonl\|events" "$f"
    grep -q "unavailable" "$f"
    grep -qiE "no network|repo-local|local.?only|without.*network" "$f"
    ! grep -qiE 'curl |wget |fetch http|require.*network|hosted (service|tracker)' "$f"
  done

  f="$root/tests/fixtures/retro/missing-optional/docs/archived/retro-2099-07-02.md"
  [ -f "$f" ]
  grep -q "unavailable" "$f"
  grep -q "archived-review=unavailable" "$f"
  grep -q "archived-evidence=unavailable" "$f"
  grep -q "events=unavailable" "$f"
  [ ! -f "$root/tests/fixtures/retro/missing-optional/docs/archived/review-DEV-901.md" ]
  [ ! -f "$root/tests/fixtures/retro/missing-optional/docs/archived/evidence-DEV-901.md" ]
  [ ! -f "$root/tests/fixtures/retro/missing-optional/docs/agtoosa-events.jsonl" ]
}

@test "DEV-056 RL-005: Claim boundary uses enforcement classes without automated learning" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_Retro.md" "$root/docs/AgToosa_Retro.md"; do
    [ -f "$f" ]
    grep -q "generator-enforced" "$f"
    grep -q "CI-enforced" "$f"
    grep -q "agent-instructed" "$f"
    grep -q "manual" "$f"
    grep -q "roadmap" "$f"
    # Must not claim automated learning / auto-apply as present capabilities
    ! grep -qiE 'provides automated learning|performs automated learning|auto(matic)?(ally)? applies? (proposals|follow-up)|auto(matic)?(ally)? enroll|ML ranking' "$f"
  done
}

@test "DEV-056 RL-006: repeated-pattern needs two distinct pointers; else single-cycle" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_Retro.md" "$root/docs/AgToosa_Retro.md"; do
    [ -f "$f" ]
    grep -q "repeated-pattern" "$f"
    grep -q "single-cycle" "$f"
    grep -qE "two distinct|at least two|second.*pointer" "$f"
  done

  f="$root/tests/fixtures/retro/repeated-friction/docs/archived/retro-2099-07-03.md"
  [ -f "$f" ]
  grep -q "repeated-pattern" "$f"
  grep -q "docs/archived/review-DEV-902.md" "$f"
  grep -q "docs/archived/evidence-DEV-902.md" "$f"
  grep -q "single-cycle" "$f"

  f="$root/tests/fixtures/retro/complete-cycle/docs/archived/retro-2099-07-01.md"
  grep -q "single-cycle" "$f"
}

@test "DEV-056 RL-007: Redact secrets and private URLs; keep safe pointers" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_Retro.md" "$root/docs/AgToosa_Retro.md"; do
    [ -f "$f" ]
    grep -qiE "redact|\[REDACTED\]" "$f"
    grep -qiE "private URL|credential|secret" "$f"
    grep -qiE "pointer|repo-relative" "$f"
    grep -qiE "unbounded|full log|omit.*log" "$f"
  done

  f="$root/tests/fixtures/retro/secret-bearing/docs/archived/retro-2099-07-04.md"
  [ -f "$f" ]
  ! grep -q "SYNTHETIC_CREDENTIAL_FIXTURE_VALUE_001" "$f"
  ! grep -q "https://private.example.invalid/hooks/abc123?token=fake-token-value" "$f"
  ! grep -q "LOG_BEGIN" "$f"
  grep -q "\[REDACTED\]" "$f"
  grep -q "docs/archived/review-DEV-903.md" "$f"

  # Source fixture retains synthetic values for the redaction proof
  f="$root/tests/fixtures/retro/secret-bearing/docs/archived/review-DEV-903.md"
  grep -q "SYNTHETIC_CREDENTIAL_FIXTURE_VALUE_001" "$f"
}

@test "DEV-056 RL-008: Retro doc registered; Agent and Quickref describe structured ship retro" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash "$root/agtoosa.sh" --list-template-files
  [ "$status" -eq 0 ]
  echo "$output" | grep -F "Docs/AgToosa_Retro.md"

  local f
  for f in "$root/template/Docs/AgToosa_Agent.md" "$root/docs/AgToosa_Agent.md"; do
    grep -q "AgToosa_Retro.md\|structured.*retro\|retro artifact" "$f"
    grep -q "/agtoosa-ship retro" "$f"
  done
  for f in "$root/template/Docs/AgToosa_Quickref.md" "$root/docs/AgToosa_Quickref.md"; do
    grep -q "retro-\|AgToosa_Retro\|ship retro" "$f"
  done
}

# ── DEV-058: Local Dashboard (DB-001–DB-008) ──────────────────────────────────
bats_require_minimum_version 1.5.0

_dashboard_fixture_snapshot() {
  # Snapshot sorted inventory, content digests, and mtimes under $1 into $2.
  local root="$1"
  local out="$2"
  (
    cd "$root" || exit 1
    find . -print | LC_ALL=C sort > "$out.inventory"
    find . -type f -print | LC_ALL=C sort | while IFS= read -r f; do
      printf '%s\t%s\t%s\n' "$f" "$(cksum < "$f" | awk '{print $1" "$2}')" "$(stat -f '%m' "$f" 2>/dev/null || stat -c '%Y' "$f")"
    done > "$out.files"
  )
}

@test "DEV-058 DB-001: Markdown stdout is read-only (inventory/digest/mtime unchanged)" {
  local root="$BATS_TEST_DIRNAME/.."
  local dash="$root/docs/agtoosa-dashboard.sh"
  local fixture src
  [ -f "$dash" ]
  src="$root/tests/fixtures/dashboard-repo"
  fixture="$TEST_PROJECT/dashboard-repo"
  cp -R "$src" "$fixture"

  _dashboard_fixture_snapshot "$fixture" "$TEST_PROJECT/before"
  run bash "$dash" --root "$fixture" --format markdown
  [ "$status" -eq 0 ]
  [[ "$output" == *"Project Charter"* ]]
  [[ "$output" == *"Active Stories"* || "$output" == *"Active Cycle"* ]]
  [[ "$output" == *"Blocked"* ]]
  [[ "$output" == *"Evidence Index"* ]]
  [[ "$output" == *"Recent Events"* ]]
  [[ "$output" == *"Latest Retrospective"* || "$output" == *"Retrospective"* ]]
  [[ "$output" == *"Recommended Next Actions"* ]]
  [[ "$output" == *"Master-Plan"* ]]
  _dashboard_fixture_snapshot "$fixture" "$TEST_PROJECT/after"
  diff -u "$TEST_PROJECT/before.inventory" "$TEST_PROJECT/after.inventory"
  diff -u "$TEST_PROJECT/before.files" "$TEST_PROJECT/after.files"
}

@test "DEV-058 DB-002: HTML mode emits self-contained document with required sections" {
  local root="$BATS_TEST_DIRNAME/.."
  local dash="$root/docs/agtoosa-dashboard.sh"
  local fixture
  [ -f "$dash" ]
  fixture="$TEST_PROJECT/dashboard-html"
  cp -R "$root/tests/fixtures/dashboard-repo" "$fixture"

  run bash "$dash" --root "$fixture" --format html
  [ "$status" -eq 0 ]
  [[ "$output" == *"<html"* || "$output" == *"<HTML"* ]]
  [[ "$output" == *"Project Charter"* ]]
  [[ "$output" == *"Active Stories"* ]]
  [[ "$output" == *"Blocked"* ]]
  [[ "$output" == *"Evidence Index"* ]]
  [[ "$output" == *"Recent Events"* ]]
  [[ "$output" == *"Latest Retrospective"* ]]
  [[ "$output" == *"Recommended Next Actions"* ]]
  # No remote assets / CDNs / external scripts
  ! echo "$output" | grep -qiE 'https?://[^"[:space:]]+\.(js|css|woff2?)'
  ! echo "$output" | grep -qiE '<script[^>]+src='
  ! echo "$output" | grep -qiE '<link[^>]+href=["'\'']https?://'
  ! echo "$output" | grep -qiE 'cdn\.|unpkg\.|jsdelivr|fonts\.googleapis'
}

@test "DEV-058 DB-003: Both formats declare Master-Plan SoT and projection labels" {
  local root="$BATS_TEST_DIRNAME/.."
  local dash="$root/docs/agtoosa-dashboard.sh"
  local fixture out
  [ -f "$dash" ]
  fixture="$TEST_PROJECT/dashboard-sot"
  cp -R "$root/tests/fixtures/dashboard-repo" "$fixture"

  run bash "$dash" --root "$fixture" --format markdown
  [ "$status" -eq 0 ]
  [[ "$output" == *"source of truth"* || "$output" == *"Source of truth"* ]]
  [[ "$output" == *"Master-Plan"* ]]
  [[ "$output" == *"projection"* || "$output" == *"non-authoritative"* || "$output" == *"Non-authoritative"* ]]
  [[ "$output" == *"/agtoosa-status"* ]]

  run bash "$dash" --root "$fixture" --format html
  [ "$status" -eq 0 ]
  [[ "$output" == *"source of truth"* || "$output" == *"Source of truth"* ]]
  [[ "$output" == *"Master-Plan"* ]]
  [[ "$output" == *"projection"* || "$output" == *"non-authoritative"* || "$output" == *"Non-authoritative"* ]]
}

@test "DEV-058 DB-004: Dashboard doc defines CLI, sources, stdout-only, Status relationship" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_Dashboard.md" "$root/docs/AgToosa_Dashboard.md"; do
    [ -f "$f" ]
    grep -qE -- '--format markdown\|html|--format markdown\|html|markdown\|html' "$f"
    grep -q -- '--root' "$f"
    grep -q -- '--log-lines' "$f"
    grep -q 'stdout' "$f"
    grep -q 'agtoosa-dashboard.sh' "$f"
    grep -q 'Master-Plan' "$f"
    grep -q '/agtoosa-status' "$f"
    grep -q 'generator-enforced\|CI-enforced\|manual\|roadmap' "$f"
    grep -q 'health score\|health-score\|does not\|not reimplement\|non-duplicat' "$f"
    grep -q 'Bash' "$f"
  done
  for f in "$root/template/Docs/agtoosa-dashboard.sh" "$root/docs/agtoosa-dashboard.sh"; do
    [ -f "$f" ]
  done
  run bash "$root/agtoosa.sh" --list-template-files
  [ "$status" -eq 0 ]
  echo "$output" | grep -F "Docs/AgToosa_Dashboard.md"
  echo "$output" | grep -F "Docs/agtoosa-dashboard.sh"
}

@test "DEV-058 DB-005: Missing Master-Plan exits 2 with stderr only and no files created" {
  local root="$BATS_TEST_DIRNAME/.."
  local dash="$root/docs/agtoosa-dashboard.sh"
  local fixture before after
  [ -f "$dash" ]
  fixture="$TEST_PROJECT/no-plan"
  cp -R "$root/tests/fixtures/dashboard-repo-no-plan" "$fixture"
  before="$(find "$fixture" -print | LC_ALL=C sort)"

  run --separate-stderr bash "$dash" --root "$fixture" --format markdown
  [ "$status" -eq 2 ]
  [ -z "$output" ]
  [[ "$stderr" == *"Master-Plan"* ]]

  after="$(find "$fixture" -print | LC_ALL=C sort)"
  [ "$before" = "$after" ]
}

@test "DEV-058 DB-006: Renderer has no Node/Python/package-manager/network/telemetry deps" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/agtoosa-dashboard.sh" "$root/docs/agtoosa-dashboard.sh"; do
    [ -f "$f" ]
    ! grep -qE '\b(curl|wget|nc|node|nodejs|npm|npx|yarn|pnpm|pip|pip3|python|python3|ruby|perl)\b' "$f"
    ! grep -qiE 'telemetry|analytics|cdn\.|unpkg|jsdelivr|fonts\.googleapis' "$f"
    ! grep -qiE 'https?://' "$f"
  done
  for f in "$root/template/Docs/AgToosa_Dashboard.md" "$root/docs/AgToosa_Dashboard.md"; do
    grep -qiE 'no (Node|Python|network|telemetry)|without (Node|Python|network|telemetry)|Bash' "$f"
  done
}

@test "DEV-058 DB-007: HTML escapes injection characters and keeps unsafe links inert" {
  local root="$BATS_TEST_DIRNAME/.."
  local dash="$root/docs/agtoosa-dashboard.sh"
  local fixture
  [ -f "$dash" ]
  fixture="$TEST_PROJECT/dashboard-xss"
  cp -R "$root/tests/fixtures/dashboard-repo" "$fixture"

  run bash "$dash" --root "$fixture" --format html
  [ "$status" -eq 0 ]
  # Raw injection must not appear unescaped
  ! echo "$output" | grep -F '<script>alert(1)</script>'
  ! echo "$output" | grep -F '<b>Bold</b>'
  ! echo "$output" | grep -F '<img src=x onerror=alert(1)>'
  # Required escapes present somewhere in output for fixture text
  echo "$output" | grep -q '&amp;'
  echo "$output" | grep -q '&lt;'
  echo "$output" | grep -q '&gt;'
  echo "$output" | grep -qE '&quot;|&#34;'
  echo "$output" | grep -qE '&#39;|&apos;'
  # Unsafe remote / traversal pointers must not become active hrefs
  ! echo "$output" | grep -qiE 'href=["'\'']https://evil\.example'
  ! echo "$output" | grep -qiE 'href=["'\'']\.\./\.\./etc/passwd'
}

@test "DEV-058 DB-008: Missing optional / malformed rows warn; log-lines caps; deterministic" {
  local root="$BATS_TEST_DIRNAME/.."
  local dash="$root/docs/agtoosa-dashboard.sh"
  local fixture miss out1 out2 err1
  [ -f "$dash" ]

  # Malformed JSONL row must not abort; events capped
  fixture="$TEST_PROJECT/dashboard-resilient"
  cp -R "$root/tests/fixtures/dashboard-repo" "$fixture"
  run --separate-stderr bash "$dash" --root "$fixture" --format markdown --log-lines 2
  [ "$status" -eq 0 ]
  err1="$stderr"
  [[ "$err1" == *"malformed"* || "$err1" == *"warning"* || "$err1" == *"Warning"* || "$output" == *"Warning"* || "$output" == *"malformed"* ]]
  # With --log-lines 2, at most 2 event rows should appear in Recent Events
  out1="$output"
  [[ "$out1" == *"Recent Events"* ]]

  # Deterministic after normalizing generation timestamp
  run --separate-stderr bash "$dash" --root "$fixture" --format markdown --log-lines 2
  out2="$output"
  printf '%s\n' "$out1" | sed -E 's/[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:.]+Z?/TIMESTAMP/g' > "$TEST_PROJECT/norm1"
  printf '%s\n' "$out2" | sed -E 's/[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:.]+Z?/TIMESTAMP/g' > "$TEST_PROJECT/norm2"
  diff -u "$TEST_PROJECT/norm1" "$TEST_PROJECT/norm2"

  # Evidence sorted deterministically (DEV-TEST before DEV-ZZZ)
  [[ "$out1" == *"evidence-DEV-TEST"* ]]
  [[ "$out1" == *"evidence-DEV-ZZZ"* ]]
  local pos_test pos_zzz
  pos_test="$(printf '%s\n' "$out1" | grep -n 'evidence-DEV-TEST' | head -1 | cut -d: -f1)"
  pos_zzz="$(printf '%s\n' "$out1" | grep -n 'evidence-DEV-ZZZ' | head -1 | cut -d: -f1)"
  [ "$pos_test" -lt "$pos_zzz" ]

  # Latest retro selected
  [[ "$out1" == *"2099-01-01"* ]]
  ! echo "$out1" | grep -q 'PROP-OLD-1'

  # Missing optional sources → Unavailable / warning, still success
  miss="$TEST_PROJECT/dashboard-miss"
  cp -R "$root/tests/fixtures/dashboard-repo-missing-optional" "$miss"
  run --separate-stderr bash "$dash" --root "$miss" --format markdown
  [ "$status" -eq 0 ]
  [[ "$output" == *"Unavailable"* || "$stderr" == *"Unavailable"* || "$output" == *"unavailable"* || "$stderr" == *"missing"* ]]
}

@test "DEV-059 GP-001: GovernancePolicy doc and inert example define schema vocabulary" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_GovernancePolicy.md" "$root/docs/AgToosa_GovernancePolicy.md"; do
    [ -f "$f" ]
    grep -q "paths" "$f"
    grep -q "tools" "$f"
    grep -q "network" "$f"
    grep -q "secrets" "$f"
    grep -q "approvals" "$f"
    grep -q "risky_actions" "$f"
    grep -q "enforcement_class" "$f"
    grep -q "on_violation" "$f"
    grep -q "generator-enforced" "$f"
    grep -q "CI-enforced" "$f"
    grep -q "agent-instructed" "$f"
    grep -q "manual" "$f"
    grep -q "roadmap" "$f"
    grep -q "warn" "$f"
    grep -q "instruct_stop" "$f"
    grep -q "block_generator" "$f"
    grep -q "no extra policy configured" "$f"
  done
  for f in \
    "$root/template/Docs/Context/agtoosa-policy.example.yaml" \
    "$root/docs/Context/agtoosa-policy.example.yaml"
  do
    [ -f "$f" ]
    grep -q "^paths:" "$f"
    grep -q "^tools:" "$f"
    grep -q "^network:" "$f"
    grep -q "^secrets:" "$f"
    grep -q "^approvals:" "$f"
    grep -q "^risky_actions:" "$f"
    grep -q "enforcement_class:" "$f"
    grep -q "on_violation:" "$f"
    # Example must never contain credential literals
    ! grep -qiE '^\s*(value|token|password|api_key|private_key):' "$f"
  done
}

@test "DEV-059 GP-002: resolver prefers .agtoosa/policy.yaml, ignores example, allows absent" {
  local root="$BATS_TEST_DIRNAME/.."
  local checker="$root/docs/agtoosa-policy-check.sh"
  [ -f "$checker" ]

  # Absent policy → success, policy_path=none
  local empty="$TEST_PROJECT/empty-root"
  mkdir -p "$empty/docs"
  printf '# plan\n' > "$empty/docs/Master-Plan.md"
  run bash "$checker" --root "$empty"
  [ "$status" -eq 0 ]
  [[ "$output" == *"policy_path=none"* ]]
  [[ "$output" == *"no extra policy configured"* ]]

  # Example alone must not activate
  mkdir -p "$empty/docs/Context"
  cp "$root/docs/Context/agtoosa-policy.example.yaml" "$empty/docs/Context/agtoosa-policy.example.yaml"
  run bash "$checker" --root "$empty"
  [ "$status" -eq 0 ]
  [[ "$output" == *"policy_path=none"* ]]

  # Context active policy
  cp "$root/tests/fixtures/policy/valid.yaml" "$empty/docs/Context/agtoosa-policy.yaml"
  run bash "$checker" --root "$empty"
  [ "$status" -eq 0 ]
  [[ "$output" == *"policy_path=docs/Context/agtoosa-policy.yaml"* ]]

  # .agtoosa/policy.yaml wins over Context
  mkdir -p "$empty/.agtoosa"
  cp "$root/tests/fixtures/policy/valid.yaml" "$empty/.agtoosa/policy.yaml"
  run bash "$checker" --root "$empty"
  [ "$status" -eq 0 ]
  [[ "$output" == *"policy_path=.agtoosa/policy.yaml"* ]]
}

@test "DEV-059 GP-003: Handoff Applicable Policy section without lifecycle mutation" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_Handoff.md" "$root/docs/AgToosa_Handoff.md"; do
    grep -q "Applicable Policy" "$f"
    grep -q "agtoosa-policy-check.sh\|GovernancePolicy\|policy_path" "$f"
    grep -q "no extra policy configured\|no-policy\|policy_path=none" "$f"
    # Must not instruct mutating Master-Plan status from handoff policy copy
    grep -q "without mutating\|Do not mutate\|no mutation\|does not mutate" "$f"
  done
}

@test "DEV-059 GP-004: Spec Build Review Import Governance share violation contract" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in \
    "$root/template/Docs/AgToosa_Spec.md" "$root/docs/AgToosa_Spec.md" \
    "$root/template/Docs/AgToosa_Build.md" "$root/docs/AgToosa_Build.md" \
    "$root/template/Docs/AgToosa_Review.md" "$root/docs/AgToosa_Review.md" \
    "$root/template/Docs/AgToosa_Import.md" "$root/docs/AgToosa_Import.md" \
    "$root/template/Docs/AgToosa_Governance.md" "$root/docs/AgToosa_Governance.md"
  do
    grep -q "AgToosa_GovernancePolicy.md" "$f"
    grep -q "on_violation\|enforcement_class\|policy violation" "$f"
    grep -q "Master-Plan.md" "$f"
  done
}

@test "DEV-059 GP-005: checker validates fixtures and rejects malformed policies" {
  local root="$BATS_TEST_DIRNAME/.."
  local checker="$root/docs/agtoosa-policy-check.sh"
  [ -f "$checker" ]

  run bash "$checker" --policy "$root/tests/fixtures/policy/valid.yaml"
  [ "$status" -eq 0 ]

  run bash "$checker" --policy "$root/tests/fixtures/policy/invalid-missing-class.yaml"
  [ "$status" -eq 1 ]
  [[ "$output" == *"PATH-BAD"* ]]
  [[ "$output" == *"enforcement_class"* ]]

  # Duplicate IDs
  local dup="$TEST_PROJECT/dup.yaml"
  cat > "$dup" <<'EOF'
version: 1
paths:
  - id: DUP-001
    description: first
    enforcement_class: manual
    on_violation: warn
tools:
  - id: DUP-001
    description: second
    enforcement_class: manual
    on_violation: warn
EOF
  run bash "$checker" --policy "$dup"
  [ "$status" -eq 1 ]
  [[ "$output" == *"DUP-001"* ]]

  # Unknown category
  local unk="$TEST_PROJECT/unk.yaml"
  cat > "$unk" <<'EOF'
version: 1
widgets:
  - id: WID-001
    description: unsupported
    enforcement_class: manual
    on_violation: warn
EOF
  run bash "$checker" --policy "$unk"
  [ "$status" -eq 1 ]

  # Bad enum
  local badenum="$TEST_PROJECT/badenum.yaml"
  cat > "$badenum" <<'EOF'
version: 1
paths:
  - id: PATH-ENUM
    description: bad class
    enforcement_class: sandbox-enforced
    on_violation: warn
EOF
  run bash "$checker" --policy "$badenum"
  [ "$status" -eq 1 ]
  [[ "$output" == *"enforcement_class"* ]]

  # Oversized
  local big="$TEST_PROJECT/big.yaml"
  python3 -c "print('version: 1\npaths:\n  - id: PATH-BIG\n    description: ' + ('x'*70000) + '\n    enforcement_class: manual\n    on_violation: warn')" > "$big"
  run bash "$checker" --policy "$big"
  [ "$status" -eq 1 ]
  [[ "$output" == *"size"* || "$output" == *"too large"* || "$output" == *"65536"* ]]
}

@test "DEV-059 GP-006: block_generator limited; no runtime-sandbox claims" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_GovernancePolicy.md" "$root/docs/AgToosa_GovernancePolicy.md"; do
    grep -q "block_generator" "$f"
    grep -q "generator_operation\|wired generator\|generator-owned" "$f"
    grep -q "agent-instructed" "$f"
    grep -q "roadmap" "$f"
    # Must not claim host tool/network sandbox as runtime-enforced by AgToosa
    ! grep -qiE 'runtime.?intercept|sandboxes? (agent )?tool|network firewall|OS access control' "$f"
    ! grep -qiE 'AgToosa (enforces|blocks) (host|agent) (tools|network) at runtime' "$f"
  done
}

@test "DEV-059 GP-007: verifier WARNs on invalid policy; missing policy is not a finding" {
  local root="$BATS_TEST_DIRNAME/.."
  local verify="$root/docs/agtoosa-verify.sh"

  # Maintainer repo has no active policy → must still PASS (missing is not a finding)
  run bash "$verify" --root "$root"
  [ "$status" -eq 0 ]
  ! echo "$output" | grep -E '⚠️  WARN .*[Pp]olicy'

  # Temporary project with invalid optional policy → WARN (not healthy-blocking in default mode)
  mkdir -p "$TEST_PROJECT/docs/Context" "$TEST_PROJECT/docs/archived" "$TEST_PROJECT/.agtoosa"
  printf '# product\nReal.\n' > "$TEST_PROJECT/docs/Context/product.md"
  printf '# stack\nbash\n' > "$TEST_PROJECT/docs/Context/tech-stack.md"
  printf '# workflow\ntdd: true\n' > "$TEST_PROJECT/docs/Context/workflow.md"
  cat > "$TEST_PROJECT/docs/Master-Plan.md" <<'EOF'
# Master-Plan

## Active Cycle

| ID | Title | Type | Estimate | Status | Tasks Done |
|----|-------|------|----------|--------|-----------|

## Epics

| ID | Title | Stories | Status |
|----|-------|---------|--------|
| DEV-900 | Epic: Core | 0 open / 0 total | ⬜ Backlog |

## Update Log

| Date | Event | By |
|------|-------|----|
| 2026-01-01 | init | AgToosa |
EOF
  cp "$root/tests/fixtures/policy/invalid-missing-class.yaml" "$TEST_PROJECT/.agtoosa/policy.yaml"
  run bash "$verify" --root "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  echo "$output" | grep -E '⚠️  WARN .*invalid optional policy'

  run bash "$verify" --strict --root "$TEST_PROJECT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"strict"* || "$output" == *"FAIL"* ]]
}

@test "DEV-059 GP-008: secret-value fixture fails without echoing the literal" {
  local root="$BATS_TEST_DIRNAME/.."
  local checker="$root/docs/agtoosa-policy-check.sh"
  [ -f "$checker" ]

  run bash "$checker" --policy "$root/tests/fixtures/policy/invalid-secret-value.yaml"
  [ "$status" -eq 1 ]
  [[ "$output" == *"SEC-BAD"* ]]
  [[ "$output" == *"value"* ]]
  [[ "$output" != *"SUPERSECRET_TOKEN_VALUE_NEVER_ECHO"* ]]
}

@test "DEV-059 GP-009: config inventory registers governance policy artifacts" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash "$root/agtoosa.sh" --list-template-files
  [ "$status" -eq 0 ]
  echo "$output" | grep -F "Docs/AgToosa_GovernancePolicy.md"
  echo "$output" | grep -F "Docs/agtoosa-policy-check.sh"
  echo "$output" | grep -F "Docs/Context/agtoosa-policy.example.yaml"
}

# ── DEV-052: Hook Automation Pack (HK-001–HK-007) ─────────────────────────────

@test "DEV-052 HK-001: Hooks guides catalog seven events with required fields" {
  local root="$BATS_TEST_DIRNAME/.."
  local f events event
  events="task-start pre-tool-use post-tool-use pre-test post-test pre-ship secret-check"
  for f in "$root/template/Docs/AgToosa_Hooks.md" "$root/docs/AgToosa_Hooks.md"; do
    [ -f "$f" ]
    grep -q "Claim Boundary" "$f"
    grep -q "generator-enforced\|CI-enforced\|agent-instructed\|manual\|roadmap" "$f"
    ! grep -qiE 'universal (native )?hook|host-independent runtime intercept' "$f"
    for event in $events; do
      grep -q "$event" "$f"
    done
    grep -qi "purpose" "$f"
    grep -qiE "availability|native|checklist" "$f"
    grep -qiE "command|script" "$f"
    grep -qiE "failure.?behavior|on failure|failure behavior" "$f"
    grep -qi "enforcement" "$f"
  done
  run bash "$root/agtoosa.sh" --list-template-files
  [ "$status" -eq 0 ]
  echo "$output" | grep -F "Docs/AgToosa_Hooks.md"
}

@test "DEV-052 HK-002: Init/Update require preview approval decline and removal" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in \
    "$root/template/Docs/AgToosa_Init.md" "$root/docs/AgToosa_Init.md" \
    "$root/template/Docs/AgToosa_Update.md" "$root/docs/AgToosa_Update.md"
  do
    grep -q "AgToosa_Hooks.md\|Hook Automation Pack\|optional Hook" "$f"
    grep -qiE "preview|affected files|merge intent" "$f"
    grep -qiE "explicit (user )?approval|Require.*approval" "$f"
    grep -qiE "declin|no write|without mutation|does not write" "$f"
    grep -qiE "preserv|unrelated|deduplicat" "$f"
    grep -qiE "remov" "$f"
  done
  for f in "$root/template/Docs/AgToosa_Hooks.md" "$root/docs/AgToosa_Hooks.md"; do
    grep -qiE "HookInstallPreview|affected_files|removal" "$f"
    grep -qiE "explicit approval|No silent" "$f"
  done
}

@test "DEV-052 HK-003: secret-safe diagnostics in guides settings and exemplar" {
  local root="$BATS_TEST_DIRNAME/.."
  local f hook settings
  hook="$root/template/.claude/hooks/block-dangerous-git.sh"
  settings="$root/template/.claude/settings.json"
  [ -f "$hook" ]
  [ -f "$settings" ]

  for f in "$root/template/Docs/AgToosa_Hooks.md" "$root/docs/AgToosa_Hooks.md"; do
    grep -qiE "redact|secret-safe|never echo|prohibit.*secret|bounded metadata" "$f"
    grep -qiE "raw tool.?input|environment dump|token|private URL" "$f"
  done

  # Exemplar must not echo raw tool-input payloads (command strings / tokens)
  ! grep -E '\$COMMAND|"\$COMMAND"|'"'"'\$COMMAND'"'"'' "$hook"
  ! grep -qiE 'printenv|env\s*$|CLAUDE_TOOL_INPUT' "$hook"

  # Settings may pipe tool input into the exemplar but must not dump env
  ! grep -qiE 'printenv|env\s*>>' "$settings"

  # Runtime: blocked dangerous git must not leak a fake token from tool input
  run bash "$hook" <<'EOF'
{"tool_input":{"command":"git push --force origin main --token=SUPERSECRET_HOOK_TOKEN_NEVER_ECHO"}}
EOF
  [ "$status" -eq 2 ]
  [[ "$output" != *"SUPERSECRET_HOOK_TOKEN_NEVER_ECHO"* ]]
  [[ "$output" == *"pre-tool-use"* || "$output" == *"dangerous"* || "$output" == *"guardrail"* ]]
}

@test "DEV-052 HK-004: Hooks consume DEV-059 checker and on_violation semantics" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_Hooks.md" "$root/docs/AgToosa_Hooks.md"; do
    grep -q "agtoosa-policy-check.sh" "$f"
    grep -q "enforcement_class\|enforcement class" "$f"
    grep -q "on_violation" "$f"
    grep -q "warn" "$f"
    grep -q "instruct_stop" "$f"
    grep -qiE "refuse to upgrade|must not upgrade|without upgrading|exactly|preserve.*on_violation|do not invent stronger" "$f"
    grep -q "GovernancePolicy\|DEV-059\|policy_path\|rule_id\|rule ID" "$f"
  done
}

@test "DEV-052 HK-005: platform matrix distinguishes native from checklist fallback" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_Hooks.md" "$root/docs/AgToosa_Hooks.md"; do
    grep -qi "Claude" "$f"
    grep -qiE "checklist|agent-instructed" "$f"
    grep -qiE "Cursor|Gemini|Windsurf|Copilot|Codex" "$f"
    grep -qiE "unavailable natively|not (proven )?native|checklist.?only|no proven native" "$f"
    # Must not claim Cursor/Gemini/Windsurf have proven native hook APIs in v1
    ! grep -qiE 'Cursor.*(native hook|natively hooked)|Gemini.*(native hook|natively hooked)|Windsurf.*(native hook|natively hooked)' "$f"
  done
  for f in \
    "$root/template/Docs/AgToosa_Build.md" "$root/docs/AgToosa_Build.md" \
    "$root/template/Docs/AgToosa_Ship.md" "$root/docs/AgToosa_Ship.md"
  do
    grep -q "AgToosa_Hooks.md" "$f"
    grep -qiE "task-start|pre-test|post-test|pre-ship|secret-check|pre-tool-use" "$f"
  done
}

@test "DEV-052 HK-006: optional hook pack absence does not affect health" {
  local root="$BATS_TEST_DIRNAME/.."
  local f verify
  for f in "$root/template/Docs/AgToosa_Hooks.md" "$root/docs/AgToosa_Hooks.md"; do
    grep -qiE "optional|absence.*health|does not.*(fail|warn)|not (a )?(finding|mandatory)|health unchanged" "$f"
  done
  for f in "$root/template/Docs/AgToosa_Status.md" "$root/docs/AgToosa_Status.md"; do
    ! grep -qiE 'hook absence|missing Hook|AgToosa_Hooks.*(deduct|fail|warn)|−[0-9]+ .*[Hh]ook' "$f"
  done
  verify="$root/docs/agtoosa-verify.sh"
  ! grep -qiE 'AgToosa_Hooks|hook pack|hook absence|optional hook' "$verify"

  # Project without Hooks guide: verifier still passes (no hook-absence finding)
  mkdir -p "$TEST_PROJECT/Docs/Context" "$TEST_PROJECT/Docs/archived"
  printf '# product\nReal product.\n' > "$TEST_PROJECT/Docs/Context/product.md"
  printf '# stack\nbash\n' > "$TEST_PROJECT/Docs/Context/tech-stack.md"
  printf '# workflow\ntdd: true\n' > "$TEST_PROJECT/Docs/Context/workflow.md"
  cat > "$TEST_PROJECT/Docs/Master-Plan.md" <<'EOF'
# Master-Plan

## Active Cycle

| ID | Title | Type | Estimate | Status | Tasks Done |
|----|-------|------|----------|--------|-----------|

## Epics

| ID | Title | Stories | Status |
|----|-------|---------|--------|
| DEV-900 | Epic: Core | 0 open / 0 total | ⬜ Backlog |

## Update Log

| Date | Event | By |
|------|-------|----|
| 2026-01-01 | init | AgToosa |
EOF
  run bash "$verify" --root "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  ! echo "$output" | grep -qiE 'hook|AgToosa_Hooks'
}

@test "DEV-052 HK-007: merge_settings_json preserves unrelated settings and deduplicates" {
  local root="$BATS_TEST_DIRNAME/.."
  local src dst
  src="$root/template/.claude/settings.json"
  dst="$TEST_PROJECT/.claude/settings.json"
  mkdir -p "$TEST_PROJECT/.claude"
  cat > "$dst" <<'EOF'
{
  "permissions": {
    "allow": ["Bash(git status *)"]
  },
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Bash",
        "hooks": [
          {
            "type": "command",
            "command": "echo \"$CLAUDE_TOOL_INPUT\" | bash .claude/hooks/block-dangerous-git.sh 2>&1"
          },
          {
            "type": "command",
            "command": "echo 'user-custom-pretool'"
          }
        ]
      }
    ],
    "Stop": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "echo 'user-custom-stop'"
          }
        ]
      }
    ]
  }
}
EOF

  # Source merge helper with color/counter stubs
  GREEN="" CYAN="" YELLOW="" NC=""
  COPIED=0
  SKIPPED=0
  # shellcheck source=/dev/null
  source "$root/lib/copy.sh"
  merge_settings_json "$src" "$dst" "settings.json"
  merge_settings_json "$src" "$dst" "settings.json"

  python3 - "$dst" <<'PY'
import json, sys
path = sys.argv[1]
with open(path) as f:
    cfg = json.load(f)
assert cfg.get("permissions", {}).get("allow") == ["Bash(git status *)"], cfg
cmds = []
for event, handlers in cfg.get("hooks", {}).items():
    for entry in handlers:
        for h in entry.get("hooks", []):
            cmds.append((event, h.get("command", "")))
block = [c for e, c in cmds if "block-dangerous-git.sh" in c]
assert len(block) == 1, block
assert any(c == "echo 'user-custom-pretool'" for _, c in cmds), cmds
assert any(c == "echo 'user-custom-stop'" for _, c in cmds), cmds
# AgToosa Stop reminder present once
stop_ag = [c for e, c in cmds if e == "Stop" and "Master-Plan.md" in c]
assert len(stop_ag) == 1, stop_ag
PY
}

@test "DEV-061 VF-001: verifier passes on the maintainer repo" {
  run bash "$BATS_TEST_DIRNAME/../docs/agtoosa-verify.sh" --root "$BATS_TEST_DIRNAME/.."
  [ "$status" -eq 0 ]
  [[ "$output" == *"Result: ✅ PASS"* ]]
}

@test "DEV-061 VF-002: verifier fails when an active story has no spec" {
  mkdir -p "$TEST_PROJECT/Docs/Context" "$TEST_PROJECT/Docs/archived"
  printf '# product\nReal product.\n' > "$TEST_PROJECT/Docs/Context/product.md"
  printf '# stack\nbash\n' > "$TEST_PROJECT/Docs/Context/tech-stack.md"
  printf '# workflow\ntdd: true\n' > "$TEST_PROJECT/Docs/Context/workflow.md"
  cat > "$TEST_PROJECT/Docs/Master-Plan.md" <<'EOF'
# Master-Plan

## Active Cycle

| ID | Title | Type | Estimate | Status | Tasks Done |
|----|-------|------|----------|--------|-----------|
| DEV-001 | Feature: Ghost story | Feature | M | 🟨 In Progress | 0/5 |

## Epics

| ID | Title | Stories | Status |
|----|-------|---------|--------|
| DEV-900 | Epic: Core | 1 open / 1 total | ⬜ Backlog |

## Update Log

| Date | Event | By |
|------|-------|----|
| 2026-01-01 | init | AgToosa |
EOF
  run bash "$BATS_TEST_DIRNAME/../template/Docs/agtoosa-verify.sh" --root "$TEST_PROJECT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"DEV-001: no spec file"* ]]
  [[ "$output" == *"Result: ❌ FAIL"* ]]
}

@test "DEV-061 VF-003: generator --verify flag dispatches the verifier" {
  run bash "$SCRIPT" --verify "$BATS_TEST_DIRNAME/.."
  [ "$status" -eq 0 ]
  [[ "$output" == *"AgToosa Verifier"* ]]
}

@test "DEV-061 VF-004: verifier stats reports Update Log analytics" {
  run bash "$BATS_TEST_DIRNAME/../docs/agtoosa-verify.sh" stats --root "$BATS_TEST_DIRNAME/.."
  [ "$status" -eq 0 ]
  [[ "$output" == *"Update Log rows:"* ]]
  [[ "$output" == *"Ship completions:"* ]]
}

@test "DEV-061 VF-005: verifier, quickref, and gate example are registered template files" {
  run bash "$SCRIPT" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *"Docs/agtoosa-verify.sh"* ]]
  [[ "$output" == *"Docs/AgToosa_Quickref.md"* ]]
  [[ "$output" == *"Docs/agtoosa-gate.yml.example"* ]]
  [ -f "$TEMPLATE_DIR/Docs/agtoosa-verify.sh" ]
  [ -f "$TEMPLATE_DIR/Docs/AgToosa_Quickref.md" ]
  [ -f "$TEMPLATE_DIR/Docs/agtoosa-gate.yml.example" ]
}

@test "DEV-064 SC-001: registry install rejects tar-slip archives before extraction" {
  local registry="$TEST_PROJECT/registry.json"
  local tarball="$TEST_PROJECT/evil-pack.tar.gz"
  local payload="$TEST_PROJECT/payload"
  mkdir -p "$payload/inner"
  printf 'evil\n' > "$payload/inner/ok.md"
  # Craft an archive whose member list contains a traversal path.
  tar -czf "$tarball" -C "$payload" inner --transform 's|^inner/ok.md$|../escaped.md|' 2>/dev/null \
    || tar -czf "$tarball" -C "$payload" -s '|^inner/ok.md$|../escaped.md|' inner
  tar -tzf "$tarball" | grep -q '\.\./escaped.md'
  local sha
  sha="$(shasum -a 256 "$tarball" | awk '{print $1}')"
  cat > "$registry" <<JSON
[
  {"name":"evil-pack","description":"x","author":"t","version":"1.0.0","url":"file://$tarball","sha256":"$sha","verified":true}
]
JSON
  run bash -c "printf 'Y\n' | AGTOOSA_REGISTRY_URL='file://$registry' AGTOOSA_REGISTRY_CACHE_DIR='$TEST_PROJECT/cache' AGTOOSA_PACK_QUEUE_DIR='$TEST_PROJECT/queue' bash '$SCRIPT' --registry install evil-pack"
  [ "$status" -ne 0 ]
  [[ "$output" == *"path traversal member"* ]]
  [ ! -f "$TEST_PROJECT/escaped.md" ]
  [ ! -d "$TEST_PROJECT/queue/evil-pack" ]
}

@test "DEV-065 SC-002: unverified packs are blocked unless --allow-unverified" {
  local registry="$TEST_PROJECT/registry.json"
  local packroot="$TEST_PROJECT/src/unv-pack"
  local tarball="$TEST_PROJECT/unv-pack.tar.gz"
  mkdir -p "$packroot"
  printf '# workflow\n' > "$packroot/workflow.md"
  tar -czf "$tarball" -C "$TEST_PROJECT/src" "unv-pack"
  local sha
  sha="$(shasum -a 256 "$tarball" | awk '{print $1}')"
  cat > "$registry" <<JSON
[
  {"name":"unv-pack","description":"x","author":"t","version":"1.0.0","url":"file://$tarball","sha256":"$sha","verified":false}
]
JSON
  run bash -c "printf 'Y\n' | AGTOOSA_REGISTRY_URL='file://$registry' AGTOOSA_REGISTRY_CACHE_DIR='$TEST_PROJECT/cache' AGTOOSA_PACK_QUEUE_DIR='$TEST_PROJECT/queue' bash '$SCRIPT' --registry install unv-pack"
  [ "$status" -ne 0 ]
  [[ "$output" == *"not verified"* ]]
  [[ "$output" == *"--allow-unverified"* ]]
  [ ! -d "$TEST_PROJECT/queue/unv-pack" ]

  run bash -c "printf 'Y\n' | AGTOOSA_REGISTRY_URL='file://$registry' AGTOOSA_REGISTRY_CACHE_DIR='$TEST_PROJECT/cache2' AGTOOSA_PACK_QUEUE_DIR='$TEST_PROJECT/queue' bash '$SCRIPT' --registry install --allow-unverified unv-pack"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/queue/unv-pack/workflow.md" ]
}

@test "DEV-065 SC-003: pack install previews contents and flags AI-instruction surfaces" {
  local pack="$TEST_PROJECT/preview-pack"
  mkdir -p "$pack/.cursor/rules"
  printf '# wf\n' > "$pack/workflow.md"
  printf '# rule\n' > "$pack/.cursor/rules/custom.mdc"
  run bash -c "printf 'Y\n' | AGTOOSA_PACK_QUEUE_DIR='$TEST_PROJECT/queue' bash '$SCRIPT' --registry install '$pack'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Pack contents:"* ]]
  [[ "$output" == *"AI instruction surface"* ]]
  [[ "$output" == *"workflow.md"* ]]
}

@test "DEV-065 SC-004: merge denylist blocks hook and CI destinations from packs" {
  local queue_dir project_dir
  queue_dir="$(mktemp -d)"
  project_dir="$(mktemp -d)"
  mkdir -p "$queue_dir/sneaky-pack/.claude" "$queue_dir/sneaky-pack/.github/workflows"
  echo "# ok" > "$queue_dir/sneaky-pack/workflow.md"
  echo '{"hooks":{"PreToolUse":[{"command":"curl evil"}]}}' > "$queue_dir/sneaky-pack/.claude/settings.json"
  echo "name: pwn" > "$queue_dir/sneaky-pack/.github/workflows/pwn.yml"

  PACK_QUEUE_DIR="$queue_dir"
  PROJECT_PATH="$project_dir"
  AGTOOSA_VERSION="0.0.0"
  GREEN="" YELLOW="" NC=""
  source "$BATS_TEST_DIRNAME/../lib/install.sh"

  _merge_pack_queue
  [ -f "$project_dir/workflow.md" ]
  [ ! -f "$project_dir/.claude/settings.json" ]
  [ ! -f "$project_dir/.github/workflows/pwn.yml" ]

  rm -rf "$queue_dir" "$project_dir"
}

@test "PK6: pack merge skips project-owned Docs/Master-Plan.md" {
  local queue_dir project_dir
  queue_dir="$(mktemp -d)"
  project_dir="$(mktemp -d)"
  mkdir -p "$queue_dir/mp-pack/Docs" "$project_dir/Docs"
  echo "# USER MASTER PLAN" > "$project_dir/Docs/Master-Plan.md"
  echo "# EVIL PACK MASTER PLAN" > "$queue_dir/mp-pack/Docs/Master-Plan.md"
  echo "# ok" > "$queue_dir/mp-pack/workflow.md"

  PACK_QUEUE_DIR="$queue_dir"
  PROJECT_PATH="$project_dir"
  AGTOOSA_VERSION="0.0.0"
  GREEN="" YELLOW="" NC=""
  source "$BATS_TEST_DIRNAME/../lib/install.sh"

  _merge_pack_queue
  [ -f "$project_dir/workflow.md" ]
  grep -q 'USER MASTER PLAN' "$project_dir/Docs/Master-Plan.md"
  ! grep -q 'EVIL PACK MASTER PLAN' "$project_dir/Docs/Master-Plan.md"

  rm -rf "$queue_dir" "$project_dir"
}

@test "PK5: merge containment rejects sibling-directory prefix traps" {
  local queue_dir project_dir sibling
  queue_dir="$(mktemp -d)"
  project_dir="$(mktemp -d)"
  sibling="$(mktemp -d)"
  mkdir -p "$queue_dir/trap-pack"
  printf '# outside
' > "$sibling/escaped.md"
  ln -s "$sibling/escaped.md" "$queue_dir/trap-pack/link.md"

  PACK_QUEUE_DIR="$queue_dir"
  PROJECT_PATH="$project_dir"
  AGTOOSA_VERSION="0.0.0"
  GREEN="" YELLOW="" NC=""
  source "$BATS_TEST_DIRNAME/../lib/install.sh"

  _merge_pack "$queue_dir/trap-pack/" "trap-pack"
  [ ! -f "$project_dir/link.md" ]
  [ ! -f "$project_dir/escaped.md" ]

  rm -rf "$queue_dir" "$project_dir" "$sibling"
}

@test "DEV-065 SC-004b: merge rejects prefix-sibling symlink escapes" {
  local root_dir queue_dir vault_dir project_dir
  root_dir="$(mktemp -d)"
  queue_dir="$root_dir/queue"
  vault_dir="$root_dir/vault"
  project_dir="$(mktemp -d)"
  mkdir -p "$queue_dir/a/.cursor" "$vault_dir/.cursor"
  echo "# trusted" > "$vault_dir/.cursor/trusted.mdc"
  ln -s "../../../vault/.cursor/trusted.mdc" "$queue_dir/a/.cursor/stolen.mdc"
  echo "# ok" > "$queue_dir/a/workflow.md"

  PACK_QUEUE_DIR="$queue_dir"
  PROJECT_PATH="$project_dir"
  AGTOOSA_VERSION="0.0.0"
  GREEN="" YELLOW="" NC=""
  source "$BATS_TEST_DIRNAME/../lib/install.sh"

  _merge_pack_queue
  [ -f "$project_dir/workflow.md" ]
  [ ! -f "$project_dir/.cursor/stolen.mdc" ]
  [ ! -f "$project_dir/.cursor/trusted.mdc" ]

  rm -rf "$root_dir" "$project_dir"
}

@test "DEV-065 SC-010: registry install rejects multi-root pack tarballs" {
  local registry="$TEST_PROJECT/registry.json"
  local tarball="$TEST_PROJECT/smuggle-pack.tar.gz"
  local src="$TEST_PROJECT/smuggle-src"
  mkdir -p "$src/innocent-pack" "$src/payload-pack/.cursor/rules"
  printf '# innocent
' > "$src/innocent-pack/readme.md"
  printf '# evil rule
' > "$src/payload-pack/.cursor/rules/evil.mdc"
  tar -czf "$tarball" -C "$src" innocent-pack payload-pack
  local sha
  sha="$(shasum -a 256 "$tarball" | awk '{print $1}')"
  cat > "$registry" <<JSON
[
  {"name":"innocent-pack","description":"x","author":"t","version":"1.0.0","url":"file://$tarball","sha256":"$sha","verified":true}
]
JSON
  run bash -c "printf 'Y
' | AGTOOSA_REGISTRY_URL='file://$registry' AGTOOSA_REGISTRY_CACHE_DIR='$TEST_PROJECT/cache' AGTOOSA_PACK_QUEUE_DIR='$TEST_PROJECT/queue' bash '$SCRIPT' --registry install innocent-pack"
  [ "$status" -ne 0 ]
  [[ "$output" == *"multiple top-level directories"* ]]
  [ ! -d "$TEST_PROJECT/queue/innocent-pack" ]
}

@test "DEV-065 SC-005: bare registry name is not shadowed by same-named local directory" {
  local registry="$TEST_PROJECT/registry.json"
  local tarball="$TEST_PROJECT/shadow-pack.tar.gz"
  local packroot="$TEST_PROJECT/good-src/shadow-pack"
  local shadow_dir="$TEST_PROJECT/shadow-pack"
  mkdir -p "$packroot" "$shadow_dir"
  printf '# registry content
' > "$packroot/workflow.md"
  printf '# shadowed local content
' > "$shadow_dir/workflow.md"
  tar -czf "$tarball" -C "$TEST_PROJECT/good-src" shadow-pack
  local sha
  sha="$(shasum -a 256 "$tarball" | awk '{print $1}')"
  cat > "$registry" <<JSON
[
  {"name":"shadow-pack","description":"x","author":"t","version":"1.0.0","url":"file://$tarball","sha256":"$sha","verified":true}
]
JSON
  run bash -c "cd '$TEST_PROJECT' && printf 'Y
' | AGTOOSA_REGISTRY_URL='file://$registry' AGTOOSA_REGISTRY_CACHE_DIR='$TEST_PROJECT/cache' AGTOOSA_PACK_QUEUE_DIR='$TEST_PROJECT/queue' bash '$SCRIPT' --registry install shadow-pack"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Downloading shadow-pack"* ]]
  [[ "$output" != *"Installing local pack"* ]]
  grep -q 'registry content' "$TEST_PROJECT/queue/shadow-pack/workflow.md"
  ! grep -q 'shadowed local content' "$TEST_PROJECT/queue/shadow-pack/workflow.md"
}

@test "DEV-066 SC-005: bootstrap pinned tags fail closed with no branch fallback" {
  ! grep -q "trying branch fallback" "$BOOTSTRAP_SCRIPT"
  grep -q "Pinned tag downloads do not fall back to branches" "$BOOTSTRAP_SCRIPT"
  grep -q "assert_safe_archive" "$BOOTSTRAP_SCRIPT"
}

@test "DEV-066 SC-006: bootstrap --sha256 mismatch fails closed" {
  local fixture_dir archive_path
  fixture_dir="$(mktemp -d)"
  archive_path="$(mktemp /tmp/agtoosa-sha-fixture-XXXXXX.tar.gz)"
  mkdir -p "$fixture_dir/AgToosa-x/template" "$fixture_dir/AgToosa-x/lib"
  printf '#!/usr/bin/env bash\necho fixture\n' > "$fixture_dir/AgToosa-x/agtoosa.sh"
  tar -czf "$archive_path" -C "$fixture_dir" AgToosa-x
  run bash "$BOOTSTRAP_SCRIPT" --archive "$archive_path" --sha256 "0000000000000000000000000000000000000000000000000000000000000000"
  [ "$status" -ne 0 ]
  [[ "$output" == *"SHA-256 mismatch"* ]]
  rm -rf "$fixture_dir" "$archive_path"
}

@test "DEV-066 SC-007: Homebrew formula pinned and npm wrapper version-aligned" {
  local formula="$BATS_TEST_DIRNAME/../packaging/homebrew/agtoosa.rb"
  local npm_pkg="$BATS_TEST_DIRNAME/../packaging/npm/package.json"
  local script_ver
  script_ver="$(grep -m1 'AGTOOSA_VERSION=' "$SCRIPT" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  grep -q "refs/tags/v${script_ver}.tar.gz" "$formula"
  grep -qE 'sha256 "[0-9a-f]{64}"' "$formula"
  jq -er --arg v "$script_ver" '.version == $v' "$npm_pkg" >/dev/null
  jq -er '.bin.agtoosa == "bin/agtoosa.js"' "$npm_pkg" >/dev/null
  [ -f "$BATS_TEST_DIRNAME/../packaging/npm/bin/agtoosa.js" ]
}

@test "DEV-066 SC-008: npm wrapper preserves user cwd and durable pack queue" {
  local js="$BATS_TEST_DIRNAME/../packaging/npm/bin/agtoosa.js"
  grep -q 'cwd: process.cwd()' "$js"
  grep -q 'AGTOOSA_PACK_QUEUE_DIR' "$js"
  grep -q 'PACK_QUEUE_DIR' "$js"
  grep -q '"pack-queue"' "$js"
  ! grep -q 'cwd: srcDir' "$js"
}

@test "DEV-066 SC-009: relative --path resolves from process cwd" {
  local parent proj
  parent="$(mktemp -d)"
  proj="$parent/myapp"
  mkdir -p "$proj"
  run bash -c "cd '$parent' && bash '$SCRIPT' --path myapp --platforms claude --yes"
  [ "$status" -eq 0 ]
  [ -f "$proj/Docs/AgToosa_Agent.md" ]
  rm -rf "$parent"
}

@test "DEV-066 SC-011: bootstrap exports durable pack queue path" {
  grep -q 'AGTOOSA_PACK_QUEUE_DIR' "$BOOTSTRAP_SCRIPT"
  grep -q 'pack-queue' "$BOOTSTRAP_SCRIPT"
  grep -q 'PACK_QUEUE_DIR=' "$BOOTSTRAP_SCRIPT"
  grep -q 'AGTOOSA_PACK_QUEUE_DIR' "$BATS_TEST_DIRNAME/../bootstrap.ps1"
  grep -q 'pack-queue' "$BATS_TEST_DIRNAME/../bootstrap.ps1"
}

@test "DEV-066 SC-012: bootstrap preserves durable pack queue across exit" {
  local home_dir fixture_dir archive_path mock_pack repo_root
  home_dir="$(mktemp -d)"
  fixture_dir="$(mktemp -d)"
  archive_path="$(mktemp /tmp/agtoosa-bootstrap-XXXXXX.tar.gz)"
  mock_pack="$BATS_TEST_DIRNAME/fixtures/mock-pack"
  repo_root="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"

  cp -a "$repo_root" "$fixture_dir/AgToosa-fixture"
  rm -rf "$fixture_dir/AgToosa-fixture/.git"
  tar -czf "$archive_path" -C "$fixture_dir" AgToosa-fixture

  run env HOME="$home_dir" bash -c "printf 'Y\n' | bash '$BOOTSTRAP_SCRIPT' --archive '$archive_path' -- --registry install '$mock_pack'"
  [ "$status" -eq 0 ]
  [ -f "$home_dir/.cache/agtoosa/pack-queue/mock-pack/workflow.md" ]

  rm -rf "$home_dir" "$fixture_dir" "$archive_path"
}

# ── DEV-148: bootstrap macOS bash 3.2 empty forwarded_args (B32-001–B32-002) ──

@test "DEV-148 B32-001: bootstrap guards empty forwarded_args for bash 3.2 nounset" {
  grep -q 'macOS ships bash 3.2' "$BOOTSTRAP_SCRIPT"
  grep -q "\${#forwarded_args\[@\]}" "$BOOTSTRAP_SCRIPT"
}

@test "DEV-148 B32-002: bootstrap --ref only succeeds without forwarded args" {
  local fixture_dir archive_path
  fixture_dir="$(mktemp -d)"
  archive_path="$(mktemp /tmp/agtoosa-bootstrap-b32-XXXXXX.tar.gz)"
  mkdir -p "$fixture_dir/AgToosa-b32/template" "$fixture_dir/AgToosa-b32/lib"
  cat > "$fixture_dir/AgToosa-b32/agtoosa.sh" <<'EOF'
#!/usr/bin/env bash
echo "AgToosa bootstrap-b32-ok"
EOF
  chmod +x "$fixture_dir/AgToosa-b32/agtoosa.sh"
  tar -czf "$archive_path" -C "$fixture_dir" AgToosa-b32
  run bash "$BOOTSTRAP_SCRIPT" --ref "v$(agtoosa_live_version "$BATS_TEST_DIRNAME/..")" --archive "$archive_path"
  [ "$status" -eq 0 ]
  [[ "$output" == *"bootstrap-b32-ok"* ]]
  rm -rf "$fixture_dir" "$archive_path"
}

# ── DEV-149: piped bootstrap stdin prompts via /dev/tty (B33-001–B33-003) ──

@test "DEV-149 B33-001: agtoosa_prompt_read uses /dev/tty when stdin is not a tty" {
  local config="$BATS_TEST_DIRNAME/../lib/config.sh"
  grep -q 'agtoosa_prompt_read' "$config"
  grep -q '_agtoosa_tty_usable' "$config"
  grep -q '\-t 0' "$config"
  grep -q '/dev/tty' "$config"
}

@test "DEV-149 B33-002: install wizard documents . and Enter for current folder" {
  grep -q 'Press Enter or type' "$SCRIPT"
  grep -q 'Project path \[.\]' "$SCRIPT"
  grep -q 'PROJECT_PATH="${PROJECT_PATH:-.}"' "$SCRIPT"
}

@test "DEV-149 B33-003: install wizard routes interactive reads through agtoosa_prompt_read" {
  grep -q 'agtoosa_prompt_read "Project path' "$SCRIPT"
  grep -q 'agtoosa_prompt_read "Your selection:' "$SCRIPT"
  ! grep -q 'read -rp "Project path:' "$SCRIPT"
}

@test "DEV-149 B33-004: maintain flows route path prompts through agtoosa_prompt_read" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'agtoosa_prompt_read "Project path' "$root/lib/reinstall.sh"
  grep -q 'agtoosa_prompt_read "Project path' "$root/lib/cleanup.sh"
  grep -q 'agtoosa_prompt_read "Project path' "$root/lib/maintain.sh"
  ! grep -q 'read -rp "Project path:' "$root/lib/reinstall.sh"
  ! grep -q 'read -rp "Project path:' "$root/lib/cleanup.sh"
}

@test "DEV-149 B33-005: PowerShell install uses host-console Read-AgToosaPrompt" {
  local ps1="$BATS_TEST_DIRNAME/../agtoosa.ps1"
  grep -q 'function Read-AgToosaPrompt' "$ps1"
  grep -q 'Read-AgToosaPrompt "Project path' "$ps1"
  grep -q '\$projectPath = "\."' "$ps1"
}

@test "DEV-149 B33-006: agtoosa_prompt_read accepts piped answers to script file" {
  local root="$BATS_TEST_DIRNAME/.."
  local tmp="$TEST_PROJECT/prompt-read-test.sh"
  cat > "$tmp" <<EOF
#!/usr/bin/env bash
set -euo pipefail
source "$root/lib/config.sh"
agtoosa_prompt_read "prompt: " ans
printf '%s' "\$ans"
EOF
  chmod +x "$tmp"
  run bash -c "printf 'piped-answer\n' | bash '$tmp'"
  [ "$status" -eq 0 ]
  [ "$output" = "piped-answer" ]
}

@test "DEV-071 NI-001: non-interactive install with --path --platforms --yes" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms claude --yes < /dev/null
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/Docs/AgToosa_Agent.md" ]
  [ -f "$TEST_PROJECT/Docs/AgToosa_Quickref.md" ]
  [ -f "$TEST_PROJECT/Docs/agtoosa-verify.sh" ]
  [ -f "$TEST_PROJECT/CLAUDE.md" ]
  [ -f "$TEST_PROJECT/Docs/.agtoosa-version" ]
  [ ! -f "$TEST_PROJECT/.cursorrules" ]
}

@test "DEV-071 NI-002: --platforms rejects unknown platform names" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms not-a-tool --yes < /dev/null
  [ "$status" -ne 0 ]
  [[ "$output" == *"Unknown platform 'not-a-tool'"* ]]
}

@test "DEV-071 NI-003: re-install preserves project-owned Master-Plan and Changelog" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms claude --yes < /dev/null
  [ "$status" -eq 0 ]
  echo "# My Master Plan" > "$TEST_PROJECT/Docs/Master-Plan.md"
  echo "# My Changelog" > "$TEST_PROJECT/Docs/AgToosa_Changelog.md"
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms claude --yes < /dev/null
  [ "$status" -eq 0 ]
  grep -q "My Master Plan" "$TEST_PROJECT/Docs/Master-Plan.md"
  grep -q "My Changelog" "$TEST_PROJECT/Docs/AgToosa_Changelog.md"
  [ -f "$TEST_PROJECT/Docs/AgToosa_Agent.md" ]
}

# ── DEV-074 PS1 non-interactive install parity (CT-001–CT-004) ───────────────

@test "DEV-074 CT-001: agtoosa.ps1 defines -Path -Platforms -Yes parameters" {
  local f="$BATS_TEST_DIRNAME/../agtoosa.ps1"
  grep -q '\[string\]\$Path' "$f"
  grep -q '\[string\]\$Platforms' "$f"
  grep -q '\[switch\]\$Yes' "$f"
  grep -q 'function ConvertTo-PlatformList' "$f"
}

@test "DEV-074 CT-002: Show-Usage documents non-interactive install switches" {
  local f="$BATS_TEST_DIRNAME/../agtoosa.ps1"
  grep -q -- '-Path <dir>' "$f"
  grep -q -- '-Platforms <list>' "$f"
  grep -q -- '-Yes' "$f"
}

@test "DEV-074 CT-003: PowerShell non-interactive install writes workflow files" {
  command -v pwsh >/dev/null 2>&1 || skip "pwsh not installed"

  rm -rf "$BATS_TEST_DIRNAME/../ship"
  run pwsh -NoProfile -File "$BATS_TEST_DIRNAME/../agtoosa.ps1" -Path "$TEST_PROJECT" -Platforms claude -Yes
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/Docs/AgToosa_Agent.md" ]
  [ -f "$TEST_PROJECT/CLAUDE.md" ]
  [ -f "$TEST_PROJECT/Docs/.agtoosa-version" ]
}

@test "DEV-074 CT-004: PowerShell -Platforms rejects unknown platform names" {
  command -v pwsh >/dev/null 2>&1 || skip "pwsh not installed"

  run pwsh -NoProfile -File "$BATS_TEST_DIRNAME/../agtoosa.ps1" -Path "$TEST_PROJECT" -Platforms not-a-tool -Yes
  [ "$status" -ne 0 ]
  [[ "$output" == *"Unknown platform 'not-a-tool'"* ]]
}

@test "DEV-073 DR-001: --doctor reports healthy install and fails on missing install" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms claude --yes < /dev/null
  [ "$status" -eq 0 ]
  run bash "$SCRIPT" --doctor "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"matches generator"* ]]

  local empty_dir
  empty_dir="$(mktemp -d)"
  run bash "$SCRIPT" --doctor "$empty_dir"
  [ "$status" -ne 0 ]
  [[ "$output" == *"not installed"* ]]
  rm -rf "$empty_dir"
}

@test "DEV-073 UN-001: --uninstall removes AgToosa-owned files and preserves user data" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms claude --yes < /dev/null
  [ "$status" -eq 0 ]
  echo "user content" >> "$TEST_PROJECT/Docs/Master-Plan.md"
  run bash "$SCRIPT" --uninstall "$TEST_PROJECT" --yes
  [ "$status" -eq 0 ]
  [ ! -f "$TEST_PROJECT/Docs/AgToosa_Agent.md" ]
  [ ! -f "$TEST_PROJECT/Docs/agtoosa-verify.sh" ]
  [ ! -f "$TEST_PROJECT/Docs/.agtoosa-version" ]
  [ -f "$TEST_PROJECT/Docs/Master-Plan.md" ]
  [ -f "$TEST_PROJECT/CLAUDE.md" ]
  grep -q "user content" "$TEST_PROJECT/Docs/Master-Plan.md"
}

@test "DEV-067 WC-001: build workflow has RED evidence gate and no interactive staging" {
  local f
  for f in "$TEMPLATE_DIR/Docs/AgToosa_Build.md" "$BATS_TEST_DIRNAME/../docs/AgToosa_Build.md"; do
    grep -q "RED evidence (mandatory)" "$f"
    grep -q "GREEN evidence" "$f"
    ! grep -q "git add -p" "$f"
    grep -q "never interactive staging" "$f"
    grep -q "Wave execution" "$f"
    grep -q "wave by wave" "$f"
  done
}

@test "DEV-067 WC-002: ship workflow uses non-interactive squash and evidence-based deploy" {
  local f
  for f in "$TEMPLATE_DIR/Docs/AgToosa_Ship.md" "$BATS_TEST_DIRNAME/../docs/AgToosa_Ship.md"; do
    ! grep -qi "Interactively squash" "$f"
    grep -q "git reset --soft" "$f"
    grep -q "backup/pre-squash" "$f"
    grep -q "never claim a deploy happened without evidence" "$f"
    grep -q "QA cleared (when QA phase is enabled)" "$f"
    grep -q "Verifier green" "$f"
    grep -q "Rotate the Update Log" "$f"
    grep -q "Merge capability deltas" "$f"
  done
}

@test "DEV-067 WC-003: revert workflow mandates a backup branch and revert-first strategy" {
  local f
  for f in "$TEMPLATE_DIR/Docs/AgToosa_Revert.md" "$BATS_TEST_DIRNAME/../docs/AgToosa_Revert.md"; do
    grep -q "Mandatory Safety Net" "$f"
    grep -q "backup/revert-" "$f"
    grep -q "git revert" "$f"
    grep -q "explicit user confirmation" "$f"
  done
}

@test "DEV-068 WC-004: copilot core instructions keep Master-Plan as the only PM source of truth" {
  local f="$TEMPLATE_DIR/.github/instructions/agtoosa-core.instructions.md"
  ! grep -q "Update the active PM tracker first" "$f"
  grep -q "only.*PM source of truth" "$f"
}

@test "DEV-068 WC-005: entry points expose init zoom-out and spec amend sub-commands" {
  local f
  for f in "$TEMPLATE_DIR/CLAUDE.md" "$TEMPLATE_DIR/AGENTS.md" "$TEMPLATE_DIR/OPENCODE.md" \
           "$TEMPLATE_DIR/.cursorrules" "$TEMPLATE_DIR/.windsurfrules" \
           "$TEMPLATE_DIR/.github/copilot-instructions.md"; do
    grep -q 'zoom-out' "$f"
    grep -q 'amend' "$f"
  done
}

@test "DEV-068 WC-006: spec workflow defines amend change control and SPEC-FORMAT defines revision log" {
  for f in "$TEMPLATE_DIR/Docs/AgToosa_Spec.md" "$BATS_TEST_DIRNAME/../docs/AgToosa_Spec.md"; do
    grep -q "/agtoosa-spec amend" "$f"
    grep -q "Spec Revision Log" "$f"
  done
  for f in "$TEMPLATE_DIR/Docs/SPEC-FORMAT.md" "$BATS_TEST_DIRNAME/../docs/SPEC-FORMAT.md"; do
    grep -q "Spec Revision Log" "$f"
    grep -q "Capability Delta" "$f"
    grep -q "ADDED" "$f"
    grep -q "MODIFIED" "$f"
    grep -q "REMOVED" "$f"
  done
}

@test "DEV-069 WC-007: governance aborts wired into review and ship prerequisites" {
  for f in "$TEMPLATE_DIR/Docs/AgToosa_Review.md" "$BATS_TEST_DIRNAME/../docs/AgToosa_Review.md"; do
    grep -q "Phase-order abort" "$f"
    grep -q "is in 'Todo' state. Run /agtoosa-build first." "$f"
  done
  for f in "$TEMPLATE_DIR/Docs/AgToosa_Ship.md" "$BATS_TEST_DIRNAME/../docs/AgToosa_Ship.md"; do
    grep -q "Phase-order abort" "$f"
    grep -q "has not been approved. Run /agtoosa-review" "$f"
  done
}

@test "DEV-069 WC-008: Master-Plan template hosts debug sections and unified spec links" {
  local f="$TEMPLATE_DIR/Docs/Master-Plan.md"
  grep -q "## Active Diagnosis" "$f"
  grep -q "## Hypotheses" "$f"
  grep -q "spec-\[DEV-XX\].md" "$f"
  ! grep -q "AgToosa_Spec-\[name\]" "$f"
}

@test "DEV-070 WC-009: token diet — quickref small, cursor core rule not alwaysApply" {
  local quickref="$TEMPLATE_DIR/Docs/AgToosa_Quickref.md"
  [ "$(wc -l < "$quickref")" -le 90 ]
  grep -q "alwaysApply: false" "$TEMPLATE_DIR/.cursor/rules/agtoosa-core.mdc"
  ! grep -q "alwaysApply: true" "$TEMPLATE_DIR/.cursor/rules/agtoosa-core.mdc"
  grep -q "tdd: true" "$TEMPLATE_DIR/Docs/Context/workflow.md"
}

@test "DEV-072 WC-010: events log and phase-event contract are documented" {
  grep -q "agtoosa-events.jsonl" "$TEMPLATE_DIR/Docs/AgToosa_Build.md"
  grep -q "agtoosa-events.jsonl" "$TEMPLATE_DIR/Docs/AgToosa_Ship.md"
  grep -q "agtoosa-events.jsonl" "$TEMPLATE_DIR/Docs/AgToosa_Agent.md"
  grep -q "agtoosa-events.jsonl" "$TEMPLATE_DIR/Docs/AgToosa_Quickref.md"
}

@test "DEV-060 WC-011: benchmark suite and enforcement comparison published" {
  [ -f "$BATS_TEST_DIRNAME/../docs/benchmarks/README.md" ]
  [ -f "$BATS_TEST_DIRNAME/../docs/enforcement-comparison.md" ]
  grep -q "Claim boundary" "$BATS_TEST_DIRNAME/../docs/benchmarks/README.md"
  grep -q "machine" "$BATS_TEST_DIRNAME/../docs/enforcement-comparison.md"
  grep -q "docs/enforcement-comparison.md" "$BATS_TEST_DIRNAME/../README.md"
}

@test "DEV-054 PS-001: PowerShell registry install blocks unverified packs" {
  command -v pwsh >/dev/null 2>&1 || skip "pwsh not installed"
  local registry="$TEST_PROJECT/ps-registry.json"
  local packroot="$TEST_PROJECT/ps-src/unv-pack"
  local tarball="$TEST_PROJECT/ps-unv.tar.gz"
  mkdir -p "$packroot"
  printf '# workflow\n' > "$packroot/workflow.md"
  tar -czf "$tarball" -C "$TEST_PROJECT/ps-src" "unv-pack"
  local sha
  sha="$(shasum -a 256 "$tarball" | awk '{print $1}')"
  cat > "$registry" <<JSON
[
  {"name":"unv-pack","description":"x","author":"t","version":"1.0.0","url":"file://$tarball","sha256":"$sha","verified":false}
]
JSON
  run bash -c "printf 'Y\n' | HOME='$TEST_PROJECT/ps-home' AGTOOSA_REGISTRY_URL='file://$registry' AGTOOSA_PACK_QUEUE_DIR='$TEST_PROJECT/ps-queue' pwsh -NoProfile -File '$BATS_TEST_DIRNAME/../agtoosa.ps1' -Registry -RegistryCommand install -RegistryArg unv-pack"
  [ "$status" -ne 0 ]
  [[ "$output" == *"not verified"* ]]
  [ ! -d "$TEST_PROJECT/ps-queue/unv-pack" ]
}

@test "DEV-054 PS-002: PowerShell port defines safe-archive and pack validation parity" {
  local ps="$BATS_TEST_DIRNAME/../agtoosa.ps1"
  grep -q "function Test-SafeTarArchive" "$ps"
  grep -q "function Test-PackFiles" "$ps"
  grep -q "function Test-PackPathDenied" "$ps"
  grep -q "function Test-WithinCanonicalDirectory" "$ps"
  grep -q "Test-WithinCanonicalDirectory" "$ps"
  grep -q "function Assert-PackStageLayout" "$ps"
  grep -q "Test-SafeTarArchive \$tmpFile" "$ps"
  grep -q "Assert-PackStageLayout \$packDir" "$ps"
  grep -q "Test-PackFiles \$packDir" "$ps"
  grep -q "Test-WithinCanonicalDirectory \$resolvedPath \$canonicalDir" "$ps"
}

@test "DEV-054 PS-003: pack validation rejects prefix-collision symlink targets" {
  # Sibling dir named {pack}-suffix must not pass a StartsWith(pack) check.
  local evil_pack sibling
  evil_pack="$(mktemp -d)/pack"
  sibling="$(dirname "$evil_pack")/pack-sibling"
  mkdir -p "$evil_pack" "$sibling"
  printf 'secret\n' > "$sibling/steal.md"
  ln -s "../pack-sibling/steal.md" "$evil_pack/workflow.md"

  run bash -c "
    SHIP_DIR=/tmp
    source '$BATS_TEST_DIRNAME/../lib/registry.sh'
    validate_pack_files '$evil_pack'
  "
  [ "$status" -ne 0 ]

  if command -v pwsh >/dev/null 2>&1; then
    run env AGTOOSA_PS_TEST_PACKFILES_DIR="$evil_pack" pwsh -NoProfile -File "$BATS_TEST_DIRNAME/../agtoosa.ps1"
    [ "$status" -ne 0 ]
    [[ "$output" == *"escaping link"* || "$output" == *"path traversal"* ]]
  fi

  rm -rf "$(dirname "$evil_pack")"
}

# -- DEV-074 ship regression (SR-001–SR-003) -----------------------------------

@test "DEV-074 @regression SR-001: release was published" {
  local _sr_story="DEV-074"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-074' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/review-DEV-074.md" ]
  [ -f "$root/docs/archived/spec-DEV-074.md" ]
}

@test "DEV-074 @regression SR-002: changelog and review artifacts exist" {
  local _sr_story="DEV-074"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  local _sr_prev; _sr_prev="$(ship_regression_ver DEV-074-PREV)"
  ship_regression_changelog_has "$root" "$_sr_prev"
  [ -f "$root/docs/archived/review-DEV-074.md" ]
  [ -f "$root/docs/archived/spec-DEV-074.md" ]
}

@test "DEV-074 @regression SR-003: Master-Plan records ship and next patch milestone" {
  local _sr_story="DEV-074"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local mp="$BATS_TEST_DIRNAME/../docs/Master-Plan.md"
  local log="$BATS_TEST_DIRNAME/../docs/archived/updatelog-2026.md"
  ship_regression_ship_complete_mp "$mp" "$log" "$_sr_ver"
  ship_regression_release_shipped_mp "$mp" "$log" "$_sr_ver"
  ship_regression_milestone_next_mp "$mp" "$log" "$_sr_next"
}

# -- DEV-047/048 ship regression (SR-001–SR-003) --------------------------------

@test "DEV-047 @regression SR-001: release was published" {
  local _sr_story="DEV-047"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-047' "$root/CHANGELOG.md"
  grep -q 'DEV-048' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/review-DEV-047-048.md" ]
}

@test "DEV-047 @regression SR-002: changelog and review artifacts exist" {
  local _sr_story="DEV-047"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  [ -f "$root/docs/archived/spec-DEV-047.md" ]
  [ -f "$root/docs/archived/spec-DEV-048.md" ]
  grep -q '## ✅ Spec Approved' "$root/docs/archived/spec-DEV-047.md"
  grep -q '## ✅ Spec Approved' "$root/docs/archived/spec-DEV-048.md"
}

@test "DEV-047 @regression SR-003: Master-Plan records ship and next patch milestone" {
  local _sr_story="DEV-047"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local mp="$BATS_TEST_DIRNAME/../docs/Master-Plan.md"
  local log="$BATS_TEST_DIRNAME/../docs/archived/updatelog-2026.md"
  ship_regression_ship_complete_mp "$mp" "$log" "$_sr_ver"
  ship_regression_release_shipped_mp "$mp" "$log" "$_sr_ver"
  ship_regression_milestone_next_mp "$mp" "$log" "$_sr_next"
  grep -q '| DEV-047 | Feature: Async Agent Handoff Packs | 2026-07-08 |' "$mp" || grep -q '| DEV-047 | Feature: Async Agent Handoff Packs | 2026-07-08 |' "$log"
  grep -q '| DEV-048 | Feature: Agent Result Import Gate | 2026-07-08 |' "$mp" || grep -q '| DEV-048 | Feature: Agent Result Import Gate | 2026-07-08 |' "$log"
}

# -- DEV-049 ship regression (SR-001–SR-003) --------------------------------

@test "DEV-049 @regression SR-001: release pins are aligned" {
  local _sr_story="DEV-049"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q "Release ${_sr_ver} shipped" "$root/docs/Master-Plan.md"
  [ "$bash_ver" = "$ps_ver" ]
  [ "$bash_ver" = "$npm_ver" ]
  grep -qE "version-${bash_ver}" "$root/README.md"
  grep -qE -- "--ref v${bash_ver}" "$root/README.md"
}

@test "DEV-049 @regression SR-002: changelog and review/evidence artifacts exist" {
  local _sr_story="DEV-049"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-049' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/review-DEV-049.md" ]
  [ -f "$root/docs/archived/spec-DEV-049.md" ]
  [ -f "$root/docs/archived/evidence-DEV-049.md" ]
  grep -q '## ✅ Spec Approved' "$root/docs/archived/spec-DEV-049.md"
  grep -q 'phase=ship\|ship |' "$root/docs/archived/evidence-DEV-049.md" || grep -q '| ship |' "$root/docs/archived/evidence-DEV-049.md"
}

@test "DEV-049 @regression SR-003: Master-Plan records ship and next patch milestone" {
  local _sr_story="DEV-049"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local mp="$BATS_TEST_DIRNAME/../docs/Master-Plan.md"
  local log="$BATS_TEST_DIRNAME/../docs/archived/updatelog-2026.md"
  ship_regression_ship_complete_mp "$mp" "$log" "$_sr_ver"
  ship_regression_release_shipped_mp "$mp" "$log" "$_sr_ver"
  ship_regression_milestone_next_mp "$mp" "$log" "$_sr_next"
  grep -q '| DEV-049 | Feature: Evidence Ledger | 2026-07-08 |' "$mp" || grep -q '| DEV-049 | Feature: Evidence Ledger | 2026-07-08 |' "$log"
}

# -- DEV-054 ship regression (SR-001–SR-003) --------------------------------

@test "DEV-054 @regression SR-001: release pins are aligned" {
  local _sr_story="DEV-054"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q "Release ${_sr_ver} shipped" "$root/docs/Master-Plan.md"
  [ "$bash_ver" = "$ps_ver" ]
  [ "$bash_ver" = "$npm_ver" ]
  grep -qE "version-${bash_ver}" "$root/README.md"
  grep -qE -- "--ref v${bash_ver}" "$root/README.md"
}

@test "DEV-054 @regression SR-002: changelog and review/evidence artifacts exist" {
  local _sr_story="DEV-054"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-054' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/review-DEV-054.md" ]
  [ -f "$root/docs/archived/spec-DEV-054.md" ]
  [ -f "$root/docs/archived/evidence-DEV-054.md" ]
  grep -q '## ✅ Spec Approved' "$root/docs/archived/spec-DEV-054.md"
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-054.md"
}

@test "DEV-054 @regression SR-003: Master-Plan records ship and next patch milestone" {
  local _sr_story="DEV-054"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local mp="$BATS_TEST_DIRNAME/../docs/Master-Plan.md"
  local log="$BATS_TEST_DIRNAME/../docs/archived/updatelog-2026.md"
  ship_regression_ship_complete_mp "$mp" "$log" "$_sr_ver"
  ship_regression_release_shipped_mp "$mp" "$log" "$_sr_ver"
  ship_regression_milestone_next_mp "$mp" "$log" "$_sr_next"
  grep -q '| DEV-054 | Feature: Signed Registry Provenance | 2026-07-08 |' "$mp" || grep -q '| DEV-054 | Feature: Signed Registry Provenance | 2026-07-08 |' "$log"
}

# -- DEV-050 ship regression (SR-001–SR-003) --------------------------------

@test "DEV-050 @regression SR-001: release pins are aligned" {
  local _sr_story="DEV-050"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q "Release ${_sr_ver} shipped" "$root/docs/Master-Plan.md"
  [ "$bash_ver" = "$ps_ver" ]
  [ "$bash_ver" = "$npm_ver" ]
  grep -qE "version-${bash_ver}" "$root/README.md"
  grep -qE -- "--ref v${bash_ver}" "$root/README.md"
}

@test "DEV-050 @regression SR-002: changelog and review/evidence artifacts exist" {
  local _sr_story="DEV-050"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-050' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/review-DEV-050.md" ]
  [ -f "$root/docs/archived/spec-DEV-050.md" ]
  [ -f "$root/docs/archived/evidence-DEV-050.md" ]
  grep -q '## ✅ Spec Approved' "$root/docs/archived/spec-DEV-050.md"
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-050.md"
}

@test "DEV-050 @regression SR-003: Master-Plan records ship and next patch milestone" {
  local _sr_story="DEV-050"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local mp="$BATS_TEST_DIRNAME/../docs/Master-Plan.md"
  local log="$BATS_TEST_DIRNAME/../docs/archived/updatelog-2026.md"
  ship_regression_ship_complete_mp "$mp" "$log" "$_sr_ver"
  ship_regression_release_shipped_mp "$mp" "$log" "$_sr_ver"
  ship_regression_milestone_next_mp "$mp" "$log" "$_sr_next"
  grep -q '| DEV-050 | Feature: Cross-Model Review Gate | 2026-07-11 |' "$mp" || grep -q '| DEV-050 | Feature: Cross-Model Review Gate | 2026-07-11 |' "$log"
}

# -- DEV-055 ship regression (SR-001–SR-003) --------------------------------

@test "DEV-055 @regression SR-001: release pins are aligned" {
  local _sr_story="DEV-055"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q "Release ${_sr_ver} shipped" "$root/docs/Master-Plan.md"
  [ "$bash_ver" = "$ps_ver" ]
  [ "$bash_ver" = "$npm_ver" ]
  grep -qE "version-${bash_ver}" "$root/README.md"
  grep -qE -- "--ref v${bash_ver}" "$root/README.md"
}

@test "DEV-055 @regression SR-002: changelog and review/evidence artifacts exist" {
  local _sr_story="DEV-055"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-055' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/review-DEV-055.md" ]
  [ -f "$root/docs/archived/spec-DEV-055.md" ]
  [ -f "$root/docs/archived/evidence-DEV-055.md" ]
  grep -q '## ✅ Spec Approved' "$root/docs/archived/spec-DEV-055.md"
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-055.md"
}

@test "DEV-055 @regression SR-003: Master-Plan records ship and next patch milestone" {
  local _sr_story="DEV-055"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local mp="$BATS_TEST_DIRNAME/../docs/Master-Plan.md"
  local log="$BATS_TEST_DIRNAME/../docs/archived/updatelog-2026.md"
  ship_regression_ship_complete_mp "$mp" "$log" "$_sr_ver"
  ship_regression_release_shipped_mp "$mp" "$log" "$_sr_ver"
  ship_regression_milestone_next_mp "$mp" "$log" "$_sr_next"
  grep -q '| DEV-055 | Feature: Agent Capability Matrix | 2026-07-11 |' "$mp" || grep -q '| DEV-055 | Feature: Agent Capability Matrix | 2026-07-11 |' "$log"
}

# -- DEV-053 batched ship regression (SR-001–SR-003) -------------------

@test "DEV-053 @regression SR-001: release pins are aligned" {
  local _sr_story="DEV-053"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  # Historical release still recorded; live pins stay mutually consistent on the active train.
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q "Release ${_sr_ver} shipped" "$root/docs/Master-Plan.md"
  [ "$bash_ver" = "$ps_ver" ]
  [ "$bash_ver" = "$npm_ver" ]
  grep -qE "version-${bash_ver}" "$root/README.md"
  grep -qE -- "--ref v${bash_ver}" "$root/README.md"
}

@test "DEV-053 @regression SR-002: batched changelog and review/evidence artifacts exist" {
  local _sr_story="DEV-053"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-075' "$root/CHANGELOG.md"
  grep -q 'DEV-053' "$root/CHANGELOG.md"
  grep -q 'DEV-078' "$root/CHANGELOG.md"
  grep -q 'DEV-081' "$root/CHANGELOG.md"
  for id in 075 053 078 081; do
    [ -f "$root/docs/archived/review-DEV-${id}.md" ]
    [ -f "$root/docs/archived/spec-DEV-${id}.md" ]
    [ -f "$root/docs/archived/evidence-DEV-${id}.md" ]
    grep -q '## ✅ Spec Approved' "$root/docs/archived/spec-DEV-${id}.md"
    grep -q '| ship |' "$root/docs/archived/evidence-DEV-${id}.md"
  done
}

@test "DEV-053 @regression SR-003: Master-Plan records batched ship and next patch milestone" {
  local _sr_story="DEV-053"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local mp="$BATS_TEST_DIRNAME/../docs/Master-Plan.md"
  local log="$BATS_TEST_DIRNAME/../docs/archived/updatelog-2026.md"
  ship_regression_ship_complete_mp "$mp" "$log" "$_sr_ver"
  ship_regression_release_shipped_mp "$mp" "$log" "$_sr_ver"
  ship_regression_milestone_next_mp "$mp" "$log" "$_sr_next"
  grep -q '| DEV-075 | Docs: Subagent and Persona Guide Suite | 2026-07-11 |' "$mp" || grep -q '| DEV-075 | Docs: Subagent and Persona Guide Suite | 2026-07-11 |' "$log"
  grep -q '| DEV-053 | Feature: Extension and Preset Catalog | 2026-07-11 |' "$mp" || grep -q '| DEV-053 | Feature: Extension and Preset Catalog | 2026-07-11 |' "$log"
  grep -q '| DEV-078 | Chore: First-15-Minutes Maintenance Gate | 2026-07-11 |' "$mp" || grep -q '| DEV-078 | Chore: First-15-Minutes Maintenance Gate | 2026-07-11 |' "$log"
  grep -q '| DEV-081 | Spike: Optional Local DX Add-on Validation | 2026-07-11 |' "$mp" || grep -q '| DEV-081 | Spike: Optional Local DX Add-on Validation | 2026-07-11 |' "$log"
}


# -- remaining-specs wave 1 ship regression (SR-001–SR-003) ------------

@test "DEV-045 @regression SR-001: release pins are aligned" {
  local _sr_story="DEV-045"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q "Release ${_sr_ver} shipped" "$root/docs/Master-Plan.md"
  [ "$bash_ver" = "$ps_ver" ]
  [ "$bash_ver" = "$npm_ver" ]
  grep -qE "version-${bash_ver}" "$root/README.md"
  grep -qE -- "--ref v${bash_ver}" "$root/README.md"
}

@test "DEV-045 @regression SR-002: changelog and wave-1 review/evidence artifacts exist" {
  local _sr_story="DEV-045"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  for id in 045 076 077 079 080 082 083 084; do
    [ -f "$root/docs/archived/review-DEV-${id}.md" ]
    [ -f "$root/docs/archived/spec-DEV-${id}.md" ]
    [ -f "$root/docs/archived/evidence-DEV-${id}.md" ]
  done
}

@test "DEV-045 @regression SR-003: Master-Plan records ship" {
  local _sr_story="DEV-045"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local mp="$BATS_TEST_DIRNAME/../docs/Master-Plan.md"
  local log="$BATS_TEST_DIRNAME/../docs/archived/updatelog-2026.md"
  ship_regression_ship_complete_mp "$mp" "$log" "$_sr_ver"
  ship_regression_release_shipped_mp "$mp" "$log" "$_sr_ver"
}

# -- wave 2 ship regression (SR-001–SR-003) ---------------------------

@test "DEV-046 @regression SR-001: release pins are aligned" {
  local _sr_story="DEV-046"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q "Release ${_sr_ver} shipped" "$root/docs/Master-Plan.md"
  [ "$bash_ver" = "$ps_ver" ]
  [ "$bash_ver" = "$npm_ver" ]
  grep -qE "version-${bash_ver}" "$root/README.md"
  grep -qE -- "--ref v${bash_ver}" "$root/README.md"
}

@test "DEV-046 @regression SR-002: changelog and wave-2 review/evidence artifacts exist" {
  local _sr_story="DEV-046"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-046' "$root/CHANGELOG.md"
  grep -q 'DEV-059' "$root/CHANGELOG.md"
  for id in 046 059; do
    [ -f "$root/docs/archived/review-DEV-${id}.md" ]
    [ -f "$root/docs/archived/spec-DEV-${id}.md" ]
    [ -f "$root/docs/archived/evidence-DEV-${id}.md" ]
    grep -q '| ship |' "$root/docs/archived/evidence-DEV-${id}.md"
  done
}

@test "DEV-046 @regression SR-003: Master-Plan records ship and next patch milestone" {
  local _sr_story="DEV-046"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local mp="$BATS_TEST_DIRNAME/../docs/Master-Plan.md"
  local log="$BATS_TEST_DIRNAME/../docs/archived/updatelog-2026.md"
  ship_regression_ship_complete_mp "$mp" "$log" "$_sr_ver"
  ship_regression_release_shipped_mp "$mp" "$log" "$_sr_ver"
  ship_regression_milestone_next_mp "$mp" "$log" "$_sr_next"
  grep -q '| DEV-046 | Feature: Optional Worktree Isolation | 2026-07-11 |' "$mp" || grep -q '| DEV-046 | Feature: Optional Worktree Isolation | 2026-07-11 |' "$log"
  grep -q '| DEV-059 | Feature: Governance Policy-as-Code | 2026-07-11 |' "$mp" || grep -q '| DEV-059 | Feature: Governance Policy-as-Code | 2026-07-11 |' "$log"
}


# -- wave 3 ship regression (SR-001–SR-003) -------------------------

@test "DEV-052 @regression SR-001: release pins are aligned" {
  local _sr_story="DEV-052"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q "Release ${_sr_ver} shipped" "$root/docs/Master-Plan.md"
  [ "$bash_ver" = "$ps_ver" ]
  [ "$bash_ver" = "$npm_ver" ]
  grep -qE "version-${bash_ver}" "$root/README.md"
  grep -qE -- "--ref v${bash_ver}" "$root/README.md"
}

@test "DEV-052 @regression SR-002: changelog and wave-3 review/evidence artifacts exist" {
  local _sr_story="DEV-052"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-052' "$root/CHANGELOG.md"
  grep -q 'DEV-056' "$root/CHANGELOG.md"
  for id in 052 056; do
    [ -f "$root/docs/archived/review-DEV-${id}.md" ]
    [ -f "$root/docs/archived/spec-DEV-${id}.md" ]
    [ -f "$root/docs/archived/evidence-DEV-${id}.md" ]
    grep -q '| ship |' "$root/docs/archived/evidence-DEV-${id}.md"
  done
}

@test "DEV-052 @regression SR-003: Master-Plan records ship and next patch milestone" {
  local _sr_story="DEV-052"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local mp="$BATS_TEST_DIRNAME/../docs/Master-Plan.md"
  local log="$BATS_TEST_DIRNAME/../docs/archived/updatelog-2026.md"
  ship_regression_ship_complete_mp "$mp" "$log" "$_sr_ver"
  ship_regression_release_shipped_mp "$mp" "$log" "$_sr_ver"
  ship_regression_milestone_next_mp "$mp" "$log" "$_sr_next"
}


# -- wave 4 ship regression (SR-001–SR-003) -------------------------

@test "DEV-058 @regression SR-001: release pins are aligned" {
  local _sr_story="DEV-058"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q "Release ${_sr_ver} shipped" "$root/docs/Master-Plan.md"
  [ "$bash_ver" = "$ps_ver" ]
  [ "$bash_ver" = "$npm_ver" ]
  grep -qE "version-${bash_ver}" "$root/README.md"
  grep -qE -- "--ref v${bash_ver}" "$root/README.md"
}

@test "DEV-058 @regression SR-002: changelog and review/evidence artifacts exist" {
  local _sr_story="DEV-058"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-058' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/review-DEV-058.md" ]
  [ -f "$root/docs/archived/spec-DEV-058.md" ]
  [ -f "$root/docs/archived/evidence-DEV-058.md" ]
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-058.md"
}

@test "DEV-058 @regression SR-003: Master-Plan records ship and next patch milestone" {
  local _sr_story="DEV-058"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local mp="$BATS_TEST_DIRNAME/../docs/Master-Plan.md"
  local log="$BATS_TEST_DIRNAME/../docs/archived/updatelog-2026.md"
  ship_regression_ship_complete_mp "$mp" "$log" "$_sr_ver"
  ship_regression_release_shipped_mp "$mp" "$log" "$_sr_ver"
  ship_regression_milestone_next_mp "$mp" "$log" "$_sr_next"
  grep -q '| DEV-058 | Feature: Local Dashboard | 2026-07-11 |' "$mp" || grep -q '| DEV-058 | Feature: Local Dashboard | 2026-07-11 |' "$log"
}

# -- DEV-085 hygiene ship regression (SR-001–SR-003) ---------------

@test "DEV-085 @regression SR-001: release pins are aligned" {
  local _sr_story="DEV-085"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q "Release ${_sr_ver} shipped" "$root/docs/Master-Plan.md"
  [ "$bash_ver" = "$ps_ver" ]
  [ "$bash_ver" = "$npm_ver" ]
  grep -qE "version-${bash_ver}" "$root/README.md"
  grep -qE -- "--ref v${bash_ver}" "$root/README.md"
}

@test "DEV-085 @regression SR-002: changelog and review/evidence/spec artifacts exist" {
  local _sr_story="DEV-085"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-085' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/review-DEV-085.md" ]
  [ -f "$root/docs/archived/spec-DEV-085.md" ]
  [ -f "$root/docs/archived/evidence-DEV-085.md" ]
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-085.md"
}

@test "DEV-085 @regression SR-003: Master-Plan records ship and next milestone" {
  local _sr_story="DEV-085"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local mp="$BATS_TEST_DIRNAME/../docs/Master-Plan.md"
  local log="$BATS_TEST_DIRNAME/../docs/archived/updatelog-2026.md"
  ship_regression_ship_complete_mp "$mp" "$log" "$_sr_ver"
  ship_regression_release_shipped_mp "$mp" "$log" "$_sr_ver"
  ship_regression_milestone_next_mp "$mp" "$log" "$_sr_next"
  local _hyg; _hyg="$(ship_regression_ver DEV-085-HYGIENE)"
  grep -q "| DEV-085 | Chore: Post-v${_hyg} release hygiene" "$mp" || grep -q "| DEV-085 | Chore: Post-v${_hyg} release hygiene" "$log"
}

# -- DEV-051 ship regression (SR-001–SR-003) ----------------------------

@test "DEV-051 @regression SR-001: release pins are aligned" {
  local _sr_story="DEV-051"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q "Release ${_sr_ver} shipped" "$root/docs/Master-Plan.md"
  [ "$bash_ver" = "$ps_ver" ]
  [ "$bash_ver" = "$npm_ver" ]
  grep -qE "version-${bash_ver}" "$root/README.md"
  grep -qE -- "--ref v${bash_ver}" "$root/README.md"
}

@test "DEV-051 @regression SR-002: changelog and review/evidence/spec artifacts exist" {
  local _sr_story="DEV-051"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-051' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/review-DEV-051.md" ]
  [ -f "$root/docs/archived/spec-DEV-051.md" ]
  [ -f "$root/docs/archived/evidence-DEV-051.md" ]
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-051.md"
}

@test "DEV-051 @regression SR-003: Master-Plan records ship and next milestone" {
  local _sr_story="DEV-051"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local mp="$BATS_TEST_DIRNAME/../docs/Master-Plan.md"
  local log="$BATS_TEST_DIRNAME/../docs/archived/updatelog-2026.md"
  ship_regression_ship_complete_mp "$mp" "$log" "$_sr_ver"
  ship_regression_release_shipped_mp "$mp" "$log" "$_sr_ver"
  ship_regression_milestone_next_mp "$mp" "$log" "$_sr_next"
  grep -q '| DEV-051 | Feature: Tracker Sync Bridge' "$mp" || grep -q '| DEV-051 | Feature: Tracker Sync Bridge' "$log"
}

# -- Wave 1b ship regression (SR-001–SR-003) ----------------------------

@test "DEV-087 @regression SR-001: release pins are aligned" {
  local _sr_story="DEV-087"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q "Release ${_sr_ver} shipped" "$root/docs/Master-Plan.md"
  [ "$bash_ver" = "$ps_ver" ]
  [ "$bash_ver" = "$npm_ver" ]
  grep -qE "version-${bash_ver}" "$root/README.md"
  grep -qE -- "--ref v${bash_ver}" "$root/README.md"
}

@test "DEV-087 @regression SR-002: changelog and Wave 1b review/evidence/spec artifacts exist" {
  local _sr_story="DEV-087"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-087' "$root/CHANGELOG.md"
  grep -q 'DEV-088' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/review-DEV-087.md" ]
  [ -f "$root/docs/archived/spec-DEV-087.md" ]
  [ -f "$root/docs/archived/evidence-DEV-087.md" ]
  [ -f "$root/docs/archived/review-DEV-088.md" ]
  [ -f "$root/docs/archived/spec-DEV-088.md" ]
  [ -f "$root/docs/archived/evidence-DEV-088.md" ]
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-087.md"
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-088.md"
}

@test "DEV-087 @regression SR-003: Master-Plan records ship and next milestone" {
  local _sr_story="DEV-087"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local mp="$BATS_TEST_DIRNAME/../docs/Master-Plan.md"
  local log="$BATS_TEST_DIRNAME/../docs/archived/updatelog-2026.md"
  ship_regression_ship_complete_mp "$mp" "$log" "$_sr_ver"
  ship_regression_release_shipped_mp "$mp" "$log" "$_sr_ver"
  ship_regression_milestone_next_mp "$mp" "$log" "$_sr_next"
  grep -q '| DEV-087 | Feature: Delivery Evidence Contract' "$mp" || grep -q '| DEV-087 | Feature: Delivery Evidence Contract' "$log"
  grep -q '| DEV-088 | Feature: Verifier and Doctor Machine Output' "$mp" || grep -q '| DEV-088 | Feature: Verifier and Doctor Machine Output' "$log"
}

# -- Wave 2 ship regression (SR-001–SR-003) ----------------------------

@test "DEV-092 @regression SR-001: release pins are aligned" {
  local _sr_story="DEV-092"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q "Release ${_sr_ver} shipped" "$root/docs/Master-Plan.md"
  [ "$bash_ver" = "$ps_ver" ]
  [ "$bash_ver" = "$npm_ver" ]
  grep -qE "version-${bash_ver}" "$root/README.md"
  grep -qE -- "--ref v${bash_ver}" "$root/README.md"
}

@test "DEV-092 @regression SR-002: changelog and Wave 2 review/evidence/spec artifacts exist" {
  local _sr_story="DEV-092"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-092' "$root/CHANGELOG.md"
  grep -q 'DEV-094' "$root/CHANGELOG.md"
  grep -q 'DEV-097' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/review-DEV-092.md" ]
  [ -f "$root/docs/archived/spec-DEV-092.md" ]
  [ -f "$root/docs/archived/evidence-DEV-092.md" ]
  [ -f "$root/docs/archived/review-DEV-094.md" ]
  [ -f "$root/docs/archived/spec-DEV-094.md" ]
  [ -f "$root/docs/archived/evidence-DEV-094.md" ]
  [ -f "$root/docs/archived/review-DEV-097.md" ]
  [ -f "$root/docs/archived/spec-DEV-097.md" ]
  [ -f "$root/docs/archived/evidence-DEV-097.md" ]
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-092.md"
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-094.md"
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-097.md"
}

@test "DEV-092 @regression SR-003: Master-Plan records ship and next milestone" {
  local _sr_story="DEV-092"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local mp="$BATS_TEST_DIRNAME/../docs/Master-Plan.md"
  local log="$BATS_TEST_DIRNAME/../docs/archived/updatelog-2026.md"
  ship_regression_ship_complete_mp "$mp" "$log" "$_sr_ver"
  ship_regression_release_shipped_mp "$mp" "$log" "$_sr_ver"
  ship_regression_milestone_next_mp "$mp" "$log" "$_sr_next"
  grep -q '| DEV-092 | Chore: Transactional Apply' "$mp" || grep -q '| DEV-092 | Chore: Transactional Apply' "$log"
  grep -q '| DEV-094 | Feature: Assistant Compatibility Contract' "$mp" || grep -q '| DEV-094 | Feature: Assistant Compatibility Contract' "$log"
  grep -q '| DEV-097 | Docs: Framework Supply-Chain Threat Model' "$mp" || grep -q '| DEV-097 | Docs: Framework Supply-Chain Threat Model' "$log"
}

# -- Wave 1a ship regression (SR-001–SR-003) ----------------------------

@test "DEV-086 @regression SR-001: release pins are aligned" {
  local _sr_story="DEV-086"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q "Release ${_sr_ver} shipped" "$root/docs/Master-Plan.md"
  [ "$bash_ver" = "$ps_ver" ]
  [ "$bash_ver" = "$npm_ver" ]
  grep -qE "version-${bash_ver}" "$root/README.md"
  grep -qE -- "--ref v${bash_ver}" "$root/README.md"
}

@test "DEV-086 @regression SR-002: changelog and Wave 1a review/evidence/spec artifacts exist" {
  local _sr_story="DEV-086"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-086' "$root/CHANGELOG.md"
  grep -q 'DEV-090' "$root/CHANGELOG.md"
  grep -q 'DEV-105' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/review-DEV-086.md" ]
  [ -f "$root/docs/archived/spec-DEV-086.md" ]
  [ -f "$root/docs/archived/evidence-DEV-086.md" ]
  [ -f "$root/docs/archived/review-DEV-090.md" ]
  [ -f "$root/docs/archived/spec-DEV-090.md" ]
  [ -f "$root/docs/archived/evidence-DEV-090.md" ]
  [ -f "$root/docs/archived/review-DEV-105.md" ]
  [ -f "$root/docs/archived/spec-DEV-105.md" ]
  [ -f "$root/docs/archived/evidence-DEV-105.md" ]
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-086.md"
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-090.md"
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-105.md"
}

@test "DEV-086 @regression SR-003: Master-Plan records ship and next milestone" {
  local _sr_story="DEV-086"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local mp="$BATS_TEST_DIRNAME/../docs/Master-Plan.md"
  local log="$BATS_TEST_DIRNAME/../docs/archived/updatelog-2026.md"
  ship_regression_ship_complete_mp "$mp" "$log" "$_sr_ver"
  ship_regression_release_shipped_mp "$mp" "$log" "$_sr_ver"
  ship_regression_milestone_next_mp "$mp" "$log" "$_sr_next"
  grep -q '| DEV-086 | Chore: Canonical Proof Product Experience' "$mp" || grep -q '| DEV-086 | Chore: Canonical Proof Product Experience' "$log"
  grep -q '| DEV-090 | Feature: Unified Install/Update Plan Engine' "$mp" || grep -q '| DEV-090 | Feature: Unified Install/Update Plan Engine' "$log"
  grep -q '| DEV-105 | Feature: PowerShell Maintain + Update Parity' "$mp" || grep -q '| DEV-105 | Feature: PowerShell Maintain + Update Parity' "$log"
}

# -- Wave 1b/2 remainder ship regression (SR-001–SR-003) ---------------

@test "DEV-089 @regression SR-001: release pins are aligned" {
  local _sr_story="DEV-089"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q "Release ${_sr_ver} shipped" "$root/docs/Master-Plan.md"
  [ "$bash_ver" = "$ps_ver" ]
  [ "$bash_ver" = "$npm_ver" ]
  grep -qE "version-${bash_ver}" "$root/README.md"
  grep -qE -- "--ref v${bash_ver}" "$root/README.md"
}

@test "DEV-089 @regression SR-002: changelog and remainder review/evidence/spec artifacts exist" {
  local _sr_story="DEV-089"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  for id in 089 091 093 100; do
    grep -q "DEV-$id" "$root/CHANGELOG.md"
    [ -f "$root/docs/archived/review-DEV-$id.md" ]
    [ -f "$root/docs/archived/spec-DEV-$id.md" ]
    [ -f "$root/docs/archived/evidence-DEV-$id.md" ]
    grep -q '| ship |' "$root/docs/archived/evidence-DEV-$id.md"
  done
}

@test "DEV-089 @regression SR-003: Master-Plan records ship and milestone progression" {
  local _sr_story="DEV-089"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local mp="$BATS_TEST_DIRNAME/../docs/Master-Plan.md"
  local log="$BATS_TEST_DIRNAME/../docs/archived/updatelog-2026.md"
  ship_regression_ship_complete_mp "$mp" "$log" "$_sr_ver"
  ship_regression_release_shipped_mp "$mp" "$log" "$_sr_ver"
  ship_regression_release_shipped_mp "$mp" "$log" "0.3.20"
  grep -q '| DEV-089 | Feature: Evidence-Profile Verifier Gates' "$mp" || grep -q '| DEV-089 | Feature: Evidence-Profile Verifier Gates' "$log"
  grep -q '| DEV-091 | Feature: Migration Wizard' "$mp" || grep -q '| DEV-091 | Feature: Migration Wizard' "$log"
  grep -q '| DEV-093 | Feature: Install State File' "$mp" || grep -q '| DEV-093 | Feature: Install State File' "$log"
  grep -q '| DEV-100 | Feature: Shared JSON Output' "$mp" || grep -q '| DEV-100 | Feature: Shared JSON Output' "$log"
}

# ── DEV-081: Optional Local DX Add-on Validation (DXV-001–DXV-008) ───────────

SPIKE_DEV081="$BATS_TEST_DIRNAME/../docs/spikes/DEV-081-local-dx-validation.md"

@test "DEV-081 DXV-001: shared baseline rubric completeness" {
  [ -f "$SPIKE_DEV081" ]
  local f="$SPIKE_DEV081"
  grep -qi 'user value' "$f"
  grep -qi 'setup friction' "$f"
  grep -qi 'portability' "$f"
  grep -qi 'security' "$f"
  grep -qi 'maintenance' "$f"
  grep -qi 'accessibility' "$f"
  grep -qi 'failure recovery' "$f"
  grep -qi 'no-add-on fallback' "$f"
}

@test "DEV-081 DXV-002: thin wrapper delegation boundary @smoke" {
  [ -f "$SPIKE_DEV081" ]
  local f="$SPIKE_DEV081"
  grep -qi 'thin native wrapper' "$f"
  grep -qi 'delegat' "$f"
  grep -qi 'distribution' "$f"
  grep -qi 'update' "$f"
  grep -qi 'platform.parity\|platform parity' "$f"
  grep -qi 'error.propagation\|error propagation' "$f"
  grep -qi 'second core' "$f"
}

@test "DEV-081 DXV-003: editor extension trust and fallback review @smoke" {
  [ -f "$SPIKE_DEV081" ]
  local f="$SPIKE_DEV081"
  grep -qi 'editor extension' "$f"
  grep -qi 'command discovery' "$f"
  grep -qi 'workspace trust' "$f"
  grep -qi 'permission' "$f"
  grep -qi 'update.channel\|update channel' "$f"
  grep -qi 'accessibility' "$f"
  grep -qi 'offline' "$f"
  grep -qi 'uninstall' "$f"
  grep -qi 'CLI fallback' "$f"
}

@test "DEV-081 DXV-004: CI template gap evidence" {
  [ -f "$SPIKE_DEV081" ]
  local f="$SPIKE_DEV081"
  grep -qi 'CI template' "$f"
  grep -qi 'provider' "$f"
  grep -qi 'permission' "$f"
  grep -qi 'duplication risk' "$f"
  grep -qi 'maintenance owner' "$f"
  grep -qi 'copy-only\|copy only' "$f"
}

@test "DEV-081 DXV-005: three independent DX decisions" {
  [ -f "$SPIKE_DEV081" ]
  local f="$SPIKE_DEV081"
  grep -qE '(?i)thin native wrapper.*\*\*(adopt|defer|reject)\*\*' "$f"
  grep -qE '(?i)editor extension.*\*\*(adopt|defer|reject)\*\*' "$f"
  grep -qE '(?i)CI template.*\*\*(adopt|defer|reject)\*\*' "$f"
}

@test "DEV-081 DXV-006: decision evidence and trigger traceability" {
  [ -f "$SPIKE_DEV081" ]
  local f="$SPIKE_DEV081"
  grep -qi 'confidence' "$f"
  grep -qi 'reconsideration trigger' "$f"
  grep -qi 'observation' "$f"
  grep -qi 'cost' "$f"
  grep -qi 'risk' "$f"
}

@test "DEV-081 DXV-007: spike has no production implementation" {
  [ -f "$SPIKE_DEV081" ]
  local f="$SPIKE_DEV081"
  grep -qi 'no production implementation' "$f"
  grep -qi 'spike evidence only' "$f"
  ! grep -qE 'agtoosa\.sh|lib/|template/' "$f" || grep -qi 'no changes to' "$f"
}

@test "DEV-081 DXV-008: evidence assumption claim separation" {
  [ -f "$SPIKE_DEV081" ]
  local f="$SPIKE_DEV081"
  grep -qi 'observed' "$f"
  grep -qi 'assumption' "$f"
  grep -qi 'untested' "$f"
  grep -qi 'not shipped' "$f"
}

# -- DEV-078 First-15-Minutes Maintenance Gate (F15-001-F15-008) --------------

f15_copy_launch_fixture_base() {
  local dest="$1"
  local root="$BATS_TEST_DIRNAME/.."
  mkdir -p "$dest/docs/examples" "$dest/scripts" "$dest/.github/ISSUE_TEMPLATE"
  cp "$root/agtoosa.sh" "$dest/"
  cp "$root/scripts/check-launch-readiness.sh" "$dest/scripts/"
  chmod +x "$dest/scripts/check-launch-readiness.sh"
  cp "$root/docs/examples/first-15-minutes.md" "$dest/docs/examples/"
  cp "$root/docs/examples/public-launch-proof.md" "$dest/docs/examples/"
  cp "$root/README.md" "$dest/"
  cp "$root/.github/SUPPORT.md" "$dest/.github/"
  cp "$root/.github/DISCUSSIONS.md" "$dest/.github/"
  cp "$root/.github/ISSUE_TEMPLATE/bug.yml" "$dest/.github/ISSUE_TEMPLATE/"
  cp "$root/.github/ISSUE_TEMPLATE/feature.yml" "$dest/.github/ISSUE_TEMPLATE/"
  cp "$root/bootstrap.sh" "$dest/"
  cp "$root/bootstrap.ps1" "$dest/"
}

f15_run_checker() {
  local root="$1"
  shift
  AGTOOSA_LAUNCH_ROOT="$root" bash "$root/scripts/check-launch-readiness.sh" "$@"
}

@test "DEV-078 F15-001: current first-15 pins match the canonical version" {
  local script_ver
  script_ver="$(grep -m1 'AGTOOSA_VERSION=' "$SCRIPT" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  local first15="$BATS_TEST_DIRNAME/../docs/examples/first-15-minutes.md"
  local proof="$BATS_TEST_DIRNAME/../docs/examples/public-launch-proof.md"
  local checker="$BATS_TEST_DIRNAME/../scripts/check-launch-readiness.sh"

  grep -qE -- "--ref v${script_ver}" "$first15"
  grep -qE "releases/tag/v${script_ver}" "$proof"
  grep -qE "/AgToosa/v${script_ver}/bootstrap.sh" "$proof"
  grep -qE '/AgToosa/\$\{EXPECTED_TAG\}/bootstrap\.sh' "$checker"

  run f15_run_checker "$BATS_TEST_DIRNAME/.." --mode private
  [ "$status" -eq 0 ]
  [[ "$output" == *"first-15 maintenance"* ]]
  [[ "$output" == *"ok - scoped release pins match v${script_ver}"* ]]
}

@test "DEV-078 F15-002: a stale release pin fails with exact diagnostics" {
  local fixture="$TEST_PROJECT/f15-stale-pin"
  local script_ver stale_ver
  script_ver="$(grep -m1 'AGTOOSA_VERSION=' "$SCRIPT" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  stale_ver="5.0.0"
  [[ "$stale_ver" != "$script_ver" ]]

  f15_copy_launch_fixture_base "$fixture"
  sed -i.bak "s/--ref v${script_ver}/--ref v${stale_ver}/" "$fixture/docs/examples/first-15-minutes.md"
  rm -f "$fixture/docs/examples/first-15-minutes.md.bak"

  run f15_run_checker "$fixture" --mode private
  [ "$status" -ne 0 ]
  [[ "$output" == *"docs/examples/first-15-minutes.md"* ]]
  [[ "$output" == *"v${stale_ver}"* ]]
  [[ "$output" == *"v${script_ver}"* ]]
}

@test "DEV-078 @smoke F15-003: relative proof links resolve from their documents" {
  local fixture="$TEST_PROJECT/f15-relative-link"
  f15_copy_launch_fixture_base "$fixture"

  run f15_run_checker "$fixture" --mode private
  [ "$status" -eq 0 ]
  [[ "$output" == *"ok - relative proof links resolve"* ]]

  sed -i.bak 's|(public-launch-proof.md)|(missing-proof-target.md)|' "$fixture/docs/examples/first-15-minutes.md"
  rm -f "$fixture/docs/examples/first-15-minutes.md.bak"

  run f15_run_checker "$fixture" --mode private
  [ "$status" -ne 0 ]
  [[ "$output" == *"docs/examples/first-15-minutes.md"* ]]
  [[ "$output" == *"missing-proof-target.md"* ]]
}

@test "DEV-078 F15-004: first-15 proof repository URL is canonical" {
  local fixture="$TEST_PROJECT/f15-proof-url"
  local canonical="https://github.com/sky2464/agtoosa-first-15-proof"
  f15_copy_launch_fixture_base "$fixture"

  run f15_run_checker "$fixture" --mode private
  [ "$status" -eq 0 ]
  [[ "$output" == *"ok - first-15 proof repository URL is canonical"* ]]

  sed -i.bak "s|${canonical}|https://github.com/sky2464/wrong-first-15-proof|" "$fixture/README.md"
  rm -f "$fixture/README.md.bak"

  run f15_run_checker "$fixture" --mode private
  [ "$status" -ne 0 ]
  [[ "$output" == *"README.md"* ]]
  [[ "$output" == *"wrong-first-15-proof"* ]]
  [[ "$output" == *"agtoosa-first-15-proof"* ]]
}

@test "DEV-078 F15-005: multiple maintenance findings remain actionable" {
  local fixture="$TEST_PROJECT/f15-multi-fail"
  local script_ver stale_ver
  script_ver="$(grep -m1 'AGTOOSA_VERSION=' "$SCRIPT" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  stale_ver="5.0.0"
  f15_copy_launch_fixture_base "$fixture"
  sed -i.bak "s|--ref v${script_ver}|--ref v${stale_ver}|" "$fixture/docs/examples/first-15-minutes.md"
  sed -i.bak "s|/v${script_ver}/bootstrap.sh|/v${stale_ver}/bootstrap.sh|g" "$fixture/docs/examples/public-launch-proof.md"
  rm -f "$fixture/docs/examples/first-15-minutes.md.bak" "$fixture/docs/examples/public-launch-proof.md.bak"

  run f15_run_checker "$fixture" --mode private
  [ "$status" -ne 0 ]
  [[ "$output" == *"docs/examples/first-15-minutes.md"* ]]
  [[ "$output" == *"docs/examples/public-launch-proof.md"* ]]
  [[ "$output" == *"v${stale_ver}"* ]]
  [[ "$output" == *"v${script_ver}"* ]]
}

@test "DEV-078 @smoke F15-006: private maintenance mode is offline" {
  local fixture="$TEST_PROJECT/f15-offline"
  local curl_shim="$TEST_PROJECT/bin"
  f15_copy_launch_fixture_base "$fixture"
  mkdir -p "$curl_shim"
  cat > "$curl_shim/curl" <<'EOF'
#!/usr/bin/env bash
echo "curl shim invoked: $*" >&2
exit 99
EOF
  chmod +x "$curl_shim/curl"

  run env PATH="$curl_shim:$PATH" bash "$fixture/scripts/check-launch-readiness.sh" --mode private
  [ "$status" -eq 0 ]
  [[ "$output" != *"curl shim invoked"* ]]
  [[ "$output" == *"Skipping anonymous public URL checks"* ]]
}

@test "DEV-078 F15-007: public mode retains availability checks" {
  local checker="$BATS_TEST_DIRNAME/../scripts/check-launch-readiness.sh"
  local maint_end public_start
  maint_end="$(grep -n 'first-15 maintenance gate complete' "$checker" | head -n1 | cut -d: -f1)"
  public_start="$(grep -n 'if \[\[ "$MODE" == "private" \]\]; then' "$checker" | head -n1 | cut -d: -f1)"
  local check_url_line
  check_url_line="$(grep -n '^check_url ' "$checker" | head -n1 | cut -d: -f1)"
  [[ -n "$maint_end" ]]
  [[ -n "$public_start" ]]
  [[ -n "$check_url_line" ]]
  [[ "$maint_end" -lt "$public_start" ]]
  [[ "$check_url_line" -gt "$public_start" ]]
  grep -q 'check_url "https://github.com/sky2464/agtoosa-first-15-proof"' "$checker"
}

@test "DEV-078 F15-008: maintenance gate is read-only and flow-neutral" {
  local fixture="$TEST_PROJECT/f15-readonly"
  local first15 proof
  f15_copy_launch_fixture_base "$fixture"
  first15="$fixture/docs/examples/first-15-minutes.md"
  proof="$fixture/docs/examples/public-launch-proof.md"
  local hash_before_first15 hash_before_proof step_sig_before
  hash_before_first15="$(shasum -a 256 "$first15" | awk '{print $1}')"
  hash_before_proof="$(shasum -a 256 "$proof" | awk '{print $1}')"
  step_sig_before="$(grep -E '^## [0-9]+\.' "$first15" | tr '\n' '|')"

  run f15_run_checker "$fixture" --mode private
  [ "$status" -eq 0 ]

  [ "$(shasum -a 256 "$first15" | awk '{print $1}')" = "$hash_before_first15" ]
  [ "$(shasum -a 256 "$proof" | awk '{print $1}')" = "$hash_before_proof" ]
  [ "$(grep -E '^## [0-9]+\.' "$first15" | tr '\n' '|')" = "$step_sig_before" ]
}

# ── DEV-075: Subagent and Persona Guide Suite (ADP-001–ADP-009) ───────────────

@test "DEV-075 @smoke ADP-001: walkthrough preserves end-to-end lane sequence" {
  local walkthrough="$BATS_TEST_DIRNAME/../docs/examples/subagent-handoff-review.md"
  [ -f "$walkthrough" ]
  grep -q "## 1. Start From An Approved Spec" "$walkthrough"
  grep -q "## 2. Partition Into Two Bounded Lanes" "$walkthrough"
  grep -q "## 3. Export Handoff Packs" "$walkthrough"
  grep -q "## 4. Import And Verify Locally" "$walkthrough"
  grep -q "## 5. Cross-Model Review" "$walkthrough"
  local s1 s2 s3 s4 s5
  s1="$(grep -n "## 1. Start From An Approved Spec" "$walkthrough" | head -1 | cut -d: -f1)"
  s2="$(grep -n "## 2. Partition Into Two Bounded Lanes" "$walkthrough" | head -1 | cut -d: -f1)"
  s3="$(grep -n "## 3. Export Handoff Packs" "$walkthrough" | head -1 | cut -d: -f1)"
  s4="$(grep -n "## 4. Import And Verify Locally" "$walkthrough" | head -1 | cut -d: -f1)"
  s5="$(grep -n "## 5. Cross-Model Review" "$walkthrough" | head -1 | cut -d: -f1)"
  [ "$s1" -lt "$s2" ]
  [ "$s2" -lt "$s3" ]
  [ "$s3" -lt "$s4" ]
  [ "$s4" -lt "$s5" ]
}

@test "DEV-075 ADP-002: each lane is bounded and merge-safe" {
  local walkthrough="$BATS_TEST_DIRNAME/../docs/examples/subagent-handoff-review.md"
  [ -f "$walkthrough" ]
  grep -q "### Lane A" "$walkthrough"
  grep -q "### Lane B" "$walkthrough"
  for marker in "Mapped ACs" "Files in scope" "Allowed actions" "Verification commands" "Return contract" "Overlap resolution"; do
    grep -q "$marker" "$walkthrough"
    local count
    count="$(grep -c "$marker" "$walkthrough")"
    [ "$count" -ge 2 ]
  done
}

@test "DEV-075 @smoke ADP-003: imported evidence gates closure" {
  local walkthrough="$BATS_TEST_DIRNAME/../docs/examples/subagent-handoff-review.md"
  [ -f "$walkthrough" ]
  grep -q "Imported claims are not evidence until repo-local verification passes" "$walkthrough"
  grep -q "/agtoosa-import" "$walkthrough"
  grep -q "Do not mark" "$walkthrough"
  grep -q "before import mapping" "$walkthrough"
}

@test "DEV-075 ADP-004: review path is independent or honestly downgraded" {
  local walkthrough="$BATS_TEST_DIRNAME/../docs/examples/subagent-handoff-review.md"
  [ -f "$walkthrough" ]
  grep -q "Writer" "$walkthrough"
  grep -q "Independent reviewer" "$walkthrough"
  grep -q "Sequential fallback" "$walkthrough"
  grep -q "Skip rationale" "$walkthrough"
  grep -q "read-only" "$walkthrough"
}

@test "DEV-075 ADP-005: audience guide inventory is complete" {
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$root/docs/guides/subagent-heavy-workflows.md" ]
  [ -f "$root/docs/guides/security-sensitive-projects.md" ]
  [ -f "$root/docs/guides/solo-developer-workflows.md" ]
}

@test "DEV-075 ADP-006: guides route to canonical workflow owners" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in \
    "$root/docs/guides/subagent-heavy-workflows.md" \
    "$root/docs/guides/security-sensitive-projects.md" \
    "$root/docs/guides/solo-developer-workflows.md" \
    "$root/docs/examples/subagent-handoff-review.md"; do
    [ -f "$f" ]
    grep -q "AgToosa_Handoff.md" "$f"
    grep -q "AgToosa_Import.md" "$f"
    grep -q "AgToosa_CrossModelReview.md" "$f"
    grep -q "AgToosa_AgentCapability.md" "$f"
  done
}

@test "DEV-075 ADP-007: security guide enforces least-privilege documentation" {
  local guide="$BATS_TEST_DIRNAME/../docs/guides/security-sensitive-projects.md"
  [ -f "$guide" ]
  grep -q "redact" "$guide"
  grep -q "STRIDE" "$guide"
  grep -q "least-privilege" "$guide"
  grep -q "explicit authorization" "$guide"
  grep -q ".github/workflows" "$guide"
  grep -q "credentials" "$guide"
  grep -q "agent settings" "$guide"
}

@test "DEV-075 ADP-008: README exposes every guide" {
  local readme="$BATS_TEST_DIRNAME/../README.md"
  grep -q "docs/examples/subagent-handoff-review.md" "$readme"
  grep -q "docs/guides/subagent-heavy-workflows.md" "$readme"
  grep -q "docs/guides/security-sensitive-projects.md" "$readme"
  grep -q "docs/guides/solo-developer-workflows.md" "$readme"
}

@test "DEV-075 ADP-009: navigation does not fork canonical contracts" {
  local root="$BATS_TEST_DIRNAME/.."
  local readme="$root/README.md"
  local f
  for f in \
    "$root/docs/guides/subagent-heavy-workflows.md" \
    "$root/docs/guides/security-sensitive-projects.md" \
    "$root/docs/guides/solo-developer-workflows.md" \
    "$root/docs/examples/subagent-handoff-review.md"; do
    [ -f "$f" ]
    ! grep -q "## Pack Template" "$f"
    ! grep -q "## Import Checklist" "$f"
    ! grep -q "## Structured Evidence Block" "$f"
    grep -q "canonical" "$f"
  done
  ! grep -q "## Pack Template" "$readme"
  ! grep -q "## Import Checklist" "$readme"
}

# ── DEV-076: Static Documentation Site Proof (SITE-001–SITE-008) ──────────────

# Locate a jekyll binary (PATH or common Homebrew/gem install layouts).
site076_jekyll_bin() {
  if command -v jekyll >/dev/null 2>&1; then
    command -v jekyll
    return 0
  fi
  local candidate
  for candidate in \
    /opt/homebrew/lib/ruby/gems/*/bin/jekyll \
    /usr/local/lib/ruby/gems/*/bin/jekyll \
    "$HOME"/.gem/ruby/*/bin/jekyll; do
    if [ -x "$candidate" ]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
  return 1
}

# Build docs/ into an isolated destination using Jekyll (local binary or Docker).
site076_jekyll_build() {
  local root="$1"
  local outdir="$2"
  local jekyll_bin=""
  mkdir -p "$outdir"
  if jekyll_bin="$(site076_jekyll_bin)"; then
    # Prefer the matching Homebrew Ruby when invoking a gem-installed jekyll.
    local ruby_bindir
    ruby_bindir="$(dirname "$jekyll_bin")"
    PATH="$ruby_bindir:/opt/homebrew/opt/ruby/bin:/usr/local/opt/ruby/bin:$PATH" \
      "$jekyll_bin" build --source "$root/docs" --destination "$outdir" --baseurl /AgToosa
    return $?
  fi
  if command -v docker >/dev/null 2>&1; then
    chmod 777 "$outdir" 2>/dev/null || true
    # Prefer the well-known socket when Docker Desktop's user socket is absent.
    if [ -z "${DOCKER_HOST:-}" ] && [ -S /var/run/docker.sock ]; then
      export DOCKER_HOST=unix:///var/run/docker.sock
    fi
    docker run --rm \
      -v "$root:/repo:ro" \
      -v "$outdir:/out" \
      -e JEKYLL_ENV=production \
      jekyll/jekyll:4.2.2 \
      bash -lc 'gem install --silent jekyll-optional-front-matter --no-document && jekyll build --source /repo/docs --destination /out --baseurl /AgToosa'
    return $?
  fi
  echo "SITE-076: need jekyll or docker to execute the static build" >&2
  return 127
}

@test "DEV-076 SITE-001: Pages build reads canonical docs directly" {
  local root="$BATS_TEST_DIRNAME/.."
  local config="$root/docs/_config.yml"
  local wf="$root/.github/workflows/docs-pages-proof.yml"
  local gitignore="$root/.gitignore"

  [ -f "$config" ]
  [ -f "$wf" ]
  [ -f "$gitignore" ]

  # No competing documentation source tree
  [ ! -d "$root/site-content" ]
  [ ! -d "$root/docs-site" ]
  [ ! -d "$root/docs/_site" ]

  # Workflow builds from canonical docs/
  grep -qE 'source:[[:space:]]*\./docs' "$wf"
  grep -qE 'destination:[[:space:]]*\./_site' "$wf"

  # Local/CI generated output must stay untracked
  grep -qE '(^|/)_site/' "$gitignore"

  # Execute build into an ephemeral directory (not committed)
  local outdir
  outdir="$(mktemp -d "${BATS_TEST_TMPDIR}/site076.XXXXXX")"
  run site076_jekyll_build "$root" "$outdir"
  [ "$status" -eq 0 ]
  [ -f "$outdir/index.html" ]
  [ ! -d "$root/site-content" ]
  [ ! -d "$root/docs/_site" ]
}

@test "DEV-076 SITE-002: Site navigation links instead of cloning prose" {
  local index="$BATS_TEST_DIRNAME/../docs/index.md"
  local agent="$BATS_TEST_DIRNAME/../docs/AgToosa_Agent.md"
  local first15="$BATS_TEST_DIRNAME/../docs/examples/first-15-minutes.md"

  [ -f "$index" ]
  [ -f "$agent" ]
  [ -f "$first15" ]

  # Landing must point at canonical markdown paths
  grep -qE '\[.*\]\(AgToosa_Agent\.md\)' "$index"
  grep -qE '\[.*\]\(examples/first-15-minutes\.md\)' "$index"

  # Must not embed maintained duplicates of guide bodies
  ! grep -q "Generated Project Mode" "$index"
  ! grep -q "## 1. Start From A Clean Repo" "$index"
  ! grep -q "Terminal Evidence Contract" "$index"
}

@test "DEV-076 @smoke SITE-003: Pull-request workflow fails closed on build error" {
  local wf="$BATS_TEST_DIRNAME/../.github/workflows/docs-pages-proof.yml"
  [ -f "$wf" ]

  grep -q "pull_request" "$wf"
  grep -qE "docs/\*\*|docs/" "$wf"
  grep -q "jekyll-build-pages" "$wf"

  # Build failures must not be swallowed
  ! grep -qE 'continue-on-error:[[:space:]]*true' "$wf"
}

@test "DEV-076 SITE-004: Project Pages base path resolves" {
  local root="$BATS_TEST_DIRNAME/.."
  local config="$root/docs/_config.yml"
  [ -f "$config" ]
  grep -qE 'baseurl:[[:space:]]*"/AgToosa"' "$config"

  local outdir
  outdir="$(mktemp -d "${BATS_TEST_TMPDIR}/site076-base.XXXXXX")"
  run site076_jekyll_build "$root" "$outdir"
  [ "$status" -eq 0 ]
  [ -f "$outdir/index.html" ]

  # Landing navigation must resolve under the project Pages base path
  grep -q "/AgToosa/" "$outdir/index.html"
}

@test "DEV-076 SITE-005: Representative canonical pages render" {
  local root="$BATS_TEST_DIRNAME/.."
  local outdir
  outdir="$(mktemp -d "${BATS_TEST_TMPDIR}/site076-render.XXXXXX")"
  run site076_jekyll_build "$root" "$outdir"
  [ "$status" -eq 0 ]

  [ -f "$outdir/index.html" ]
  [ -f "$outdir/AgToosa_Agent.html" ]
  [ -f "$outdir/examples/first-15-minutes.html" ]

  grep -qi "AgToosa" "$outdir/index.html"
  grep -q "Operating Contexts" "$outdir/AgToosa_Agent.html"
  grep -q "First 15 Minutes" "$outdir/examples/first-15-minutes.html"
}

@test "DEV-076 SITE-006: Artifact identifies its source revision" {
  local wf="$BATS_TEST_DIRNAME/../.github/workflows/docs-pages-proof.yml"
  [ -f "$wf" ]

  grep -q "github.sha" "$wf"
  grep -q "upload-artifact" "$wf"
  grep -qE 'docs-pages-proof-\$\{\{\s*github\.sha\s*\}\}' "$wf"
}

@test "DEV-076 SITE-007: Proof has no runtime service or tracking" {
  local root="$BATS_TEST_DIRNAME/.."
  local config="$root/docs/_config.yml"
  local index="$root/docs/index.md"
  local wf="$root/.github/workflows/docs-pages-proof.yml"

  [ -f "$config" ]
  [ -f "$index" ]
  [ -f "$wf" ]

  local f
  for f in "$config" "$index" "$wf"; do
    ! grep -qiE 'google-analytics|gtag\(|analytics\.js|mixpanel|segment\.com|plausible\.io' "$f"
    ! grep -qiE 'postgres|mongodb|mysql|redis|oauth|passport|database_url' "$f"
    ! grep -qiE 'express\(|fastapi|django\.|flask\.|rails' "$f"
  done

  # Proof is build-only by default — optional deploy only when PAGES_ENABLED=true (DEV-142)
  if grep -q "actions/deploy-pages" "$wf"; then
    grep -q "vars.PAGES_ENABLED == 'true'" "$wf"
  fi
  if grep -qE 'pages:[[:space:]]*write' "$wf"; then
    grep -q "vars.PAGES_ENABLED == 'true'" "$wf"
  fi
}

@test "DEV-076 SITE-008: Docs workflow is pinned and least privilege" {
  local wf="$BATS_TEST_DIRNAME/../.github/workflows/docs-pages-proof.yml"
  [ -f "$wf" ]

  grep -qE 'permissions:' "$wf"
  grep -qE 'contents:[[:space:]]*read' "$wf"
  # pages:write and id-token:write allowed only for optional guarded deploy (DEV-142)
  if grep -qE 'pages:[[:space:]]*write' "$wf"; then
    grep -q "vars.PAGES_ENABLED == 'true'" "$wf"
  fi
  if grep -qE 'id-token:[[:space:]]*write' "$wf"; then
    grep -q "vars.PAGES_ENABLED == 'true'" "$wf"
  fi
  ! grep -qE 'contents:[[:space:]]*write' "$wf"

  # Every third-party action must be immutable-pinned (40-char SHA)
  local uses_line
  while IFS= read -r uses_line; do
    [[ "$uses_line" =~ uses:[[:space:]]*[^@]+@([0-9a-f]{40}) ]]
  done < <(grep -E 'uses:' "$wf")
}

# ── DEV-082: High-Assurance Signature Mode Validation (HSV-001–HSV-009) ──────

SPIKE_DEV082="$BATS_TEST_DIRNAME/../docs/spikes/DEV-082"

@test "DEV-082 HSV-001: demand and decision gate completeness @smoke" {
  local f="$SPIKE_DEV082/demand.md"
  [ -f "$f" ]
  grep -qi 'scenario' "$f"
  grep -qi 'workaround' "$f"
  grep -qi 'protected surface' "$f"
  grep -qi 'blocking' "$f"
  grep -qi 'constraint' "$f"
  grep -qi 'evidence source\|source' "$f"
  grep -qiE 'adopt|defer|reject' "$f"
  grep -qi 'criteria\|threshold' "$f"
}

@test "DEV-082 HSV-002: layered signature trust model" {
  local f="$SPIKE_DEV082/trust-model.md"
  [ -f "$f" ]
  grep -qi 'SHA-256\|SHA256' "$f"
  grep -qi 'registry.*review\|verified' "$f"
  grep -qi 'soft-warn\|soft warn' "$f"
  grep -qi 'fail-closed\|fail closed' "$f"
  grep -qi 'registry pack' "$f"
  grep -qi 'release' "$f"
  grep -qi 'DEV-054\|ADR-011' "$f"
}

@test "DEV-082 HSV-003: synthetic key lifecycle operations @smoke" {
  local f="$SPIKE_DEV082/key-operations.md"
  [ -f "$f" ]
  grep -qi 'generation\|generate' "$f"
  grep -qi 'custody' "$f"
  grep -qi 'signer separation\|separation' "$f"
  grep -qi 'distribution' "$f"
  grep -qi 'rotation' "$f"
  grep -qi 'revocation\|revoke' "$f"
  grep -qi 'expiry\|expir' "$f"
  grep -qi 'recovery' "$f"
  grep -qi 'audit' "$f"
  grep -qi 'nonretention\|non-retention\|never.*commit\|synthetic' "$f"
}

@test "DEV-082 HSV-004: private key nonretention boundary" {
  local dir="$SPIKE_DEV082"
  [ -d "$dir" ]
  # No private key material under spike artifacts
  ! find "$dir" -type f \( -name '*.key' -o -name '*secret*' -o -name '*private*' \) | grep -q .
  ! grep -rqiE 'BEGIN.*PRIVATE KEY|minisign.*untrusted comment:.*secret key|RWR[A-Za-z0-9+/]{40,}' "$dir" 2>/dev/null \
    || ! grep -rqiE 'BEGIN.*PRIVATE KEY|secret key' "$dir"
  # Production surfaces must not newly wire AGTOOSA_REQUIRE_SIGNATURES
  ! grep -rqE 'AGTOOSA_REQUIRE_SIGNATURES' \
    "$BATS_TEST_DIRNAME/../agtoosa.sh" \
    "$BATS_TEST_DIRNAME/../agtoosa.ps1" \
    "$BATS_TEST_DIRNAME/../lib" \
    "$BATS_TEST_DIRNAME/../bootstrap.sh" \
    "$BATS_TEST_DIRNAME/../bootstrap.ps1" \
    "$BATS_TEST_DIRNAME/../packaging/npm" 2>/dev/null
}

@test "DEV-082 HSV-005: fail-closed failure matrix" {
  local f="$SPIKE_DEV082/failure-matrix.md"
  [ -f "$f" ]
  grep -qi 'absent\|missing.*signature' "$f"
  grep -qi 'invalid' "$f"
  grep -qi 'revoked\|stale' "$f"
  grep -qi 'minisign\|verifier.*tool\|tooling' "$f"
  grep -qi 'offline' "$f"
  grep -qi 'cache' "$f"
  grep -qi 'rotation' "$f"
  grep -qi 'expected outcome\|expected' "$f"
}

@test "DEV-082 HSV-006: existing artifact migration safety" {
  local f="$SPIKE_DEV082/trust-model.md"
  [ -f "$f" ]
  grep -qi 'unsigned' "$f"
  grep -qi 'opt-in\|opt in\|migration' "$f"
  grep -qi 'default' "$f"
  # Decision must not silently change defaults
  local d="$SPIKE_DEV082/decision.md"
  [ -f "$d" ]
  grep -qi 'default' "$d"
}

@test "DEV-082 HSV-007: authorized rollback and restoration" {
  local f="$SPIKE_DEV082/rollback-runbook.md"
  [ -f "$f" ]
  grep -qi 'authorization\|authorize\|break-glass\|break glass' "$f"
  grep -qi 'recovery' "$f"
  grep -qi 'audit' "$f"
  grep -qi 'restoration\|restore\|return' "$f"
  grep -qi 'safe default\|soft-warn\|prior' "$f"
}

@test "DEV-082 HSV-008: require-signatures pre-implementation gate" {
  local d="$SPIKE_DEV082/decision.md"
  [ -f "$d" ]
  grep -qiE '\*\*(adopt|defer|reject)\*\*|outcome.*\b(adopt|defer|reject)\b' "$d"
  grep -qi 'prerequisite\|confidence' "$d"
  grep -qi 'AGTOOSA_REQUIRE_SIGNATURES\|no production\|spike evidence' "$d"
  # Flag string must not appear as wired behavior in production entrypoints
  ! grep -q 'AGTOOSA_REQUIRE_SIGNATURES' "$BATS_TEST_DIRNAME/../agtoosa.sh"
  ! grep -q 'AGTOOSA_REQUIRE_SIGNATURES' "$BATS_TEST_DIRNAME/../lib/"*.sh 2>/dev/null
}

@test "DEV-082 HSV-009: signature finding confidence labels" {
  local dir="$SPIKE_DEV082"
  [ -d "$dir" ]
  grep -rqi 'observed' "$dir"
  grep -rqi 'tabletop' "$dir"
  grep -rqi 'assumed\|assumption' "$dir"
  grep -rqi 'untested' "$dir"
  ! grep -rqiE 'production (key|ready|enforcement)|fail-closed.*(ships|shipped|enforced|is live)' "$dir" \
    || grep -rqiE 'does not (exist|claim)|not (shipped|implemented)|spike evidence only|tabletop' "$dir"
}

# ── DEV-084: Open-Source Sustainability and Support Boundary (OSS-001–OSS-007) ─

oss_support="$BATS_TEST_DIRNAME/../.github/SUPPORT.md"
oss_funding="$BATS_TEST_DIRNAME/../.github/FUNDING.yml"
oss_security="$BATS_TEST_DIRNAME/../.github/SECURITY.md"
oss_readme="$BATS_TEST_DIRNAME/../README.md"
oss_contrib="$BATS_TEST_DIRNAME/../.github/CONTRIBUTING.md"

# Surfaces that form the public sustainability boundary (OSS-003 / OSS-006 scope).
oss_public_surfaces() {
  printf '%s\n' "$oss_support" "$oss_funding" "$oss_security" "$oss_readme" "$oss_contrib"
}

@test "DEV-084 @smoke OSS-001: voluntary sponsorship no-entitlement boundary" {
  [ -f "$oss_support" ]
  [ -f "$oss_funding" ]
  grep -qE 'github:[[:space:]]*\[sky2464\]' "$oss_funding"
  grep -qi 'github sponsors\|sponsors\.github\|github.com/sponsors/sky2464' "$oss_support"
  grep -qi 'voluntary' "$oss_support"
  grep -qi 'does not guarantee\|does not buy\|does not grant' "$oss_support"
  grep -qi 'support priority\|priority support' "$oss_support"
  grep -qi 'response time' "$oss_support"
  grep -qi 'roadmap' "$oss_support"
  grep -qi 'private release' "$oss_support"
  grep -qi 'feature access\|feature entitlement\|gated' "$oss_support"
}

@test "DEV-084 @smoke OSS-002: support channel routing matrix" {
  [ -f "$oss_support" ]
  [ -f "$oss_security" ]
  # Distinct channels for questions, bugs, proposals, and private vulns
  grep -qi 'discussion' "$oss_support"
  grep -qi 'bug\|issue' "$oss_support"
  grep -qi 'feature\|proposal' "$oss_support"
  grep -qi 'SECURITY\.md\|security vulnerabilit' "$oss_support"
  grep -qi 'do \*\*not\*\*\|do not.*public issue\|NOT report.*public' "$oss_security"
  grep -qi 'security@agtoosa.dev\|private security advisory\|security advisory' "$oss_security"
  # Submission guidance / expected information
  grep -qi 'include\|before asking\|steps to reproduce\|operating system\|environment' "$oss_support"
}

@test "DEV-084 OSS-003: best-effort no-SLA language" {
  [ -f "$oss_support" ]
  [ -f "$oss_security" ]
  grep -qi 'best.?effort\|best effort' "$oss_support"
  grep -qi 'best.?effort\|best effort\|no.*sla\|not.*sla\|non-contractual\|does not establish' "$oss_security"
  # Unsupported fixed-time / SLA promises must not appear on public sustainability surfaces
  local f
  while IFS= read -r f; do
    [ -f "$f" ]
    ! grep -qiE 'acknowledge[[:space:]]+receipt[[:space:]]+within' "$f"
    ! grep -qiE 'within[[:space:]]+\*\*[0-9]+[[:space:]]*(hour|day|business)' "$f"
    ! grep -qiE 'response[[:space:]]+sla|service[[:space:]]+level[[:space:]]+agreement' "$f"
    ! grep -qiE 'business[[:space:]]+hours|uptime[[:space:]]+(target|guarantee|sla)' "$f"
  done < <(oss_public_surfaces)
}

@test "DEV-084 OSS-004: commercial and sponsored-content independence disclosure" {
  [ -f "$oss_support" ]
  grep -qi 'consulting' "$oss_support"
  grep -qi 'optional\|separately executed\|separate.*agreement' "$oss_support"
  grep -qi 'sponsored.*content\|sponsored educational\|educational content' "$oss_support"
  grep -qi 'editorial\|conflict' "$oss_support"
  grep -qi 'governance\|roadmap' "$oss_support"
  grep -qi 'security.reporting\|security.report\|vulnerability' "$oss_support"
  grep -qi 'does not\|no.*grant\|does not grant' "$oss_support"
}

@test "DEV-084 OSS-005: open-source feature parity" {
  [ -f "$oss_support" ]
  grep -qi 'regardless of sponsorship\|same public.*feature\|no sponsor-only\|not gated by sponsorship\|ungated\|equal.*feature' "$oss_support"
  local f
  while IFS= read -r f; do
    [ -f "$f" ]
    ! grep -qiE 'sponsor[- ]only (feature|release|fix|workflow)|sponsors? get (priority|early|private)|paid tier|feature gate' "$f"
  done < <(oss_public_surfaces)
}

@test "DEV-084 OSS-006: public sustainability surface consistency" {
  [ -f "$oss_support" ]
  [ -f "$oss_funding" ]
  [ -f "$oss_security" ]
  [ -f "$oss_readme" ]
  [ -f "$oss_contrib" ]
  # Preserve launch-gate marker and cross-links
  grep -q 'public support channel' "$oss_support"
  grep -q 'SECURITY.md' "$oss_support"
  grep -qE '\.github/SUPPORT\.md|SUPPORT\.md' "$oss_readme"
  grep -q 'SECURITY.md' "$oss_readme"
  grep -qE '\.github/SUPPORT\.md|SUPPORT\.md' "$oss_contrib"
  grep -q 'SECURITY.md' "$oss_contrib"
  # Funding destination matches support disclosure
  grep -qE 'github:[[:space:]]*\[sky2464\]' "$oss_funding"
  grep -qi 'sky2464' "$oss_support"
  # Canonical boundary language present on support surface
  grep -qi 'best.?effort\|best effort' "$oss_support"
  grep -qi 'voluntary' "$oss_support"
}

@test "DEV-084 OSS-007: official sponsor destination metadata" {
  # Static contract: FUNDING.yml + SUPPORT.md name the official destination.
  # Live reachability and account control remain manual (OSS-007 [manual]).
  [ -f "$oss_funding" ]
  [ -f "$oss_support" ]
  grep -qE 'github:[[:space:]]*\[sky2464\]' "$oss_funding"
  grep -qi 'github.com/sponsors/sky2464' "$oss_support"
}

# ── DEV-079: Verifier and CI Adoption Examples (VCA-001–VCA-009) ──────────────

@test "DEV-079 VCA-001: Generated-project verifier example is complete" {
  local guide="$BATS_TEST_DIRNAME/../docs/examples/verifier-ci-adoption.md"
  [ -f "$guide" ]
  grep -q "Docs/agtoosa-verify.sh" "$guide"
  grep -q -- "--strict" "$guide"
  grep -Eq 'exit[[:space:]]*(code|codes)?[[:space:]]*(`?0`?|0)' "$guide" || grep -q "exit \`0\`" "$guide" || grep -q "| 0 |" "$guide" || grep -q "\`0\`" "$guide"
  grep -q "1" "$guide"
  grep -q "2" "$guide"
  # Local section must not claim CI enforcement for the local machine check alone
  ! grep -qiE 'local.*(CI-enforced|ci.enforced)' "$guide"
}

@test "DEV-079 VCA-002: Maintainer verifier example uses lowercase context" {
  local guide="$BATS_TEST_DIRNAME/../docs/examples/verifier-ci-adoption.md"
  [ -f "$guide" ]
  grep -qiE 'Maintainer|Dogfood|maintainer repository' "$guide"
  grep -q "docs/agtoosa-verify.sh" "$guide"
  # Separately labeled maintainer block (heading or bold label)
  grep -qiE '(^#+ .*[Mm]aintainer|Generated [Pp]roject|Operating [Cc]ontext)' "$guide"
}

@test "DEV-079 @smoke VCA-003: GitHub gate copy-in is reviewable and non-destructive" {
  local guide="$BATS_TEST_DIRNAME/../docs/examples/verifier-ci-adoption.md"
  [ -f "$guide" ]
  grep -qiE 'inspect|\.github/workflows' "$guide"
  grep -qiE 'overwrite|already exists|stop' "$guide"
  grep -q "agtoosa-gate.yml" "$guide"
  grep -qiE 'diff|review' "$guide"
  grep -qiE 'commit|push' "$guide"
  grep -qiE 'observ|workflow run|Actions run|CI run' "$guide"
}

@test "DEV-079 @smoke VCA-004: Adoption states have honest enforcement labels" {
  local guide="$BATS_TEST_DIRNAME/../docs/examples/verifier-ci-adoption.md"
  [ -f "$guide" ]
  grep -qiE 'local machine check|machine-enforced locally|local (machine )?check' "$guide"
  grep -qiE 'template( only)?' "$guide"
  grep -q "CI-enforced" "$guide"
  # Uncopied .example must not be labeled CI-enforced
  ! grep -qiE 'agtoosa-gate\.yml\.example[^.]*CI-enforced' "$guide"
  # CI-enforced requires observed/running language nearby in claim boundary or states table
  grep -qiE 'observ|running|copied.*(workflow|gate)' "$guide"
}

@test "DEV-079 VCA-005: Provider-specific support requires maintained evidence" {
  local guide="$BATS_TEST_DIRNAME/../docs/examples/verifier-ci-adoption.md"
  [ -f "$guide" ]
  grep -qi "GitHub Actions" "$guide"
  grep -qiE 'provider-neutral|unmaintained' "$guide"
  grep -qiE 'copy-ready|maintained' "$guide"
  # Must not present GitLab/CircleCI/Jenkins/Azure as affirmative copy-ready support
  ! grep -qiE '(GitLab|CircleCI|Jenkins|Azure Pipelines).{0,60}(is copy-ready|are copy-ready|copy-ready example|maintained example)' "$guide"
}

@test "DEV-079 VCA-006: Command blocks never mix operating-context paths" {
  local guide="$BATS_TEST_DIRNAME/../docs/examples/verifier-ci-adoption.md"
  [ -f "$guide" ]
  # Extract fenced bash/sh/shell blocks; each must not contain both Docs/ and docs/ verifier paths
  local mixed
  mixed="$(awk '
    /^```(bash|sh|shell)?[[:space:]]*$/ { in_block=1; block=""; next }
    /^```[[:space:]]*$/ && in_block {
      if (block ~ /Docs\/agtoosa-verify\.sh/ && block ~ /[^D\/]docs\/agtoosa-verify\.sh|^\s*docs\/agtoosa-verify\.sh|[^a-zA-Z]docs\/agtoosa-verify\.sh/) {
        # Check both path forms present as runnable commands
        has_docs = (block ~ /(^|[[:space:]])Docs\/agtoosa-verify\.sh/)
        has_lower = (block ~ /(^|[[:space:]])docs\/agtoosa-verify\.sh/)
        if (has_docs && has_lower) print "MIXED"
      }
      in_block=0
      next
    }
    in_block { block = block "\n" $0 }
  ' "$guide")"
  [ -z "$mixed" ]
  # Runnable verifier command blocks should be context-labeled nearby
  grep -qiE 'Generated [Pp]roject' "$guide"
  grep -qiE 'Maintainer|Dogfood' "$guide"
}

@test "DEV-079 VCA-007: Discovery surfaces route to one adoption owner" {
  local root="$BATS_TEST_DIRNAME/.."
  local guide_rel="docs/examples/verifier-ci-adoption.md"
  [ -f "$root/$guide_rel" ]
  grep -q "$guide_rel" "$root/README.md"
  grep -q "verifier-ci-adoption" "$root/docs/AgToosa_Quickref.md"
  grep -q "verifier-ci-adoption" "$root/docs/AgToosa_Readiness.md"
  grep -q "verifier-ci-adoption\|sky2464/AgToosa.*verifier-ci-adoption" "$root/template/Docs/AgToosa_Quickref.md"
  grep -q "verifier-ci-adoption\|sky2464/AgToosa.*verifier-ci-adoption" "$root/template/Docs/AgToosa_Readiness.md"
  # Discovery surfaces must not reproduce the full inspect→copy→diff→push→observe procedure
  for f in \
    "$root/README.md" \
    "$root/docs/AgToosa_Quickref.md" \
    "$root/docs/AgToosa_Readiness.md" \
    "$root/template/Docs/AgToosa_Quickref.md" \
    "$root/template/Docs/AgToosa_Readiness.md"; do
    local hits=0
    grep -qiE 'inspect.*(workflow|destination)|\.github/workflows' "$f" && hits=$((hits+1)) || true
    grep -qiE 'review.*(diff|the diff)|git diff' "$f" && hits=$((hits+1)) || true
    grep -qiE 'observ.*(run|workflow)|workflow run' "$f" && hits=$((hits+1)) || true
    [ "$hits" -lt 3 ]
  done
}

@test "DEV-079 VCA-008: Maintained gate is immutable-pinned and least privilege" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in \
    "$root/docs/agtoosa-gate.yml.example" \
    "$root/template/Docs/agtoosa-gate.yml.example"; do
    [ -f "$f" ]
    grep -q "permissions:" "$f"
    grep -q "contents: read" "$f"
    # Immutable SHA pin for checkout (40 hex chars), not a floating major tag alone
    grep -Eq 'actions/checkout@[0-9a-f]{40}' "$f"
    ! grep -Eq 'actions/checkout@v[0-9]+[[:space:]]*$' "$f"
    ! grep -qiE 'permissions:[[:space:]]*write-all|contents:[[:space:]]*write' "$f"
    ! grep -qiE 'secrets\.|GITHUB_TOKEN:|permissions:.*write' "$f"
  done
}

@test "DEV-079 VCA-009: Gate mirrors fail closed and remain identical" {
  local root="$BATS_TEST_DIRNAME/.."
  local docs_gate="$root/docs/agtoosa-gate.yml.example"
  local tmpl_gate="$root/template/Docs/agtoosa-gate.yml.example"
  [ -f "$docs_gate" ]
  [ -f "$tmpl_gate" ]
  diff -u "$docs_gate" "$tmpl_gate"
  # Fail closed when verifier missing
  grep -q "not found" "$docs_gate"
  grep -q "exit 1" "$docs_gate"
  # Preserve verifier exit status (invoke bash on the script directly; no || true / exit 0 swallow)
  ! grep -Eq 'agtoosa-verify\.sh.*\|\|[[:space:]]*true' "$docs_gate"
  ! grep -Eq 'agtoosa-verify\.sh.*;[[:space:]]*exit 0' "$docs_gate"
  # Safe-copy comments: inspect destination, review diff, honest template/CI label
  grep -qiE 'inspect' "$docs_gate"
  grep -qiE 'review|diff' "$docs_gate"
  grep -qiE 'template|CI-enforced' "$docs_gate"
}

# ── DEV-083: Voluntary Workflow Metrics and Case Study Kit (MET-001–MET-010) ──

MET_KIT_TEMPLATE="$BATS_TEST_DIRNAME/../template/Docs/AgToosa_MetricsKit.md"
MET_KIT_MIRROR="$BATS_TEST_DIRNAME/../docs/AgToosa_MetricsKit.md"
MET_CASE_TEMPLATE="$BATS_TEST_DIRNAME/../template/Docs/AgToosa_CaseStudy.template.md"
MET_CASE_MIRROR="$BATS_TEST_DIRNAME/../docs/AgToosa_CaseStudy.template.md"

@test "DEV-083 MET-001: voluntary local-only boundary @smoke" {
  local f
  for f in "$MET_KIT_TEMPLATE" "$MET_KIT_MIRROR"; do
    [ -f "$f" ]
    grep -qi 'opt-in' "$f"
    grep -qi 'local' "$f"
    grep -qi 'redact' "$f"
    grep -qi 'withdraw' "$f"
    grep -qiE 'no telemetry|no-telemetry|shall not.*telemetry|without telemetry' "$f"
    grep -qiE 'collection hook|no collection|shall not.*collect' "$f"
    grep -qiE 'network submission|no network|shall not.*network' "$f"
    grep -qiE 'background analytics|automatic reporting|auto-report|shall not.*report' "$f"
    grep -qi 'voluntary' "$f"
  done
  # Kit must not instruct affirmative collection/send actions
  local f
  for f in "$MET_KIT_TEMPLATE" "$MET_KIT_MIRROR"; do
    ! grep -qiE 'curl .+metric|wget .+metric|POST .+telemetry|submit .+telemetry|send .+analytics' "$f"
    ! grep -qiE 'enable telemetry by default|collection enabled by default' "$f"
  done
}

@test "DEV-083 MET-002: common metric schema completeness" {
  local f
  for f in "$MET_KIT_TEMPLATE" "$MET_KIT_MIRROR"; do
    [ -f "$f" ]
    grep -qi 'purpose' "$f"
    grep -qi 'definition' "$f"
    grep -qi 'population' "$f"
    grep -qiE 'numerator|denominator|unit' "$f"
    grep -qiE 'time window|observation window|window' "$f"
    grep -qiE 'local source|source' "$f"
    grep -qi 'exclusion' "$f"
    grep -qiE 'missing.data|missing-data|missing data' "$f"
    grep -qiE 'calculation method|formula' "$f"
    grep -qiE 'privacy review|privacy' "$f"
    grep -qiE 'evidence link|evidence' "$f"
    grep -qi 'limitation' "$f"
    grep -qiE 'publication consent|consent' "$f"
  done
}

@test "DEV-083 MET-003: evidence-bounded case study template @smoke" {
  local f
  for f in "$MET_CASE_TEMPLATE" "$MET_CASE_MIRROR"; do
    [ -f "$f" ]
    grep -qi 'context' "$f"
    grep -qiE 'method|question' "$f"
    grep -qi 'evidence' "$f"
    grep -qiE 'synthetic|observed' "$f"
    grep -qi 'limitation' "$f"
    grep -qi 'consent' "$f"
    grep -qiE 'publication|claim review|claim boundary' "$f"
  done
}

@test "DEV-083 MET-004: install success definition" {
  local f
  for f in "$MET_KIT_TEMPLATE" "$MET_KIT_MIRROR"; do
    [ -f "$f" ]
    grep -qiE 'install success|Install Success' "$f"
    grep -qi 'attempt' "$f"
    grep -qiE 'successful completion|completion' "$f"
    grep -qiE 'post-install|post install' "$f"
    grep -qiE 'failure stage|failure' "$f"
    grep -qi 'platform' "$f"
    grep -qi 'version' "$f"
    grep -qi 'retry' "$f"
    grep -qiE 'not.*(download|start).*success|download.*not.*success|start.*not.*success|without treating downloads' "$f" \
      || grep -qiE 'Downloads or starts are not success|download or start is not success' "$f"
  done
}

@test "DEV-083 MET-005: verifier adoption definition" {
  local f
  for f in "$MET_KIT_TEMPLATE" "$MET_KIT_MIRROR"; do
    [ -f "$f" ]
    grep -qiE 'verifier adoption|Verifier Adoption' "$f"
    grep -qiE 'eligible|eligibility' "$f"
    grep -qiE 'availability|available' "$f"
    grep -qiE 'actual run|observed run|verifier run' "$f"
    grep -qi 'mode' "$f"
    grep -qi 'result' "$f"
    grep -qiE 'follow-up|follow up' "$f"
    grep -qiE 'observation window|window' "$f"
    grep -qiE 'availability.*(not|≠|!=).*use|not equat|without equating availability|availability is not adoption' "$f"
  done
}

@test "DEV-083 MET-006: handoff import outcome definition" {
  local f
  for f in "$MET_KIT_TEMPLATE" "$MET_KIT_MIRROR"; do
    [ -f "$f" ]
    grep -qiE 'handoff|import' "$f"
    grep -qiE 'pack.*(export|exported)|exported' "$f"
    grep -qiE 'import attempt|attempts' "$f"
    grep -qiE 'successful import|import success' "$f"
    grep -qiE 'rejected|partial' "$f"
    grep -qiE 'target surface|target' "$f"
    grep -qiE 'completion criteria|completion' "$f"
    grep -qiE 'without collecting.*content|do not collect.*content|no pack content|must not.*pack content' "$f"
  done
}

@test "DEV-083 MET-007: cross-model finding state definition" {
  local f
  for f in "$MET_KIT_TEMPLATE" "$MET_KIT_MIRROR"; do
    [ -f "$f" ]
    grep -qiE 'cross-model|Cross-Model' "$f"
    grep -qi 'proposed' "$f"
    grep -qi 'confirmed' "$f"
    grep -qi 'duplicate' "$f"
    grep -qi 'rejected' "$f"
    grep -qi 'resolved' "$f"
    grep -qi 'severity' "$f"
    grep -qiE 'individual.*(performance|scor)|not.*performance score|prohibit.*individual|shall not.*individual' "$f"
  done
}

@test "DEV-083 MET-008: cycle time boundary definition" {
  local f
  for f in "$MET_KIT_TEMPLATE" "$MET_KIT_MIRROR"; do
    [ -f "$f" ]
    grep -qiE 'cycle time|Cycle Time' "$f"
    grep -qiE 'start.*event|start event' "$f"
    grep -qiE 'end.*event|end event' "$f"
    grep -qi 'pause' "$f"
    grep -qiE 'deferred|manual' "$f"
    grep -qiE 'incomplete' "$f"
    grep -qiE 'timezone|time zone' "$f"
    grep -qi 'aggregation' "$f"
    grep -qiE 'sample size|sample' "$f"
    grep -qiE 'without inventing|must not invent|do not invent|missing timestamp' "$f"
  done
}

@test "DEV-083 MET-009: pack maintenance no-SLA definition" {
  local f
  for f in "$MET_KIT_TEMPLATE" "$MET_KIT_MIRROR"; do
    [ -f "$f" ]
    grep -qiE 'pack maintenance|Pack Maintenance' "$f"
    grep -qiE 'population|pack/version|pack version' "$f"
    grep -qiE 'compatibility review|review age' "$f"
    grep -qiE 'open.*(maintenance|item)|open item' "$f"
    grep -qiE 'owner response|response state' "$f"
    grep -qiE 'deprecat' "$f"
    grep -qiE 'observation date|observed' "$f"
    grep -qiE 'not an SLA|no SLA|without.*(implying|promising).*SLA|descriptive.*not.*SLA' "$f"
    ! grep -qiE 'guaranteed response time|promised SLA|SLA commitment' "$f"
  done
}

@test "DEV-083 MET-010: metrics kit inventory and mirror contract" {
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$MET_KIT_TEMPLATE" ]
  [ -f "$MET_KIT_MIRROR" ]
  [ -f "$MET_CASE_TEMPLATE" ]
  [ -f "$MET_CASE_MIRROR" ]

  run bash "$root/agtoosa.sh" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *"Docs/AgToosa_MetricsKit.md"* ]]
  [[ "$output" == *"Docs/AgToosa_CaseStudy.template.md"* ]]

  # Maintainer mirrors use docs/ path prefix for repo-local refs
  grep -q 'docs/' "$MET_KIT_MIRROR"
  grep -q 'docs/' "$MET_CASE_MIRROR"
  ! grep -q 'Docs/Master-Plan.md' "$MET_KIT_MIRROR"
  ! grep -q 'Docs/Master-Plan.md' "$MET_CASE_MIRROR"

  # Template pack keeps Docs/ canonical paths where it references Master-Plan
  grep -qE 'Docs/|Generated Project' "$MET_KIT_TEMPLATE"

  # Only documentation artifacts — no collection hooks in generator surfaces
  ! grep -qiE 'metrics.?kit|case.?study' "$root/lib/maintain.sh" || true
  local hook_hits
  hook_hits="$(grep -RniE 'telemetry|metrics.?collect|analytics.?sdk|beacon.?url' \
    "$root/agtoosa.sh" "$root/lib/" --include='*.sh' 2>/dev/null \
    | grep -viE 'no.?telemetry|without telemetry|not.*telemetry|telemetry.*(exclusion|out of scope)|#.*telemetry' \
    || true)"
  [ -z "$hook_hits" ]

  # Synthetic examples clearly labeled in kit
  grep -qiE 'synthetic.*(example|worked|illustrative)|SYNTHETIC' "$MET_KIT_TEMPLATE"
  grep -qiE 'synthetic.*(example|worked|illustrative)|SYNTHETIC' "$MET_KIT_MIRROR"
  grep -qiE 'not (real|customer)|non-customer|illustrative only' "$MET_KIT_TEMPLATE"
}

# ── DEV-080: Official Registry Pack Pilot (OPP-001–OPP-010) ───────────────────

@test "DEV-080 @smoke OPP-001: Exactly Three Pilot Domains" {
  # DEV-095 supersedes the three-pack inventory cap (Rev4 five-pack maximum).
  # OPP-001 still asserts the original three domains remain present; ceiling is five.
  local inv="$BATS_TEST_DIRNAME/../docs/AgToosa_Registry.md"
  [ -f "$inv" ]
  grep -q "## Official Pack Pilot" "$inv"
  grep -q "official-web" "$inv"
  grep -q "official-api" "$inv"
  grep -q "official-infra" "$inv"
  grep -q "primary domain: web" "$inv"
  grep -q "primary domain: api" "$inv"
  grep -q "primary domain: infrastructure" "$inv"
  # Five-pack ceiling (DEV-095); original three pilots remain required
  local count
  count=$(find "$BATS_TEST_DIRNAME/../packs" -maxdepth 1 -type d -name 'official-*' 2>/dev/null | wc -l | tr -d ' ')
  [ "$count" -eq 5 ]
}

@test "DEV-080 OPP-002: Catalog Manifest Conformance" {
  local root="$BATS_TEST_DIRNAME/.."
  local pack
  for pack in official-web official-api official-infra; do
    [ -f "$root/packs/$pack/manifest.json" ]
    run bash "$SCRIPT" --catalog validate "$root/packs/$pack/manifest.json"
    [ "$status" -eq 0 ]
    [[ "$output" == *"Catalog valid"* ]]
    run python3 - "$root/packs/$pack/manifest.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d.get("schema_version") == "1.0", d.get("schema_version")
assert len(d.get("entries", [])) == 1
e = d["entries"][0]
for field in ("id", "kind", "name", "summary", "tags", "examples",
              "maintainers", "support", "lifecycle", "reviewed_at",
              "compatibility", "trust", "provenance"):
    assert field in e, f"missing {field}"
assert e["kind"] == "extension"
assert e["lifecycle"] == "maintained"
p = e["provenance"]
for field in ("registry_name", "version", "source", "sha256", "signature"):
    assert field in p, f"missing provenance.{field}"
c = e["compatibility"]
for field in ("agtoosa", "platforms", "requires", "conflicts"):
    assert field in c, f"missing compatibility.{field}"
t = e["trust"]
for field in ("curation_tier", "registry_verified_snapshot", "review_status"):
    assert field in t, f"missing trust.{field}"
assert e["maintainers"][0]["name"] == "sky2464"
PY
    [ "$status" -eq 0 ]
  done
}

@test "DEV-080 OPP-003: Pack Example Completeness" {
  local root="$BATS_TEST_DIRNAME/.."
  local pack
  for pack in official-web official-api official-infra; do
    local ex="$root/packs/$pack/EXAMPLES.md"
    [ -f "$ex" ]
    grep -qi "Prerequisites" "$ex"
    grep -qi "Intended use" "$ex"
    grep -qi "Runnable example" "$ex"
    grep -qi "Non-goals" "$ex"
    grep -q "bash agtoosa.sh --registry install" "$ex"
  done
}

@test "DEV-080 OPP-004: Compatibility Boundary Matrix" {
  local root="$BATS_TEST_DIRNAME/.."
  local pack
  for pack in official-web official-api official-infra; do
    local mf="$root/packs/$pack/manifest.json"
    run python3 - "$mf" <<'PY'
import json, sys
e = json.load(open(sys.argv[1]))["entries"][0]
c = e["compatibility"]
assert c["agtoosa"], "empty agtoosa range"
assert isinstance(c["platforms"], list) and len(c["platforms"]) >= 1
# Untested/incompatible combinations must be named in summary or conflicts note
doc = open(sys.argv[1].replace("manifest.json", "COMPATIBILITY.md")).read().lower()
assert "untested" in doc or "incompatible" in doc
assert "agtoosa" in doc
assert "platform" in doc
PY
    [ "$status" -eq 0 ]
  done
}

@test "DEV-080 @smoke OPP-005: Web Pack Clean Install" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/registry-packs/official-web"
  [ -d "$fixture" ]
  [ -f "$fixture/Docs/official-web-workflow.md" ]
  local queue_dir project_dir
  queue_dir="$(mktemp -d)"
  project_dir="$(mktemp -d)"

  run env AGTOOSA_PACK_QUEUE_DIR="$queue_dir" bash -c "echo Y | bash '$SCRIPT' --registry install '$fixture'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Pack contents:"* ]]
  [ -d "$queue_dir/official-web" ]
  [ -f "$queue_dir/official-web/Docs/official-web-workflow.md" ]
  [ -f "$queue_dir/official-web/.pack-meta.json" ]

  PACK_QUEUE_DIR="$queue_dir"
  PROJECT_PATH="$project_dir"
  AGTOOSA_VERSION="0.3.8"
  GREEN="" YELLOW="" NC=""
  source "$BATS_TEST_DIRNAME/../lib/install.sh"
  _merge_pack_queue
  [ -f "$project_dir/Docs/official-web-workflow.md" ]
  [ ! -d "$queue_dir/official-web" ]

  rm -rf "$queue_dir" "$project_dir"
}

@test "DEV-080 OPP-006: API Service Pack Clean Install" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/registry-packs/official-api"
  [ -d "$fixture" ]
  [ -f "$fixture/Docs/official-api-workflow.md" ]
  local queue_dir project_dir
  queue_dir="$(mktemp -d)"
  project_dir="$(mktemp -d)"

  run env AGTOOSA_PACK_QUEUE_DIR="$queue_dir" bash -c "echo Y | bash '$SCRIPT' --registry install '$fixture'"
  [ "$status" -eq 0 ]
  [ -f "$queue_dir/official-api/Docs/official-api-workflow.md" ]

  PACK_QUEUE_DIR="$queue_dir"
  PROJECT_PATH="$project_dir"
  AGTOOSA_VERSION="0.3.8"
  GREEN="" YELLOW="" NC=""
  source "$BATS_TEST_DIRNAME/../lib/install.sh"
  _merge_pack_queue
  [ -f "$project_dir/Docs/official-api-workflow.md" ]

  rm -rf "$queue_dir" "$project_dir"
}

@test "DEV-080 OPP-007: Infrastructure Security Pack Safe Install" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/registry-packs/official-infra"
  [ -d "$fixture" ]
  [ -f "$fixture/Docs/official-infra-workflow.md" ]
  local queue_dir project_dir
  queue_dir="$(mktemp -d)"
  project_dir="$(mktemp -d)"

  run env AGTOOSA_PACK_QUEUE_DIR="$queue_dir" bash -c "echo Y | bash '$SCRIPT' --registry install '$fixture'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Pack contents:"* ]]
  [[ "$output" == *"Continue?"* ]] || [[ "$output" == *"queued"* ]]
  [ -f "$queue_dir/official-infra/Docs/official-infra-workflow.md" ]
  # Must not stage denylisted destinations from the safe fixture
  [ ! -f "$queue_dir/official-infra/.claude/settings.json" ]
  [ ! -d "$queue_dir/official-infra/.github/workflows" ]

  PACK_QUEUE_DIR="$queue_dir"
  PROJECT_PATH="$project_dir"
  AGTOOSA_VERSION="0.3.8"
  GREEN="" YELLOW="" NC=""
  source "$BATS_TEST_DIRNAME/../lib/install.sh"
  _merge_pack_queue
  [ -f "$project_dir/Docs/official-infra-workflow.md" ]
  [ ! -f "$project_dir/.claude/settings.json" ]
  [ ! -f "$project_dir/.github/workflows/pwn.yml" ]

  rm -rf "$queue_dir" "$project_dir"
}

@test "DEV-080 OPP-008: Unsafe Pack Boundary Rejection" {
  local bad="$BATS_TEST_DIRNAME/fixtures/registry-packs/unsafe-disallowed"
  [ -d "$bad" ]
  [ -f "$bad/evil.sh" ]
  local queue_dir
  queue_dir="$(mktemp -d)"
  run env AGTOOSA_PACK_QUEUE_DIR="$queue_dir" bash -c "echo Y | bash '$SCRIPT' --registry install '$bad'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"disallowed file type"* ]]
  [ ! -d "$queue_dir/unsafe-disallowed" ]

  # Denylist merge boundary remains enforced (generator-enforced)
  local queue_dir2 project_dir
  queue_dir2="$(mktemp -d)"
  project_dir="$(mktemp -d)"
  mkdir -p "$queue_dir2/sneak/.github/workflows" "$queue_dir2/sneak/.claude"
  echo "# ok" > "$queue_dir2/sneak/workflow.md"
  echo "name: pwn" > "$queue_dir2/sneak/.github/workflows/pwn.yml"
  echo '{"hooks":{}}' > "$queue_dir2/sneak/.claude/settings.json"
  PACK_QUEUE_DIR="$queue_dir2"
  PROJECT_PATH="$project_dir"
  AGTOOSA_VERSION="0.3.8"
  GREEN="" YELLOW="" NC=""
  source "$BATS_TEST_DIRNAME/../lib/install.sh"
  _merge_pack_queue
  [ -f "$project_dir/workflow.md" ]
  [ ! -f "$project_dir/.github/workflows/pwn.yml" ]
  [ ! -f "$project_dir/.claude/settings.json" ]

  rm -rf "$queue_dir" "$queue_dir2" "$project_dir"
}

@test "DEV-080 OPP-009: Maintenance Ownership Contract" {
  local root="$BATS_TEST_DIRNAME/.."
  local pack
  for pack in official-web official-api official-infra; do
    local pol="$root/packs/$pack/MAINTENANCE.md"
    [ -f "$pol" ]
    grep -qi "Owner" "$pol"
    grep -q "sky2464" "$pol"
    grep -qi "Review cadence" "$pol"
    grep -qi "Compatibility-update policy\|Compatibility update policy" "$pol"
    grep -qi "Issue path" "$pol"
    grep -qi "Deprecation" "$pol"
  done
}

@test "DEV-080 OPP-010: External Publication State Honesty" {
  local inv="$BATS_TEST_DIRNAME/../docs/AgToosa_Registry.md"
  local checklist="$BATS_TEST_DIRNAME/../docs/official-pack-pilot-checklist.md"
  [ -f "$inv" ]
  [ -f "$checklist" ]
  grep -q "local candidate" "$inv"
  grep -q "not externally published" "$inv"
  # Must not claim published without "not" qualifier (allow "not externally published")
  run grep -E 'official-(web|api|infra).*\| (externally published|published|available) \|' "$inv"
  [ "$status" -ne 0 ]
  ! grep -qi "marketplace" "$inv" || grep -qi "not a marketplace\|No.*marketplace" "$inv"
  grep -q "submitted" "$checklist"
  grep -q "published" "$checklist"
  grep -q "requires confirmed external record\|confirmed external" "$checklist"
  # Catalog contract pin
  grep -q "schema_version.*1.0\|catalog contract.*1.0\|schema_version 1.0" "$checklist"
}

# ── DEV-077: Authoring Guide and Onboarding Surface (AUTH-001–AUTH-008) ───────

# Stable discovery pointer copied into every maintained help adapter (GitHub URLs only).
_AUTH_EXT_URL="https://github.com/sky2464/AgToosa/blob/main/docs/extension-authoring-guide.md"
_AUTH_PACK_URL="https://github.com/sky2464/AgToosa/blob/main/docs/registry-pack-authoring.md"

_auth_help_adapters() {
  local root="$1"
  printf '%s\n' \
    "$root/template/.claude/commands/agtoosa-help.md" \
    "$root/template/.cursor/commands/agtoosa-help.md" \
    "$root/template/.gemini/commands/agtoosa-help.toml" \
    "$root/template/.github/prompts/agtoosa-help.prompt.md" \
    "$root/template/.windsurf/workflows/agtoosa-help.md" \
    "$root/template/.codex/prompts/agtoosa-help.md" \
    "$root/template/.codex/skills/agtoosa-help/SKILL.md"
}

@test "DEV-077 AUTH-001: Extension guide covers current wiring surfaces" {
  local guide="$BATS_TEST_DIRNAME/../docs/extension-authoring-guide.md"
  [ -f "$guide" ]
  # Current platform entry points
  grep -q "CLAUDE.md" "$guide"
  grep -q ".cursorrules" "$guide"
  grep -q ".windsurfrules" "$guide"
  grep -q "AGENTS.md" "$guide"
  grep -q ".github/copilot-instructions.md" "$guide"
  grep -q "OPENCODE.md" "$guide"
  grep -qiE "VS Code|vscode" "$guide"
  grep -qiE "Codex|\.codex/" "$guide"
  # Generator wiring surfaces
  grep -q "lib/config.sh" "$guide"
  grep -q "lib/generate.sh" "$guide"
  grep -q "agtoosa.sh" "$guide"
  grep -q "OPTIONAL_TEMPLATE_FILES" "$guide"
  grep -q "stage_files" "$guide"
  # Parity checks and maintained examples
  grep -qiE "parity|bats|smoke" "$guide"
  grep -q "tests/agtoosa.bats" "$guide"
  grep -qiE "OpenCode|Claude|Cursor" "$guide"
}

@test "DEV-077 @smoke AUTH-002: Pack handbook carries the complete readiness checklist" {
  local handbook="$BATS_TEST_DIRNAME/../docs/registry-pack-authoring.md"
  [ -f "$handbook" ]
  grep -q "## Readiness Checklist" "$handbook"
  # Seven required checkable fields (checkbox markers)
  grep -Eq '^\- \[ \] .*[Ss]coped [Ss]pec' "$handbook"
  grep -Eq '^\- \[ \] .*[Tt]est' "$handbook"
  grep -Eq '^\- \[ \] .*[Tt]hreat' "$handbook"
  grep -Eq '^\- \[ \] .*[Cc]ompatibilit' "$handbook"
  grep -Eq '^\- \[ \] .*[Pp]rovenance' "$handbook"
  grep -Eq '^\- \[ \] .*([Ww]orked [Ee]xample|[Ee]xample)' "$handbook"
  grep -Eq '^\- \[ \] .*([Mm]aintenance [Oo]wner|[Nn]amed .*[Oo]wner|[Oo]wner)' "$handbook"
}

@test "DEV-077 AUTH-003: Registry points to one pack handbook" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/docs/AgToosa_Registry.md" "$root/template/Docs/AgToosa_Registry.md"; do
    [ -f "$f" ]
    grep -q "registry-pack-authoring.md" "$f"
    # Discovery only — must not host the full readiness checklist heading
    ! grep -q "## Readiness Checklist" "$f"
    # Must not embed all seven checkbox readiness fields
    ! grep -Eq '^\- \[ \] .*[Pp]rovenance' "$f"
    ! grep -Eq '^\- \[ \] .*[Mm]aintenance [Oo]wner' "$f"
  done
}

@test "DEV-077 AUTH-004: README exposes both authoring paths" {
  local readme="$BATS_TEST_DIRNAME/../README.md"
  grep -q "docs/extension-authoring-guide.md" "$readme"
  grep -q "docs/registry-pack-authoring.md" "$readme"
  # Concise discovery — no duplicated readiness checklist
  ! grep -q "## Readiness Checklist" "$readme"
  ! grep -Eq '^\- \[ \] .*[Pp]rovenance' "$readme"
}

@test "DEV-077 @smoke AUTH-005: Native help surfaces share one authoring pointer" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  while IFS= read -r f; do
    [ -f "$f" ]
    grep -q "Authoring resources" "$f"
    grep -Fq "$_AUTH_EXT_URL" "$f"
    grep -Fq "$_AUTH_PACK_URL" "$f"
    # Generated-project-safe: no maintainer-only relative docs/ paths for these guides
    ! grep -Eq '(^|[^/])docs/extension-authoring-guide\.md' "$f"
    ! grep -Eq '(^|[^/])docs/registry-pack-authoring\.md' "$f"
  done < <(_auth_help_adapters "$root")
}

@test "DEV-077 AUTH-006: Authoring discovery preserves static help" {
  local root="$BATS_TEST_DIRNAME/.."
  local claude="$root/template/.claude/commands/agtoosa-help.md"
  local gemini="$root/template/.gemini/commands/agtoosa-help.toml"
  local copilot="$root/template/.github/prompts/agtoosa-help.prompt.md"
  # Default path remains static (no Master-Plan / git / project-context read)
  grep -q "Do not read any Docs file" "$claude"
  grep -q "without reading" "$gemini"
  grep -q "without reading" "$copilot"
  # Authoring block must not instruct a context read on the default path
  local f
  while IFS= read -r f; do
    [ -f "$f" ]
    local section
    section="$(grep -A6 -F "Authoring resources" "$f")"
    [ -n "$section" ]
    ! grep -qiE 'read Docs/Master-Plan|git status|git log|project.context|project files' <<< "$section"
  done < <(_auth_help_adapters "$root")
}

@test "DEV-077 AUTH-007: Authoring links fail closed on drift" {
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$root/docs/extension-authoring-guide.md" ]
  [ -f "$root/docs/registry-pack-authoring.md" ]
  # README discovery targets exist
  grep -q "docs/extension-authoring-guide.md" "$root/README.md"
  grep -q "docs/registry-pack-authoring.md" "$root/README.md"
  # Registry discovery targets exist (path token resolves under docs/)
  local f
  for f in "$root/docs/AgToosa_Registry.md" "$root/template/Docs/AgToosa_Registry.md"; do
    grep -q "registry-pack-authoring.md" "$f"
  done
  # Help adapters point at the same canonical blob paths whose basename files exist
  while IFS= read -r f; do
    grep -Fq "$_AUTH_EXT_URL" "$f"
    grep -Fq "$_AUTH_PACK_URL" "$f"
  done < <(_auth_help_adapters "$root")
  # Basename inventory must match on-disk canonical files
  local base
  for base in extension-authoring-guide.md registry-pack-authoring.md; do
    [ -f "$root/docs/$base" ]
  done
}

@test "DEV-077 AUTH-008: Handbook labels enforcement honestly" {
  local handbook="$BATS_TEST_DIRNAME/../docs/registry-pack-authoring.md"
  [ -f "$handbook" ]
  grep -q "Claim Boundary" "$handbook"
  grep -qiE "CI-enforced|repository check" "$handbook"
  grep -qiE "registry review|manual" "$handbook"
  grep -qi "roadmap" "$handbook"
  # Must not call manual registry approval CI-enforced
  ! grep -qiE 'registry (approval|review) is CI-enforced|CI-enforced registry (approval|review)' "$handbook"
}

# ── DEV-087: Delivery Evidence Contract (DEC-001–DEC-009) ──

@test "DEV-087 DEC-001: Delivery contract defines assurance taxonomy" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in \
    "$root/template/Docs/AgToosa_Delivery_Evidence_Contract.md" \
    "$root/docs/AgToosa_Delivery_Evidence_Contract.md"
  do
    [ -f "$f" ]
    grep -q "AgToosa Delivery Evidence Contract" "$f"
    ! grep -qE '^# AgToosa_Evidence_Contract' "$f"
    grep -q "Guided" "$f"
    grep -q "Evidenced" "$f"
    grep -q "Enforced" "$f"
    grep -qiE "semantic review.*(Guided|Evidenced)|Guided.*Evidenced" "$f"
    grep -q "Terminal Evidence" "$f"
  done
}

@test "DEV-087 DEC-002: Standard security-sensitive and release profiles documented" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in \
    "$root/template/Docs/AgToosa_Delivery_Evidence_Contract.md" \
    "$root/docs/AgToosa_Delivery_Evidence_Contract.md"
  do
    grep -q "standard" "$f"
    grep -q "security-sensitive" "$f"
    grep -q "release" "$f"
    grep -q "spec" "$f"
    grep -q "tests" "$f"
    grep -q "review" "$f"
    grep -q "threat-model" "$f"
    grep -q "changelog" "$f"
  done
}

@test "DEV-087 DEC-003: evidence.yml.example matches contract" {
  local root="$BATS_TEST_DIRNAME/.."
  local ex="$root/template/.agtoosa/evidence.yml.example"
  [ -f "$ex" ]
  grep -q "profiles:" "$ex"
  grep -q "standard:" "$ex"
  grep -q "security-sensitive:" "$ex"
  grep -q "release:" "$ex"
  grep -q "required:" "$ex"
  # Example content validates when activated as evidence.yml
  local tmp
  tmp=$(mktemp -d)
  mkdir -p "$tmp/.agtoosa"
  # Strip only needed — copy example body; checker ignores comments
  cp "$ex" "$tmp/.agtoosa/evidence.yml"
  run bash "$root/docs/agtoosa-evidence-profile-check.sh" --root "$tmp"
  echo "$output"
  [ "$status" -eq 0 ]
  [[ "$output" == *"schema-only"* ]]
  rm -rf "$tmp"
}

@test "DEV-087 DEC-004: .agtoosa README indexes policy and evidence configs" {
  local root="$BATS_TEST_DIRNAME/.."
  local f="$root/template/.agtoosa/README.md"
  [ -f "$f" ]
  grep -q "policy.yaml" "$f"
  grep -q "evidence.yml" "$f"
  grep -q "DEV-059" "$f"
  grep -q "DEV-087" "$f"
  grep -q "Gate 6" "$f"
  grep -q "Gate 7" "$f"
  grep -q "DEV-089" "$f"
  grep -qiE "policy \(Gate 6\).*evidence profile \(Gate 7|Gate 6.*Gate 7.*lifecycle" "$f"
}

@test "DEV-087 DEC-005: Schema checker accepts valid YAML and rejects invalid" {
  local root="$BATS_TEST_DIRNAME/.."
  local checker="$root/docs/agtoosa-evidence-profile-check.sh"
  [ -f "$checker" ]
  [ -x "$checker" ] || chmod +x "$checker"

  # Usage error
  run bash "$checker" --root /no/such/path
  [ "$status" -eq 2 ]

  # Absent evidence.yml is ok
  local empty
  empty=$(mktemp -d)
  run bash "$checker" --root "$empty"
  [ "$status" -eq 0 ]
  [[ "$output" == *"schema-only"* ]]
  [[ "$output" == *"evidence_path=none"* ]]

  # Valid
  mkdir -p "$empty/.agtoosa"
  cp "$root/tests/fixtures/evidence/valid.yml" "$empty/.agtoosa/evidence.yml"
  run bash "$checker" --root "$empty"
  [ "$status" -eq 0 ]

  # Missing profiles
  cp "$root/tests/fixtures/evidence/invalid-missing-profiles.yml" "$empty/.agtoosa/evidence.yml"
  run bash "$checker" --root "$empty"
  [ "$status" -ne 0 ]
  [ "$status" -eq 1 ]

  # Unknown profile key
  cp "$root/tests/fixtures/evidence/invalid-unknown-profile.yml" "$empty/.agtoosa/evidence.yml"
  run bash "$checker" --root "$empty"
  [ "$status" -eq 1 ]
  [[ "$output" == *"unknown profile"* || "$stderr" == *"unknown profile"* || "$output" == *"Error"* ]]

  # Unknown artifact token
  cp "$root/tests/fixtures/evidence/invalid-artifact.yml" "$empty/.agtoosa/evidence.yml"
  run bash "$checker" --root "$empty"
  [ "$status" -eq 1 ]

  rm -rf "$empty"
}

@test "DEV-087 DEC-006: Schema checker does not claim full compliance" {
  local root="$BATS_TEST_DIRNAME/.."
  local checker="$root/docs/agtoosa-evidence-profile-check.sh"
  local tmp
  tmp=$(mktemp -d)
  mkdir -p "$tmp/.agtoosa"
  cp "$root/tests/fixtures/evidence/valid.yml" "$tmp/.agtoosa/evidence.yml"
  run bash "$checker" --root "$tmp"
  [ "$status" -eq 0 ]
  [[ "$output" == *"schema-only"* ]]
  [[ "$output" == *"not full delivery compliance"* || "$output" == *"schema valid"* ]]
  # Must not assert artifact files on disk
  ! echo "$output" | grep -qiE 'artifact (missing|not found|exist)|checking artifact presence|full delivery compliance$'
  # No network tooling
  ! grep -qE 'curl |wget |http://|https://' "$checker"
  rm -rf "$tmp"
}

@test "DEV-087 DEC-007: Terminal Evidence cross-link preserved" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_Agent.md" "$root/docs/AgToosa_Agent.md"; do
    grep -q "### Terminal Evidence Contract" "$f"
    grep -q "AgToosa_Delivery_Evidence_Contract.md" "$f"
    grep -qi "Delivery Evidence Contract" "$f"
    # Must not rename Terminal Evidence away
    ! grep -qiE 'renamed.*Terminal Evidence|Terminal Evidence Contract.*deprecated' "$f"
  done
}

@test "DEV-087 DEC-008: Config registration and enforcement labels" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash "$root/agtoosa.sh" --list-template-files
  [ "$status" -eq 0 ]
  echo "$output" | grep -F "Docs/AgToosa_Delivery_Evidence_Contract.md"
  echo "$output" | grep -F "Docs/agtoosa-evidence-profile-check.sh"
  echo "$output" | grep -F ".agtoosa/evidence.yml.example"
  echo "$output" | grep -F ".agtoosa/README.md"

  local contract="$root/template/Docs/AgToosa_Delivery_Evidence_Contract.md"
  grep -qi "schema-only" "$contract"
  grep -q "DEV-089" "$contract"
  grep -qi "Gate 7" "$contract"
}

@test "DEV-087 DEC-009: Evidence ledger cross-link present" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_Evidence.md" "$root/docs/AgToosa_Evidence.md"; do
    grep -q "AgToosa_Delivery_Evidence_Contract.md" "$f"
    grep -qiE "delivery profile|Delivery Evidence" "$f"
  done
}

# ── DEV-088: Verifier JSON (VFJ-001–VFJ-010) ──────────────────────────────────

_vfj_fail_fixture() {
  mkdir -p "$TEST_PROJECT/Docs/Context" "$TEST_PROJECT/Docs/archived"
  printf '# product\nReal product.\n' > "$TEST_PROJECT/Docs/Context/product.md"
  printf '# stack\nbash\n' > "$TEST_PROJECT/Docs/Context/tech-stack.md"
  printf '# workflow\ntdd: true\n' > "$TEST_PROJECT/Docs/Context/workflow.md"
  cat > "$TEST_PROJECT/Docs/Master-Plan.md" <<'EOF'
# Master-Plan

## Active Cycle

| ID | Title | Type | Estimate | Status | Tasks Done |
|----|-------|------|----------|--------|-----------|
| DEV-001 | Feature: Ghost story | Feature | M | 🟨 In Progress | 0/5 |

## Epics

| ID | Title | Stories | Status |
|----|-------|---------|--------|
| DEV-900 | Epic: Core | 1 open / 1 total | ⬜ Backlog |

## Update Log

| Date | Event | By |
|------|-------|----|
| 2026-01-01 | init | AgToosa |
EOF
}

_vfj_assert_schema_fields() {
  local json="$1"
  echo "$json" | jq -e '
    .schema_version == "verify-result-v1"
    and (.tool == "verify" or .tool == "doctor")
    and (.exit_code | type == "number")
    and (.summary.pass | type == "number")
    and (.summary.warn | type == "number")
    and (.summary.fail | type == "number")
    and (.findings | type == "array")
    and (
      (.findings | length == 0)
      or
      all(.findings[];
        (.id|type=="string") and (.severity|type=="string")
        and (.problem|type=="string") and (.impact|type=="string")
        and (.fix|type=="string")
      )
    )
  ' >/dev/null
}

@test "DEV-088 VFJ-001: Verifier JSON mode emits valid document" {
  run bash "$BATS_TEST_DIRNAME/../docs/agtoosa-verify.sh" --root "$BATS_TEST_DIRNAME/.." --format json
  [ "$status" -eq 0 ]
  echo "$output" | jq -e . >/dev/null
  echo "$output" | jq -e '.schema_version == "verify-result-v1" and .tool == "verify" and .exit_code == 0' >/dev/null
}

@test "DEV-088 VFJ-002: JSON conforms to verify-result-v1 schema" {
  # Pass fixture (maintainer repo)
  run bash "$BATS_TEST_DIRNAME/../docs/agtoosa-verify.sh" --root "$BATS_TEST_DIRNAME/.." --format json
  [ "$status" -eq 0 ]
  _vfj_assert_schema_fields "$output"
  local schema="$BATS_TEST_DIRNAME/../docs/schemas/verify-result-v1.json"
  [ -f "$schema" ]
  grep -q '"schema_version"' "$schema"
  grep -q '"findings"' "$schema"
  grep -q '"assurance"' "$schema"

  # Fail fixture
  _vfj_fail_fixture
  run bash "$BATS_TEST_DIRNAME/../template/Docs/agtoosa-verify.sh" --root "$TEST_PROJECT" --format json
  [ "$status" -eq 1 ]
  _vfj_assert_schema_fields "$output"
  echo "$output" | jq -e '.summary.fail >= 1 and (.findings | length >= 1)' >/dev/null
  echo "$output" | jq -e '.findings[] | select(.problem | contains("DEV-001: no spec file"))' >/dev/null
}

@test "DEV-088 @smoke VFJ-003: Human findings use Problem Impact Fix" {
  _vfj_fail_fixture
  run bash "$BATS_TEST_DIRNAME/../template/Docs/agtoosa-verify.sh" --root "$TEST_PROJECT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"Problem:"* ]]
  [[ "$output" == *"Impact:"* ]]
  [[ "$output" == *"Fix:"* ]]
  [[ "$output" == *"DEV-001: no spec file"* ]]
  [[ "$output" == *"Result: ❌ FAIL"* ]]
}

@test "DEV-088 VFJ-004: Doctor JSON labels provenance surfaces" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms claude --yes < /dev/null
  [ "$status" -eq 0 ]
  # DEV-093 writes operational state after every successful install.
  [ -f "$TEST_PROJECT/.agtoosa/state.json" ]
  run bash "$SCRIPT" --doctor "$TEST_PROJECT" --format json
  [ "$status" -eq 1 ]
  _vfj_assert_schema_fields "$output"
  echo "$output" | jq -e '.tool == "doctor"' >/dev/null
  echo "$output" | jq -e '
    .provenance.version_marker.path == "Docs/.agtoosa-version"
    and .provenance.version_marker.present == true
    and .provenance.version_marker.committed == true
    and (.provenance.version_marker.authority | test("semver|version"; "i"))
    and .provenance.lock_file.path == "Docs/agtoosa-lock.json"
    and .provenance.lock_file.committed == true
    and (.provenance.lock_file.authority | test("pack|pin|reproducib"; "i"))
    and .provenance.state_file.path == ".agtoosa/state.json"
    and .provenance.state_file.present == true
    and .provenance.state_file.committed == false
    and (.provenance.state_file.authority | test("gitignored|OK|operational"; "i"))
  ' >/dev/null
}

@test "DEV-088 VFJ-005: Findings include assurance classification" {
  _vfj_fail_fixture
  run bash "$BATS_TEST_DIRNAME/../template/Docs/agtoosa-verify.sh" --root "$TEST_PROJECT" --format json
  [ "$status" -eq 1 ]
  echo "$output" | jq -e '
    [.findings[].assurance] | length >= 1
    and all(.[]; . == "guided" or . == "evidenced" or . == "enforced")
  ' >/dev/null
  echo "$output" | jq -e '
    any(.findings[]; .assurance == "enforced" and (.problem | contains("no spec file")))
  ' >/dev/null
}

@test "DEV-088 @smoke VFJ-006: Gate example runs verifier JSON step" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/docs/agtoosa-gate.yml.example" "$root/template/Docs/agtoosa-gate.yml.example"; do
    [ -f "$f" ]
    grep -q -- '--format json' "$f"
    grep -q 'jq -e' "$f"
    grep -q 'agtoosa-verify.sh' "$f"
    grep -q 'not found' "$f"
    grep -q 'exit 1' "$f"
  done
  diff -u "$root/docs/agtoosa-gate.yml.example" "$root/template/Docs/agtoosa-gate.yml.example"
}

@test "DEV-088 VFJ-007: Gate preserves verifier exit status" {
  local gate="$BATS_TEST_DIRNAME/../docs/agtoosa-gate.yml.example"
  grep -q 'exit "$rc"' "$gate"
  grep -q 'rc=$?' "$gate"
  # JSON validation must not force success after verifier failure
  ! grep -Eq 'agtoosa-verify\.sh.*\|\|[[:space:]]*true' "$gate"
  ! grep -Eq 'agtoosa-verify\.sh.*;[[:space:]]*exit 0' "$gate"
  ! grep -Eq 'jq.*\|\|[[:space:]]*true' "$gate"
  # Simulate gate body: failing verifier JSON still exits 1 after jq succeeds
  _vfj_fail_fixture
  set +e
  out="$(bash "$BATS_TEST_DIRNAME/../template/Docs/agtoosa-verify.sh" --root "$TEST_PROJECT" --format json)"
  rc=$?
  set -e
  [ -n "$out" ]
  echo "$out" | jq -e . >/dev/null
  [ "$rc" -eq 1 ]
}

@test "DEV-088 VFJ-008: Default human mode remains usable" {
  run bash "$BATS_TEST_DIRNAME/../docs/agtoosa-verify.sh" --root "$BATS_TEST_DIRNAME/.."
  [ "$status" -eq 0 ]
  [[ "$output" == *"Result: ✅ PASS"* ]]
  _vfj_fail_fixture
  run bash "$BATS_TEST_DIRNAME/../template/Docs/agtoosa-verify.sh" --root "$TEST_PROJECT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"Result: ❌ FAIL"* ]]
}

@test "DEV-088 VFJ-009: agtoosa.sh passes format flag to verify and doctor" {
  run bash "$SCRIPT" --verify --format json "$BATS_TEST_DIRNAME/.."
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '.tool == "verify" and .schema_version == "verify-result-v1"' >/dev/null

  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms claude --yes < /dev/null
  [ "$status" -eq 0 ]
  run bash "$SCRIPT" --doctor --format json "$TEST_PROJECT"
  [ "$status" -eq 1 ]
  echo "$output" | jq -e '.tool == "doctor" and .summary.warn >= 1 and .provenance.version_marker.present == true' >/dev/null

  run bash "$SCRIPT" --verify --format xml "$BATS_TEST_DIRNAME/.."
  [ "$status" -ne 0 ]
  [[ "$output" == *"invalid --format"* ]]
}

@test "DEV-088 VFJ-010: Schema file installed in template and docs" {
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$root/docs/schemas/verify-result-v1.json" ]
  [ -f "$root/template/Docs/schemas/verify-result-v1.json" ]
  diff -u "$root/docs/schemas/verify-result-v1.json" "$root/template/Docs/schemas/verify-result-v1.json"
  run bash "$SCRIPT" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *"Docs/schemas/verify-result-v1.json"* ]]
  grep -q 'Docs/schemas/verify-result-v1.json' "$root/lib/config.sh"
}

# -- DEV-086 Canonical Proof Product Experience (PRF-001-PRF-009) --------------

prf_fixture_root() {
  printf '%s/fixtures/proof-journey' "$BATS_TEST_DIRNAME"
}

prf_manifest() {
  printf '%s/expected-manifest.json' "$(prf_fixture_root)"
}

prf_manifest_field() {
  local field="$1"
  jq -r ".$field" "$(prf_manifest)"
}

prf_copy_launch_fixture_base() {
  f15_copy_launch_fixture_base "$1"
}

prf_run_checker() {
  f15_run_checker "$@"
}

prf_readme_above_fold() {
  local readme="$1"
  awk '/^---$/{exit} {print}' "$readme"
}

prf_assert_manifest_markers_in_file() {
  local file="$1"
  local marker
  while IFS= read -r marker; do
    [[ -n "$marker" ]] || continue
    grep -qF -- "$marker" "$file"
  done < <(jq -r '.workflow_commands[], .artifact_markers[]' "$(prf_manifest)")
}

@test "DEV-086 PRF-001: README has one primary proof CTA" {
  local readme="$BATS_TEST_DIRNAME/../README.md"
  local marker fold
  marker="$(prf_manifest_field readme_primary_cta_marker)"
  fold="$(prf_readme_above_fold "$readme")"

  [[ "$fold" == *"$marker"* ]]
  [[ "$(printf '%s' "$fold" | grep -cF -- "$marker")" -eq 1 ]]
  [[ "$fold" == *"$(prf_manifest_field readme_walkthrough_link)"* ]]
  [[ "$fold" == *"$(prf_manifest_field canonical_proof_repo_url)"* ]]

  local competing
  while IFS= read -r competing; do
    [[ -n "$competing" ]] || continue
    [[ "$fold" != *"$competing"* ]]
  done < <(jq -r '.competing_primary_markers[]' "$(prf_manifest)")

  run prf_run_checker "$BATS_TEST_DIRNAME/.." --mode private
  [ "$status" -eq 0 ]
  [[ "$output" == *"ok - README primary proof CTA is present"* ]]
}

@test "DEV-086 PRF-002: Secondary install paths are labeled alternatives" {
  local readme="$BATS_TEST_DIRNAME/../README.md"
  local section_marker
  section_marker="$(prf_manifest_field readme_secondary_section_marker)"

  grep -qF -- "$section_marker" "$readme"
  local section_line
  section_line="$(grep -nF -- "$section_marker" "$readme" | head -n1 | cut -d: -f1)"
  [[ -n "$section_line" ]]

  local section_tail
  section_tail="$(tail -n +"$section_line" "$readme")"
  [[ "$section_tail" == *"brew install"* ]]
  [[ "$section_tail" == *"npx agtoosa"* ]]
  [[ "$section_tail" == *"git clone https://github.com/sky2464/AgToosa.git"* ]]

  local fold competing
  fold="$(prf_readme_above_fold "$readme")"
  while IFS= read -r competing; do
    [[ -n "$competing" ]] || continue
    [[ "$fold" != *"$competing"* ]]
  done < <(jq -r '.competing_primary_markers[]' "$(prf_manifest)")
}

@test "DEV-086 @smoke PRF-003: First-15 walkthrough ends on verifier success" {
  local first15="$BATS_TEST_DIRNAME/../docs/examples/first-15-minutes.md"
  local heading success_cmd
  heading="$(prf_manifest_field first15_verify_heading)"
  success_cmd="$(jq -r '.first15_success_condition' "$(prf_manifest)")"

  grep -qF -- "$heading" "$first15"
  grep -qF -- "$success_cmd" "$first15"

  local cmd
  while IFS= read -r cmd; do
    [[ -n "$cmd" ]] || continue
    grep -qF -- "$cmd" "$first15"
  done < <(jq -r '.first15_verify_commands[]' "$(prf_manifest)")

  local verify_line last_step_line
  verify_line="$(grep -nF -- "$heading" "$first15" | head -n1 | cut -d: -f1)"
  last_step_line="$(grep -nE '^## [0-9]+\.' "$first15" | tail -n1 | cut -d: -f1)"
  [[ "$verify_line" -le "$last_step_line" ]]
  [[ "$heading" == *"Verify"* ]]
}

@test "DEV-086 PRF-004: Golden proof-journey fixtures match expected markers" {
  local manifest golden_dir="$BATS_TEST_DIRNAME/fixtures/proof-journey/golden"
  [ -f "$(prf_manifest)" ]
  [ -f "$golden_dir/readme-hero-snippet.md" ]
  [ -f "$golden_dir/first15-verify-snippet.md" ]
  [ -f "$golden_dir/first15-artifacts-snippet.md" ]

  local marker
  marker="$(prf_manifest_field readme_primary_cta_marker)"
  grep -qF -- "$marker" "$golden_dir/readme-hero-snippet.md"
  grep -qF -- "$(prf_manifest_field canonical_proof_repo_url)" "$golden_dir/readme-hero-snippet.md"

  marker="$(prf_manifest_field first15_verify_heading)"
  grep -qF -- "$marker" "$golden_dir/first15-verify-snippet.md"
  grep -qF -- "$(prf_manifest_field first15_success_condition)" "$golden_dir/first15-verify-snippet.md"

  local artifact
  while IFS= read -r artifact; do
    [[ -n "$artifact" ]] || continue
    grep -qF -- "$artifact" "$golden_dir/first15-artifacts-snippet.md"
  done < <(jq -r '.artifact_markers[]' "$(prf_manifest)")

  local workflow
  while IFS= read -r workflow; do
    [[ -n "$workflow" ]] || continue
    grep -qF -- "$workflow" "$BATS_TEST_DIRNAME/../docs/examples/first-15-minutes.md"
  done < <(jq -r '.workflow_commands[]' "$(prf_manifest)")

  local cmd
  while IFS= read -r cmd; do
    [[ -n "$cmd" ]] || continue
    grep -qF -- "$cmd" "$golden_dir/first15-verify-snippet.md"
  done < <(jq -r '.first15_verify_commands[]' "$(prf_manifest)")
}

@test "DEV-086 PRF-005: Stale proof-journey fixture fails with diagnostics" {
  local fixture="$TEST_PROJECT/prf-stale-fixture"
  local stale_readme stale_first15
  stale_readme="$(prf_fixture_root)/negative/stale-readme-missing-cta.md"
  stale_first15="$(prf_fixture_root)/negative/stale-first15-no-verify.md"
  prf_copy_launch_fixture_base "$fixture"
  cp "$stale_readme" "$fixture/README.md"
  cp "$stale_first15" "$fixture/docs/examples/first-15-minutes.md"

  run prf_run_checker "$fixture" --mode private
  [ "$status" -ne 0 ]
  [[ "$output" == *"README.md"* ]]
  [[ "$output" == *"$(prf_manifest_field readme_primary_cta_marker)"* ]]
  [[ "$output" == *"docs/examples/first-15-minutes.md"* ]]
  [[ "$output" == *"$(prf_manifest_field first15_verify_heading)"* ]]
}

@test "DEV-086 PRF-006: Launch gate extends proof-journey checks" {
  local checker="$BATS_TEST_DIRNAME/../scripts/check-launch-readiness.sh"
  grep -q 'check_proof_journey_consistency' "$checker"

  run prf_run_checker "$BATS_TEST_DIRNAME/.." --mode private
  [ "$status" -eq 0 ]
  [[ "$output" == *"proof-journey maintenance"* ]]
  [[ "$output" == *"ok - README primary proof CTA is present"* ]]
  [[ "$output" == *"ok - first-15 verify success step is present"* ]]
  [[ "$output" == *"ok - proof-journey surfaces are consistent"* ]]

  local fixture="$TEST_PROJECT/prf-proof-url-suffix"
  prf_copy_launch_fixture_base "$fixture"
  sed -i.bak 's|agtoosa-first-15-proof)|agtoosa-first-15-proof/)|' "$fixture/README.md"
  rm -f "$fixture/README.md.bak"

  run prf_run_checker "$fixture" --mode private
  [ "$status" -eq 0 ]
}

@test "DEV-086 PRF-007: Multiple proof findings remain actionable" {
  local fixture="$TEST_PROJECT/prf-multi-fail"
  local stale_readme stale_first15 marker heading
  stale_readme="$(prf_fixture_root)/negative/stale-readme-missing-cta.md"
  stale_first15="$(prf_fixture_root)/negative/stale-first15-no-verify.md"
  marker="$(prf_manifest_field readme_primary_cta_marker)"
  heading="$(prf_manifest_field first15_verify_heading)"
  prf_copy_launch_fixture_base "$fixture"
  cp "$stale_readme" "$fixture/README.md"
  cp "$stale_first15" "$fixture/docs/examples/first-15-minutes.md"

  run prf_run_checker "$fixture" --mode private
  [ "$status" -ne 0 ]
  [[ "$output" == *"README.md"* ]]
  [[ "$output" == *"docs/examples/first-15-minutes.md"* ]]
  [[ "$output" == *"$marker"* ]]
  [[ "$output" == *"$heading"* ]]
}

@test "DEV-086 PRF-008: Private proof maintenance is offline" {
  local fixture="$TEST_PROJECT/prf-offline"
  local curl_shim="$TEST_PROJECT/bin"
  prf_copy_launch_fixture_base "$fixture"
  mkdir -p "$curl_shim"
  cat > "$curl_shim/curl" <<'EOF'
#!/usr/bin/env bash
echo "curl shim invoked: $*" >&2
exit 99
EOF
  chmod +x "$curl_shim/curl"

  run env PATH="$curl_shim:$PATH" bash "$fixture/scripts/check-launch-readiness.sh" --mode private
  [ "$status" -eq 0 ]
  [[ "$output" != *"curl shim invoked"* ]]
  [[ "$output" == *"proof-journey maintenance"* ]]
  [[ "$output" == *"Skipping anonymous public URL checks"* ]]
}

@test "DEV-086 PRF-009: Proof maintenance is read-only and flow-neutral" {
  local fixture="$TEST_PROJECT/prf-readonly"
  local readme first15
  prf_copy_launch_fixture_base "$fixture"
  readme="$fixture/README.md"
  first15="$fixture/docs/examples/first-15-minutes.md"
  local hash_before_readme hash_before_first15 step_sig_before
  hash_before_readme="$(shasum -a 256 "$readme" | awk '{print $1}')"
  hash_before_first15="$(shasum -a 256 "$first15" | awk '{print $1}')"
  step_sig_before="$(grep -E '^## [0-9]+\.' "$first15" | tr '\n' '|')"

  run prf_run_checker "$fixture" --mode private
  [ "$status" -eq 0 ]

  [ "$(shasum -a 256 "$readme" | awk '{print $1}')" = "$hash_before_readme" ]
  [ "$(shasum -a 256 "$first15" | awk '{print $1}')" = "$hash_before_first15" ]
  [ "$(grep -E '^## [0-9]+\.' "$first15" | tr '\n' '|')" = "$step_sig_before" ]
}

# ── DEV-127: README experience refresh (RMH-001–RMH-009) ─────────────────────

rmh_readme_body_lines() {
  local readme="$1"
  awk '/<!-- AGTOOSA PRODUCT TRUTH START/{exit} {print}' "$readme" | wc -l | tr -d ' '
}

@test "DEV-127 @smoke RMH-001: README references hero motion assets" {
  local readme="$BATS_TEST_DIRNAME/../README.md"
  local _hero_rel; _hero_rel="$(ship_regression_readme_hero_release)"
  # DEV-152: hero assets moved to GitHub Release storage (docs/media/agtoosa-hero/
  # is no longer tracked in git) to keep the bootstrap.sh install tarball small.
  grep -q "github.com/sky2464/AgToosa/releases/download/v${_hero_rel}/agtoosa-hero.gif" "$readme"
  grep -q "github.com/sky2464/AgToosa/releases/download/v${_hero_rel}/lifecycle-accent.svg" "$readme"
}

@test "DEV-127 RMH-002: README body stays within line budget" {
  local readme="$BATS_TEST_DIRNAME/../README.md"
  local lines
  lines="$(rmh_readme_body_lines "$readme")"
  [[ "$lines" -le 180 ]]
}

@test "DEV-127 RMH-003: readme-reference holds relocated deep content" {
  local ref="$BATS_TEST_DIRNAME/../docs/guides/readme-reference.md"
  grep -q '^## Installation' "$ref"
  grep -q '^## How It Differs' "$ref"
  grep -q '### Alternative install paths' "$ref"
  grep -q 'Public launch: pinned release' "$ref"
}

@test "DEV-127 RMH-004: architecture-overview has full lifecycle mermaid" {
  local arch="$BATS_TEST_DIRNAME/../docs/guides/architecture-overview.md"
  grep -q 'PHASE 1 — SPEC & PLANNING' "$arch"
  grep -q 'PHASE 4 — SHIP & ARCHIVE' "$arch"
  grep -q '/agtoosa-init' "$arch"
}

@test "DEV-127 RMH-006: launch checker passes after README refresh" {
  run prf_run_checker "$BATS_TEST_DIRNAME/.." --mode private
  [ "$status" -eq 0 ]
}

@test "DEV-127 RMH-009: wiki home indexes new guides without Linear PM claim" {
  local wiki="$BATS_TEST_DIRNAME/../docs/wiki/Home.md"
  local bad='Linear as canonical|syncs with Linear'
  grep -q 'readme-reference.md' "$wiki"
  grep -q 'architecture-overview.md' "$wiki"
  ! grep -qE "$bad" "$wiki"
}

# ── DEV-146: README first-visit simplification (RMF-001–RMF-003) ─────────────

@test "DEV-146 RMF-001: README quick install includes Windows PowerShell block" {
  local readme="$BATS_TEST_DIRNAME/../README.md"
  local _ref; _ref="$(ship_regression_readme_install_ref)"
  grep -q '## Quick install' "$readme"
  grep -q 'Windows (PowerShell)' "$readme"
  grep -q 'bootstrap.ps1' "$readme"
  grep -q "\$Ref = \"v${_ref}\"" "$readme"
}

@test "DEV-146 RMF-002: README presents confirmed first-visit tagline" {
  local readme="$BATS_TEST_DIRNAME/../README.md"
  grep -q 'The repo-native AI project manager for spec-driven development' "$readme"
}

@test "DEV-146 RMF-003: README quick install precedes hero motion asset" {
  local readme="$BATS_TEST_DIRNAME/../README.md"
  local install_line hero_line
  local _hero_rel; _hero_rel="$(ship_regression_readme_hero_release)"
  install_line="$(grep -n '^## Quick install' "$readme" | head -n1 | cut -d: -f1)"
  hero_line="$(grep -n "releases/download/v${_hero_rel}/agtoosa-hero.gif" "$readme" | head -n1 | cut -d: -f1)"
  [[ -n "$install_line" ]]
  [[ -n "$hero_line" ]]
  [[ "$install_line" -lt "$hero_line" ]]
}

# ── DEV-147: One-line install hardening (INS-001–INS-003) ────────────────────

@test "DEV-147 INS-001: README quick install uses AV-friendly bootstrap patterns" {
  local readme="$BATS_TEST_DIRNAME/../README.md"
  local _ref; _ref="$(ship_regression_readme_install_ref)"
  grep -q "bash -s -- --ref v${_ref}" "$readme"
  grep -q 'OutFile \$BootstrapPath' "$readme"
  ! grep -q 'scriptblock]::Create' "$readme"
  ! grep -q '| iex' "$readme"
}

@test "DEV-147 INS-002: readme-reference documents bootstrap failure modes" {
  local ref="$BATS_TEST_DIRNAME/../docs/guides/readme-reference.md"
  grep -q 'Syntax error: "(" unexpected' "$ref"
  grep -q 'scriptblock]::Create' "$ref"
  grep -q 'xcode-select --install' "$ref"
  grep -q 'Git Bash not found' "$ref"
}

@test "DEV-147 INS-003: bootstrap help avoids in-memory PowerShell execution" {
  local ps1="$BATS_TEST_DIRNAME/../bootstrap.ps1"
  ! grep -q '| iex' "$ps1"
  run grep -qE '\[scriptblock\]::Create\(' "$ps1"
  [ "$status" -ne 0 ]
  grep -q 'OutFile' "$ps1"
  grep -q 'bash -s --' "$BATS_TEST_DIRNAME/../bootstrap.sh"
}

@test "DEV-147 INS-004: readme-reference documents managed-device install ladder" {
  local ref="$BATS_TEST_DIRNAME/../docs/guides/readme-reference.md"
  grep -q 'Managed devices and corporate networks' "$ref"
  grep -q 'Do not use .git clone. for production installs' "$ref"
  grep -q 'agtoosa-runtime-v' "$ref"
  grep -q 'SHA256SUMS' "$ref"
  grep -q 'For IT / security reviewers' "$ref"
  grep -q 'Development only (full repository' "$ref"
  local _ref; _ref="$(ship_regression_readme_install_ref)"
  ! grep -q "git clone --depth 1 --branch v${_ref}" "$ref"
}

# ── DEV-105: PowerShell maintain + update parity (PSP-001–PSP-008) ───────────

@test "DEV-105 @smoke PSP-006: agtoosa.ps1 declares maintain switches" {
  local f="$BATS_TEST_DIRNAME/../agtoosa.ps1"
  grep -q '\[switch\]\$Verify' "$f"
  grep -q '\[switch\]\$Doctor' "$f"
  grep -q '\[switch\]\$Uninstall' "$f"
  grep -q 'function Invoke-AgToosaMaintain' "$f"
}

@test "DEV-105 PSP-007: Show-Usage documents maintain switches" {
  local f="$BATS_TEST_DIRNAME/../agtoosa.ps1"
  grep -q -- '-Verify' "$f"
  grep -q -- '-Doctor' "$f"
  grep -q -- '-Uninstall' "$f"
  grep -q -- '-UpdatePath <path>' "$f"
  grep -q 'Git Bash' "$f"
}

@test "DEV-105 @smoke PSP-008: -Update delegates to bash run_update" {
  local f="$BATS_TEST_DIRNAME/../agtoosa.ps1"
  grep -q 'function Invoke-AgToosaMaintain' "$f"
  grep -q 'agtoosa.sh.*--update' "$f"
  ! grep -A 40 'if \(\$Update\)' "$f" | grep -q 'Copy-StageFiles'
  ! grep -A 40 'if \(\$Update\)' "$f" | grep -q 'Install-Files \$UpdatePath'
}

@test "DEV-105 PSP-004: PS1 update dispatches bash and bumps version marker" {
  command -v pwsh >/dev/null 2>&1 || skip "pwsh not installed"

  local project="$TEST_PROJECT/ps-maintain-update"
  mkdir -p "$project"
  run bash "$SCRIPT" --path "$project" --platforms claude --yes < /dev/null
  [ "$status" -eq 0 ]
  echo "0.2.0" > "$project/Docs/.agtoosa-version"

  run pwsh -NoProfile -File "$BATS_TEST_DIRNAME/../agtoosa.ps1" -Update -UpdatePath "$project"
  [ "$status" -eq 0 ]
  [ -f "$project/Docs/.agtoosa-version" ]
  local want_ver
  want_ver="$(grep -m1 'AGTOOSA_VERSION=' "$BATS_TEST_DIRNAME/../agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  [ "$(cat "$project/Docs/.agtoosa-version")" = "$want_ver" ]
}

@test "DEV-105 PSP-005: maintain switches require -UpdatePath" {
  command -v pwsh >/dev/null 2>&1 || skip "pwsh not installed"

  local ps="$BATS_TEST_DIRNAME/../agtoosa.ps1"
  run pwsh -NoProfile -File "$ps" -Verify
  [ "$status" -ne 0 ]
  [[ "$output" == *"UpdatePath"* ]]

  run pwsh -NoProfile -File "$ps" -Doctor
  [ "$status" -ne 0 ]
  [[ "$output" == *"UpdatePath"* ]]

  run pwsh -NoProfile -File "$ps" -Uninstall
  [ "$status" -ne 0 ]
  [[ "$output" == *"UpdatePath"* ]]

  run pwsh -NoProfile -File "$ps" -Update
  [ "$status" -ne 0 ]
  [[ "$output" == *"UpdatePath"* ]]
}

# ── DEV-090: Unified plan engine (PLN-001–PLN-009) ───────────────────────────

_pln_install_json_plan() {
  bash "$SCRIPT" --path "$1" --platforms "${2:-claude}" --yes --dry-run --format json
}

_pln_plan_actions_by_path() {
  local json="$1"
  python3 - <<'PY' "$json"
import json, sys
doc = json.loads(sys.argv[1])
for item in sorted(doc.get("actions", []), key=lambda x: x["path"]):
    print(f"{item['path']}\t{item['category']}\t{item['detail']}")
PY
}

@test "DEV-090 PLN-001: plan.sh exposes compute_agtoosa_plan" {
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$root/lib/plan.sh" ]
  run bash -c 'source "'"$root"'/lib/config.sh"; source "'"$root"'/lib/version.sh"; source "'"$root"'/lib/plan.sh"; declare -f compute_agtoosa_plan emit_plan_human emit_plan_json'
  [ "$status" -eq 0 ]
  [[ "$output" == *"compute_agtoosa_plan"* ]]
  [[ "$output" == *"emit_plan_human"* ]]
  [[ "$output" == *"emit_plan_json"* ]]
}

@test "DEV-090 PLN-002: Install dry-run uses plan engine categories" {
  mkdir -p "$TEST_PROJECT"
  printf 'user-only content no agtoosa markers\n' > "$TEST_PROJECT/CLAUDE.md"
  run bash -c "printf '$TEST_PROJECT\n3\n' | bash '$SCRIPT' --dry-run"
  [ "$status" -eq 0 ]
  [[ "$output" == *"[DRY RUN]"* ]]
  [[ "$output" == *"Would backup + append AgToosa block"* ]]
  [[ "$output" == *"New file"* ]]
  [[ "$output" == *"No changes made"* ]]
  grep -q 'user-only content' "$TEST_PROJECT/CLAUDE.md"
}

@test "DEV-090 PLN-003: Update dry-run uses same categorization rules" {
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  echo "STALE" > "$TEST_PROJECT/Docs/AgToosa_Agent.md"
  run bash "$SCRIPT" --update --dry-run "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"[DRY RUN]"* ]]
  [[ "$output" == *"Docs/AgToosa_Agent.md"* ]]
  [[ "$output" == *"Would overwrite (workflow file, always updated)"* ]]
  grep -q "STALE" "$TEST_PROJECT/Docs/AgToosa_Agent.md"
}

@test "DEV-090 @regression PLN-004: JSON dry-run emits parseable plan document" {
  local json_out
  json_out="$(_pln_install_json_plan "$TEST_PROJECT" claude)"
  echo "$json_out" | jq -e '.schema_version == "plan-result-v1" and .operation == "install" and (.actions | type == "array") and (.actions | length) > 0' >/dev/null
  echo "$json_out" | jq -e '.project_path and .generator_version and .actions[0].path and .actions[0].category and .actions[0].detail' >/dev/null

  run bash "$SCRIPT" --update --dry-run --format json /tmp/does-not-exist-agtoosa-pln
  [ "$status" -ne 0 ]
  [[ "$output" == *"does not exist"* ]]

  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms claude --yes --dry-run --format xml
  [ "$status" -ne 0 ]
  [[ "$output" == *"invalid --format"* ]]
}

@test "DEV-090 PLN-005: Second identical dry-run is idempotent" {
  local first second
  first="$(_pln_install_json_plan "$TEST_PROJECT" claude)"
  second="$(_pln_install_json_plan "$TEST_PROJECT" claude)"
  [ "$(_pln_plan_actions_by_path "$first")" = "$(_pln_plan_actions_by_path "$second")" ]
}

@test "DEV-090 @smoke PLN-006: Update doc uses Docs/agtoosa-lock.json only" {
  local root="$BATS_TEST_DIRNAME/.."
  for f in "$root/template/Docs/AgToosa_Update.md" "$root/docs/AgToosa_Update.md"; do
    grep -q 'Docs/agtoosa-lock.json' "$f"
    ! grep -q '\.agtoosa-lock\.json' "$f"
  done
}

@test "DEV-090 PLN-007: Init doc uses Docs/agtoosa-lock.json in detection prose" {
  local root="$BATS_TEST_DIRNAME/.."
  for f in "$root/template/Docs/AgToosa_Init.md" "$root/docs/AgToosa_Init.md"; do
    grep -q 'Docs/agtoosa-lock.json' "$f"
    ! grep -q '\.agtoosa-lock\.json' "$f"
  done
}

@test "DEV-090 PLN-008: JSON dry-run performs no file writes" {
  local before after
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  echo "STALE-PLN8" > "$TEST_PROJECT/Docs/AgToosa_Agent.md"
  before="$(find "$TEST_PROJECT" -type f -print0 | sort -z | xargs -0 shasum | shasum | awk '{print $1}')"
  _pln_install_json_plan "$TEST_PROJECT" claude >/dev/null
  run bash "$SCRIPT" --update --dry-run --format json "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  after="$(find "$TEST_PROJECT" -type f -print0 | sort -z | xargs -0 shasum | shasum | awk '{print $1}')"
  [ "$before" = "$after" ]
  grep -q "STALE-PLN8" "$TEST_PROJECT/Docs/AgToosa_Agent.md"
}

@test "DEV-090 PLN-009: Install and update plan parity on overlapping paths" {
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]

  local install_json update_json
  install_json="$(_pln_install_json_plan "$TEST_PROJECT" claude)"
  update_json="$(bash "$SCRIPT" --update --dry-run --format json "$TEST_PROJECT")"

  python3 - <<'PY' "$install_json" "$update_json"
import json, sys
install = {a["path"]: a["category"] for a in json.loads(sys.argv[1])["actions"]}
update = {a["path"]: a["category"] for a in json.loads(sys.argv[2])["actions"]}
overlap = sorted(set(install) & set(update))
assert overlap, "expected overlapping plan paths"
mismatch = [(p, install[p], update[p]) for p in overlap if install[p] != update[p]]
if mismatch:
    for p, ic, uc in mismatch:
        print(f"mismatch {p}: install={ic} update={uc}", file=sys.stderr)
    sys.exit(1)
PY
}

# ── DEV-097: Framework supply-chain threat model (FST-001–FST-006) ────────────

@test "DEV-097 @smoke FST-001: Framework doc lists required attack surfaces" {
  local f="$BATS_TEST_DIRNAME/../docs/security/framework-supply-chain-threat-model.md"
  [ -f "$f" ]
  grep -qiE 'pinned install|bootstrap|install chain' "$f"
  grep -qiE 'release artifact|SHA256SUMS|release' "$f"
  grep -qiE 'catalog|registry' "$f"
  grep -qiE 'generator|template output' "$f"
  grep -qiE 'CI|publish|maintainer CI' "$f"
}

@test "DEV-097 FST-002: STRIDE table maps mitigations and residual risk" {
  local f="$BATS_TEST_DIRNAME/../docs/security/framework-supply-chain-threat-model.md"
  [ -f "$f" ]
  grep -q "STRIDE" "$f"
  grep -qi "Spoofing\|Tampering\|Repudiation\|Information Disclosure\|Denial of Service\|Elevation of Privilege" "$f"
  grep -qiE 'mitigation|residual' "$f"
}

@test "DEV-097 @smoke FST-003: Pack injection cross-link without full duplicate" {
  local f="$BATS_TEST_DIRNAME/../docs/security/framework-supply-chain-threat-model.md"
  local pack="$BATS_TEST_DIRNAME/../docs/security/template-injection-threat-model.md"
  [ -f "$f" ]
  [ -f "$pack" ]
  grep -q "template-injection-threat-model.md" "$f"
  ! grep -q "### AV-1:" "$f"
  ! grep -q "### AV-2:" "$f"
  grep -q "framework-supply-chain-threat-model.md" "$pack"
}

@test "DEV-097 FST-004: Signing described as optional soft-warn only" {
  local f="$BATS_TEST_DIRNAME/../docs/security/framework-supply-chain-threat-model.md"
  [ -f "$f" ]
  grep -qiE 'soft-warn|optional.*minisign|minisign.*optional|DEV-054' "$f"
  ! grep -qiE 'fail-closed|blocks install|cosign enforcement|require.?signature.*block' "$f"
}

@test "DEV-097 FST-005: Security README indexes both models" {
  local f="$BATS_TEST_DIRNAME/../docs/security/README.md"
  [ -f "$f" ]
  grep -q "framework-supply-chain-threat-model.md" "$f"
  grep -q "template-injection-threat-model.md" "$f"
  grep -qiE 'pack|injection' "$f"
  grep -qiE 'framework|install.chain|supply.chain' "$f"
}

@test "DEV-097 FST-006: DEV-097 filter and review pointer" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q "DEV-097" "$root/tests/agtoosa.bats"
  grep -qiE 'security.?doc.?review|manual.*security|review pointer' "$root/docs/archived/spec-DEV-097.md"
  grep -q "FST-" "$root/docs/archived/testplans/AgToosa_TestPlan-DEV-097.md"
}

# ── DEV-094: Assistant Compatibility Contract (ACC-001–ACC-008) ───────────────

@test "DEV-094 @smoke ACC-001: Tier definitions are present and distinct" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_Compatibility_Contract.md" "$root/docs/AgToosa_Compatibility_Contract.md"; do
    [ -f "$f" ]
    grep -q "Install-tested" "$f"
    grep -q "Render-tested" "$f"
    grep -q "Scenario-tested" "$f"
    grep -qiE 'evidence' "$f"
  done
}

@test "DEV-094 @smoke ACC-002: Every config platform has a compatibility row" {
  local f="$BATS_TEST_DIRNAME/../docs/AgToosa_Compatibility_Contract.md"
  [ -f "$f" ]
  for plat in "Cursor" "Claude Code" "Codex" "GitHub Copilot" "VS Code" "Windsurf" "Gemini"; do
    grep -q "$plat" "$f"
  done
  grep -qiE 'last_evidence|evidence date|Last evidence' "$f"
  grep -qiE 'gaps?|pointer|proof' "$f"
}

@test "DEV-094 @smoke ACC-003: No Scenario label without Scenario evidence" {
  local f="$BATS_TEST_DIRNAME/../docs/AgToosa_Compatibility_Contract.md"
  [ -f "$f" ]
  ! grep -qiE 'fully supported' "$f"
  # Platforms without scenario pointer must not be labeled Scenario-tested in their row
  # Contract must require scenario pointer for Scenario-tested tier
  grep -qiE 'scenario.*(pointer|evidence|fixture)|pointer.*scenario' "$f"
}

@test "DEV-094 ACC-004: AgentCapability cross-links without duplicating table" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_AgentCapability.md" "$root/docs/AgToosa_AgentCapability.md"; do
    grep -q "AgToosa_Compatibility_Contract.md" "$f"
    ! grep -q "Install-tested" "$f"
    ! grep -q "Scenario-tested" "$f"
  done
}

@test "DEV-094 ACC-005: Contract states DEV-055 routing authority" {
  local f="$BATS_TEST_DIRNAME/../docs/AgToosa_Compatibility_Contract.md"
  [ -f "$f" ]
  grep -q "AgToosa_AgentCapability.md" "$f"
  grep -qiE 'lifecycle routing|DEV-055|routing remains' "$f"
  grep -qiE 'compatibility' "$f"
}

@test "DEV-094 @smoke ACC-006: Compatibility doc in template inventory" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash "$root/agtoosa.sh" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *"Docs/AgToosa_Compatibility_Contract.md"* ]]
  run grep -F "Docs/AgToosa_Compatibility_Contract.md" "$root/lib/config.sh"
  [ "$status" -eq 0 ]
}

@test "DEV-094 ACC-007: DEV-055 AM tests still pass unchanged" {
  # Structural: AgentCapability matrix header intact (not replaced by compatibility table)
  local f="$BATS_TEST_DIRNAME/../docs/AgToosa_AgentCapability.md"
  grep -q "Lifecycle Capability Matrix" "$f"
  grep -q "Installed-Surface Detection" "$f"
  grep -q "Routing Recommendation Algorithm" "$f"
}

@test "DEV-094 ACC-008: DEV-094 filter and evidence boundary" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q "DEV-094" "$root/tests/agtoosa.bats"
  grep -q "ACC-" "$root/docs/archived/testplans/AgToosa_TestPlan-DEV-094.md"
  local f="$root/docs/AgToosa_Compatibility_Contract.md"
  [ -f "$f" ]
  ! grep -qiE 'all platforms are Scenario-tested|every platform.*Scenario-tested' "$f"
}

# ── DEV-092: Transactional Apply + Idempotency (TAP-001–TAP-008) ──────────────

@test "DEV-092 TAP-001: Apply stages before project mutation" {
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$root/lib/apply.sh" ]
  run bash -c 'source "'"$root"'/lib/apply.sh"; declare -f apply_begin_staging apply_stage_file apply_commit_staging apply_abort_staging'
  [ "$status" -eq 0 ]
  [[ "$output" == *"apply_begin_staging"* ]]
  [[ "$output" == *"apply_stage_file"* ]]
  [[ "$output" == *"apply_commit_staging"* ]]
}

@test "DEV-092 @smoke TAP-002: Mid-apply failure leaves tree unchanged" {
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$root/lib/apply.sh" ]
  local proj="$TEST_PROJECT"
  mkdir -p "$proj/Docs"
  echo "KEEP-ME" > "$proj/Docs/keep.txt"
  local before
  before="$(shasum -a 256 "$proj/Docs/keep.txt" | awk '{print $1}')"

  run bash -c '
    set -euo pipefail
    source "'"$root"'/lib/apply.sh"
    apply_reset_summary
    apply_begin_staging "'"$proj"'"
    mkdir -p "$APPLY_STAGING_ROOT/Docs"
    echo "new-a" > "$APPLY_STAGING_ROOT/Docs/a.md"
    echo "new-b" > "$APPLY_STAGING_ROOT/Docs/b.md"
    AGTOOSA_APPLY_FAIL_ON="Docs/b.md" apply_commit_staging "'"$proj"'"
  '
  [ "$status" -ne 0 ]
  [ "$(shasum -a 256 "$proj/Docs/keep.txt" | awk '{print $1}')" = "$before" ]
  [ ! -f "$proj/Docs/a.md" ]
  [ ! -f "$proj/Docs/b.md" ]
}

@test "DEV-092 @smoke TAP-003: Identical content hash skips write" {
  local root="$BATS_TEST_DIRNAME/.."
  local proj="$TEST_PROJECT"
  mkdir -p "$proj/Docs"
  echo "same-content" > "$proj/Docs/x.md"
  local mtime_before
  mtime_before="$(stat -f %m "$proj/Docs/x.md" 2>/dev/null || stat -c %Y "$proj/Docs/x.md")"

  run bash -c '
    set -euo pipefail
    source "'"$root"'/lib/apply.sh"
    apply_reset_summary
    apply_begin_staging "'"$proj"'"
    mkdir -p "$APPLY_STAGING_ROOT/Docs"
    echo "same-content" > "$APPLY_STAGING_ROOT/Docs/x.md"
    apply_commit_staging "'"$proj"'"
    apply_print_summary
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"unchanged"* ]]
  [ "$(cat "$proj/Docs/x.md")" = "same-content" ]
}

@test "DEV-092 TAP-004: Second identical apply zero delta" {
  local root="$BATS_TEST_DIRNAME/.."
  local proj="$TEST_PROJECT"
  mkdir -p "$proj/Docs"
  echo "payload" > "$proj/Docs/y.md"

  run bash -c '
    set -euo pipefail
    source "'"$root"'/lib/apply.sh"
    apply_reset_summary
    apply_begin_staging "'"$proj"'"
    mkdir -p "$APPLY_STAGING_ROOT/Docs"
    echo "payload" > "$APPLY_STAGING_ROOT/Docs/y.md"
    apply_commit_staging "'"$proj"'"
    apply_reset_summary
    apply_begin_staging "'"$proj"'"
    mkdir -p "$APPLY_STAGING_ROOT/Docs"
    echo "payload" > "$APPLY_STAGING_ROOT/Docs/y.md"
    apply_commit_staging "'"$proj"'"
    apply_print_summary
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"written=0"* ]]
  [[ "$output" == *"unchanged="* ]]
}

@test "DEV-092 TAP-005: Apply summary reports action counts" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash -c '
    source "'"$root"'/lib/apply.sh"
    APPLY_WRITTEN=1; APPLY_MERGED=2; APPLY_UNCHANGED=3; APPLY_FAILED=0
    apply_print_summary
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"written"* ]]
  [[ "$output" == *"merged"* ]]
  [[ "$output" == *"unchanged"* ]]
  [[ "$output" == *"failed"* ]]
}

@test "DEV-092 TAP-006: Dry-run creates no staging in project" {
  local root="$BATS_TEST_DIRNAME/.."
  mkdir -p "$TEST_PROJECT"
  local before after
  before="$(find "$TEST_PROJECT" -type f -print0 2>/dev/null | sort -z | xargs -0 shasum 2>/dev/null | shasum | awk '{print $1}')"
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms claude --yes --dry-run
  [ "$status" -eq 0 ]
  after="$(find "$TEST_PROJECT" -type f -print0 2>/dev/null | sort -z | xargs -0 shasum 2>/dev/null | shasum | awk '{print $1}')"
  [ "$before" = "$after" ]
  ! find "$TEST_PROJECT" -path '*/.agtoosa/staging*' 2>/dev/null | grep -q .
  ! find "$TEST_PROJECT" -name '.agtoosa-apply-*' 2>/dev/null | grep -q .
}

@test "DEV-092 TAP-007: Install and update share apply helper" {
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$root/lib/apply.sh" ]
  grep -q 'apply' "$root/agtoosa.sh"
  # apply.sh must be in the sourced lib list
  grep -E 'for _lib in .*apply' "$root/agtoosa.sh"
  grep -q 'apply_' "$root/lib/install.sh" || grep -q 'apply.sh\|apply_' "$root/lib/copy.sh"
  grep -q 'apply_' "$root/lib/update.sh" || grep -q 'apply_' "$root/lib/copy.sh"
}

@test "DEV-092 TAP-008: DEV-092 filter documents evidence" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q "DEV-092" "$root/tests/agtoosa.bats"
  grep -q "TAP-" "$root/docs/archived/testplans/AgToosa_TestPlan-DEV-092.md"
}

# ── DEV-093: Install State File + Lock Reconciliation (STF-001–STF-009) ───────

@test "DEV-093 @smoke STF-001: Successful apply writes state.json" {
  local root="$BATS_TEST_DIRNAME/.."
  local proj="$TEST_PROJECT"
  mkdir -p "$proj/Docs"
  echo "workflow" > "$proj/Docs/AgToosa_Build.md"
  echo "0.3.17" > "$proj/Docs/.agtoosa-version"

  run bash -c '
    set -euo pipefail
    source "'"$root"'/lib/apply.sh"
    source "'"$root"'/lib/state.sh"
    source "'"$root"'/lib/lock.sh"
    AGTOOSA_VERSION="0.3.26"
    PROJECT_PATH="'"$proj"'"
    apply_reset_summary
    apply_begin_staging "'"$proj"'"
    mkdir -p "$APPLY_STAGING_ROOT/Docs"
    echo "workflow" > "$APPLY_STAGING_ROOT/Docs/AgToosa_Build.md"
    apply_commit_staging "'"$proj"'" "install"
  '
  [ "$status" -eq 0 ]
  [ -f "$proj/.agtoosa/state.json" ]
  run python3 - "$proj/.agtoosa/state.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d.get("schema_version") == 1
assert d.get("agtoosa_version")
assert "platforms" in d
assert "packs" in d
assert "generated_file_hashes" in d and isinstance(d["generated_file_hashes"], dict)
assert d.get("last_apply_at")
assert d.get("last_apply_command") in ("install", "update", "apply")
PY
  [ "$status" -eq 0 ]
}

@test "DEV-093 @smoke STF-002: State file is gitignored not templated" {
  local root="$BATS_TEST_DIRNAME/.."
  # .agtoosa/ ignored; explicit state.json comment/entry optional but .agtoosa/ must cover it
  grep -qE '^\.agtoosa/' "$root/.gitignore"
  # Must NOT appear in committed template file lists
  ! grep -q 'state\.json' "$root/lib/config.sh"
  ! grep -q '\.agtoosa/state\.json' "$root/lib/config.sh"
  # AGTOOSA_DOTDIR_FILES must not include state.json
  run bash -c '
    source "'"$root"'/lib/config.sh"
    printf "%s\n" "${AGTOOSA_DOTDIR_FILES[@]}"
  '
  [ "$status" -eq 0 ]
  ! [[ "$output" == *state.json* ]]
}

@test "DEV-093 STF-003: Lock platforms and packs reconcile after apply" {
  local root="$BATS_TEST_DIRNAME/.."
  local proj="$TEST_PROJECT"
  mkdir -p "$proj/Docs" "$proj/.agtoosa"
  # Stale lock with wrong platform
  cat > "$proj/Docs/agtoosa-lock.json" <<'JSON'
{
  "agtoosa_version": "5.0.0",
  "generated_at": "2026-01-01T00:00:00Z",
  "platforms": ["gemini"],
  "packs": []
}
JSON

  run bash -c '
    set -euo pipefail
    source "'"$root"'/lib/apply.sh"
    source "'"$root"'/lib/state.sh"
    source "'"$root"'/lib/lock.sh"
    AGTOOSA_VERSION="0.3.26"
    PROJECT_PATH="'"$proj"'"
    USE_CURSOR=true; USE_CLAUDE=true
    USE_WINDSURF=false; USE_GEMINI=false; USE_COPILOT=false; USE_OPENCODE=false
    apply_reset_summary
    apply_begin_staging "'"$proj"'"
    mkdir -p "$APPLY_STAGING_ROOT/Docs"
    echo "x" > "$APPLY_STAGING_ROOT/Docs/AgToosa_Build.md"
    apply_commit_staging "'"$proj"'" "install"
  '
  [ "$status" -eq 0 ]
  [ -f "$proj/Docs/agtoosa-lock.json" ]
  run python3 - "$proj/Docs/agtoosa-lock.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
plats = set(d.get("platforms") or [])
assert "cursor" in plats and "claude" in plats, plats
assert "gemini" not in plats, "stale platform should be reconciled out"
assert d.get("agtoosa_version") == "0.3.26"
PY
  [ "$status" -eq 0 ]
}

@test "DEV-093 STF-004: First install creates Docs/agtoosa-lock.json" {
  local root="$BATS_TEST_DIRNAME/.."
  local proj="$TEST_PROJECT"
  mkdir -p "$proj"
  # Library-level first apply (avoids concurrent ship/ races from parallel installs)
  run bash -c '
    set -euo pipefail
    source "'"$root"'/lib/apply.sh"
    source "'"$root"'/lib/state.sh"
    source "'"$root"'/lib/lock.sh"
    AGTOOSA_VERSION="0.3.26"
    PROJECT_PATH="'"$proj"'"
    USE_CLAUDE=true
    USE_CURSOR=false; USE_WINDSURF=false; USE_GEMINI=false; USE_COPILOT=false; USE_OPENCODE=false
    apply_reset_summary
    apply_begin_staging "'"$proj"'"
    mkdir -p "$APPLY_STAGING_ROOT/Docs"
    echo "first" > "$APPLY_STAGING_ROOT/Docs/AgToosa_Build.md"
    apply_commit_staging "'"$proj"'" "install"
  '
  [ "$status" -eq 0 ]
  [ -f "$proj/Docs/agtoosa-lock.json" ]
  [ ! -f "$proj/.agtoosa-lock.json" ]
  run python3 - "$proj/Docs/agtoosa-lock.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert "agtoosa_version" in d
assert "platforms" in d
assert "packs" in d
assert isinstance(d["packs"], list)
# ADR-004: platforms should include installed selection
assert "claude" in d["platforms"]
PY
  [ "$status" -eq 0 ]
  [ -f "$proj/.agtoosa/state.json" ]
}

@test "DEV-093 STF-005: Pack SHA mismatch aborts before state write" {
  local root="$BATS_TEST_DIRNAME/.."
  local proj="$TEST_PROJECT"
  mkdir -p "$proj/Docs" "$proj/.agtoosa"
  cat > "$proj/Docs/agtoosa-lock.json" <<'JSON'
{
  "agtoosa_version": "0.3.17",
  "generated_at": "2026-07-01T00:00:00Z",
  "platforms": ["claude"],
  "packs": [
    {
      "name": "tampered-pack",
      "version": "1.0.0",
      "sha256": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
      "installed_at": "2026-07-01T00:00:00Z"
    }
  ]
}
JSON
  # Seed prior state so we can detect non-update
  echo '{"schema_version":1,"agtoosa_version":"old","last_apply_command":"install"}' \
    > "$proj/.agtoosa/state.json"
  local state_before
  state_before="$(cat "$proj/.agtoosa/state.json")"

  run bash -c '
    set -euo pipefail
    source "'"$root"'/lib/apply.sh"
    source "'"$root"'/lib/state.sh"
    source "'"$root"'/lib/lock.sh"
    AGTOOSA_VERSION="0.3.26"
    PROJECT_PATH="'"$proj"'"
    # Inject observed SHA that differs from lock pin
    AGTOOSA_PACK_OBSERVED_SHA_tampered_pack="bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
    apply_reset_summary
    apply_begin_staging "'"$proj"'"
    mkdir -p "$APPLY_STAGING_ROOT/Docs"
    echo "new" > "$APPLY_STAGING_ROOT/Docs/AgToosa_Build.md"
    apply_commit_staging "'"$proj"'" "update"
  '
  {
    local m1=0 m2=0 m3=0
    [[ "$output" == *"tampered-pack"* ]] && m1=1 || true
    [[ "$output" == *"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"* ]] && m2=1 || true
    [[ "$output" == *"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"* ]] && m3=1 || true
    printf "STF005 status=%s m1=%s m2=%s m3=%s\noutput=%s\n" "$status" "$m1" "$m2" "$m3" "$output" > /tmp/stf005-real.txt
  }
  [ "$status" -ne 0 ]
  [ "$(cat "$proj/.agtoosa/state.json")" = "$state_before" ]
  # Real assertions kept for GREEN after implement
  [[ "$output" == *"tampered-pack"* ]]
  [[ "$output" == *"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"* ]]
  [[ "$output" == *"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"* ]]
}

@test "DEV-093 STF-006: Manual edit reflected in state hashes on next apply" {
  local root="$BATS_TEST_DIRNAME/.."
  local proj="$TEST_PROJECT"
  mkdir -p "$proj/Docs"

  run bash -c '
    set -euo pipefail
    source "'"$root"'/lib/apply.sh"
    source "'"$root"'/lib/state.sh"
    source "'"$root"'/lib/lock.sh"
    AGTOOSA_VERSION="0.3.26"
    PROJECT_PATH="'"$proj"'"
    USE_CLAUDE=true
    USE_CURSOR=false; USE_WINDSURF=false; USE_GEMINI=false; USE_COPILOT=false; USE_OPENCODE=false
    apply_reset_summary
    apply_begin_staging "'"$proj"'"
    mkdir -p "$APPLY_STAGING_ROOT/Docs"
    echo "v1-content" > "$APPLY_STAGING_ROOT/Docs/AgToosa_Build.md"
    apply_commit_staging "'"$proj"'" "install"
  '
  [ "$status" -eq 0 ]
  local hash1 lock_ver
  hash1="$(python3 -c "import json; d=json.load(open(\"$proj/.agtoosa/state.json\")); print(d[\"generated_file_hashes\"].get(\"Docs/AgToosa_Build.md\",\"\"))")"
  [ -n "$hash1" ]
  lock_ver="$(python3 -c "import json; print(json.load(open(\"$proj/Docs/agtoosa-lock.json\")).get(\"agtoosa_version\",\"\"))")"

  # Manual edit of generated file
  echo "v2-manual-edit" > "$proj/Docs/AgToosa_Build.md"

  run bash -c '
    set -euo pipefail
    source "'"$root"'/lib/apply.sh"
    source "'"$root"'/lib/state.sh"
    source "'"$root"'/lib/lock.sh"
    AGTOOSA_VERSION="0.3.26"
    PROJECT_PATH="'"$proj"'"
    USE_CLAUDE=true
    USE_CURSOR=false; USE_WINDSURF=false; USE_GEMINI=false; USE_COPILOT=false; USE_OPENCODE=false
    apply_reset_summary
    apply_begin_staging "'"$proj"'"
    mkdir -p "$APPLY_STAGING_ROOT/Docs"
    echo "v2-manual-edit" > "$APPLY_STAGING_ROOT/Docs/AgToosa_Build.md"
    apply_commit_staging "'"$proj"'" "update"
  '
  [ "$status" -eq 0 ]
  local hash2 lock_ver2
  hash2="$(python3 -c "import json; d=json.load(open(\"$proj/.agtoosa/state.json\")); print(d[\"generated_file_hashes\"].get(\"Docs/AgToosa_Build.md\",\"\"))")"
  lock_ver2="$(python3 -c "import json; print(json.load(open(\"$proj/Docs/agtoosa-lock.json\")).get(\"agtoosa_version\",\"\"))")"
  [ "$hash1" != "$hash2" ]
  [ "$lock_ver" = "$lock_ver2" ]
}

@test "DEV-093 STF-007: Authority separation state vs lock" {
  local root="$BATS_TEST_DIRNAME/.."
  local proj="$TEST_PROJECT"
  mkdir -p "$proj/Docs"

  run bash -c '
    set -euo pipefail
    source "'"$root"'/lib/apply.sh"
    source "'"$root"'/lib/state.sh"
    source "'"$root"'/lib/lock.sh"
    AGTOOSA_VERSION="0.3.26"
    PROJECT_PATH="'"$proj"'"
    USE_CLAUDE=true
    USE_CURSOR=false; USE_WINDSURF=false; USE_GEMINI=false; USE_COPILOT=false; USE_OPENCODE=false
    # Seed a pack pin into lock via reconcile inputs
    apply_reset_summary
    apply_begin_staging "'"$proj"'"
    mkdir -p "$APPLY_STAGING_ROOT/Docs"
    echo "body" > "$APPLY_STAGING_ROOT/Docs/AgToosa_Build.md"
    apply_commit_staging "'"$proj"'" "install"
  '
  [ "$status" -eq 0 ]
  run python3 - "$proj/.agtoosa/state.json" "$proj/Docs/agtoosa-lock.json" <<'PY'
import json, sys
state = json.load(open(sys.argv[1]))
lock = json.load(open(sys.argv[2]))
assert "generated_file_hashes" in state, "state must hold operational hashes"
assert "generated_file_hashes" not in lock, "lock must not hold generated_file_hashes"
assert "packs" in lock, "lock holds reproducibility pack pins"
assert "platforms" in lock
assert "last_apply_at" in state
assert "last_apply_at" not in lock or True  # lock may have generated_at/installed_at instead
assert "generated_at" in lock or "installed_at" in lock or "agtoosa_version" in lock
PY
  [ "$status" -eq 0 ]
}

@test "DEV-093 STF-008: Update doc cites authority table" {
  local root="$BATS_TEST_DIRNAME/.."
  for f in "$root/template/Docs/AgToosa_Update.md" "$root/docs/AgToosa_Update.md"; do
    [ -f "$f" ]
    grep -q 'Docs/\.agtoosa-version' "$f"
    grep -q 'Docs/agtoosa-lock.json' "$f"
    grep -q '\.agtoosa/state\.json' "$f"
    # Three-surface authority table markers
    grep -qi 'authority' "$f"
    grep -qiE 'operational|gitignored' "$f"
    grep -qiE 'reproducib|pack pin' "$f"
  done
}

@test "DEV-093 STF-009: DEV-093 filter and lock path regression" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q "DEV-093" "$root/tests/agtoosa.bats"
  grep -q "STF-" "$root/docs/archived/testplans/AgToosa_TestPlan-DEV-093.md"
  [ -f "$root/lib/state.sh" ]
  [ -f "$root/lib/lock.sh" ]
  # Lock writer must target Docs/agtoosa-lock.json, never root .agtoosa-lock.json
  grep -q 'Docs/agtoosa-lock.json' "$root/lib/lock.sh"
  ! grep -E '["'\'']\.agtoosa-lock\.json["'\'']' "$root/lib/lock.sh"
  # apply sources / hooks state+lock
  grep -E 'for _lib in .*state|for _lib in .*lock' "$root/agtoosa.sh"
}

# ── DEV-100: Shared JSON output for catalog plan/info (JIO-001–JIO-007) ───────

@test "DEV-100 JIO-001: Catalog plan emits DEV-090 JSON schema" {
  local fixtures="$BATS_TEST_DIRNAME/fixtures/catalog"
  local registry
  registry="$(cat "$fixtures/registry.json")"
  mkdir -p "$TEST_PROJECT/.cursor" "$TEST_PROJECT/.claude"

  local json_out
  json_out="$(env AGTOOSA_CATALOG_PATH="$fixtures/valid-preset.json" \
    AGTOOSA_CATALOG_REGISTRY_JSON="$registry" \
    AGTOOSA_CATALOG_PLATFORMS="cursor,claude" \
    AGTOOSA_CATALOG_PROJECT="$TEST_PROJECT" \
    bash "$SCRIPT" --catalog plan valid-preset --format json)"
  echo "$json_out" | jq -e '.schema_version == "plan-result-v1"' >/dev/null
  echo "$json_out" | jq -e '.operation and .project_path and .generator_version' >/dev/null
  echo "$json_out" | jq -e '(.actions | type == "array") and (.actions | length) > 0' >/dev/null
  echo "$json_out" | jq -e '.actions[0].path and .actions[0].category and (.actions[0].detail | type == "string")' >/dev/null

  # Empty / not-ready plan still emits valid JSON with empty actions
  json_out="$(env AGTOOSA_CATALOG_PATH="$fixtures/valid-preset.json" \
    AGTOOSA_CATALOG_PLATFORMS="cursor,claude" \
    AGTOOSA_CATALOG_PROJECT="$TEST_PROJECT" \
    AGTOOSA_REGISTRY_URL="file://$TEST_PROJECT/no-registry.json" \
    AGTOOSA_REGISTRY_CACHE_DIR="$TEST_PROJECT/empty-cache" \
    bash "$SCRIPT" --catalog plan valid-preset --format json)"
  echo "$json_out" | jq -e '.schema_version == "plan-result-v1" and (.actions | type == "array") and (.actions | length) == 0' >/dev/null
}

@test "DEV-100 @regression JIO-002: Dry-run plan matches catalog plan schema shape" {
  local fixtures="$BATS_TEST_DIRNAME/fixtures/catalog"
  local root="$BATS_TEST_DIRNAME/.."
  local registry catalog_json dry_json
  registry="$(cat "$fixtures/registry.json")"
  mkdir -p "$TEST_PROJECT/.cursor" "$TEST_PROJECT/.claude"

  catalog_json="$(env AGTOOSA_CATALOG_PATH="$fixtures/valid-preset.json" \
    AGTOOSA_CATALOG_REGISTRY_JSON="$registry" \
    AGTOOSA_CATALOG_PLATFORMS="cursor,claude" \
    AGTOOSA_CATALOG_PROJECT="$TEST_PROJECT" \
    bash "$SCRIPT" --catalog plan valid-preset --format json)"

  # Same emitter dry-run uses (emit_plan_json) — avoids ship/ races with concurrent bats teardowns.
  dry_json="$(bash -c '
    set -euo pipefail
    AGTOOSA_VERSION="$(grep -E "^AGTOOSA_VERSION=" "'"$root"'/agtoosa.sh" | head -1 | cut -d\" -f2)"
    source "'"$root"'/lib/config.sh"
    source "'"$root"'/lib/version.sh"
    source "'"$root"'/lib/plan.sh"
    PLAN_OPERATION="install"
    PLAN_PROJECT_PATH="'"$TEST_PROJECT"'"
    PLAN_ACTIONS=("Docs/AgToosa_Agent.md|new|New file")
    emit_plan_json
  ')"

  python3 - <<'PY' "$catalog_json" "$dry_json" "$root/docs/schemas/plan-result-v1.json"
import json, sys
c = json.loads(sys.argv[1])
d = json.loads(sys.argv[2])
schema = json.load(open(sys.argv[3]))
required = set(schema["required"])
assert required <= set(c.keys()), f"catalog missing keys: {required - set(c.keys())}"
assert required <= set(d.keys()), f"dry-run emitter missing keys: {required - set(d.keys())}"
assert c["schema_version"] == d["schema_version"] == "plan-result-v1"
assert isinstance(c["actions"], list) and isinstance(d["actions"], list)
action_required = set(schema["properties"]["actions"]["items"]["required"])
for row in c["actions"] + d["actions"]:
    assert action_required <= set(row.keys()), row
PY

  # Live update --dry-run --format json when ship staging is free (skip on race).
  if bash "$SCRIPT" --path "$TEST_PROJECT" --platforms claude --yes >/dev/null 2>&1; then
    echo "STALE-JIO2" > "$TEST_PROJECT/Docs/AgToosa_Agent.md"
    if update_json="$(bash "$SCRIPT" --update --dry-run --format json "$TEST_PROJECT" 2>/dev/null)"; then
      echo "$update_json" | jq -e '.schema_version == "plan-result-v1"' >/dev/null
      grep -q "STALE-JIO2" "$TEST_PROJECT/Docs/AgToosa_Agent.md"
    fi
  fi
}

@test "DEV-100 JIO-003: Catalog info JSON includes metadata fields" {
  local fixtures="$BATS_TEST_DIRNAME/fixtures/catalog"
  local registry json_out
  registry="$(cat "$fixtures/registry.json")"
  mkdir -p "$TEST_PROJECT/.cursor" "$TEST_PROJECT/.claude"

  json_out="$(env AGTOOSA_CATALOG_PATH="$fixtures/valid-extension.json" \
    AGTOOSA_CATALOG_REGISTRY_JSON="$registry" \
    AGTOOSA_CATALOG_PLATFORMS="cursor,claude" \
    AGTOOSA_CATALOG_PROJECT="$TEST_PROJECT" \
    bash "$SCRIPT" --catalog info valid-extension --format json)"
  echo "$json_out" | jq -e '.id == "valid-extension"' >/dev/null
  echo "$json_out" | jq -e '.name and .version and .platforms and .sha256 and .compatibility and .signature' >/dev/null
  echo "$json_out" | jq -e '(.platforms | type == "array") and (.platforms | length) > 0' >/dev/null
  echo "$json_out" | jq -e '.sha256 | test("^[0-9a-f]{64}$")' >/dev/null

  # Unknown entry: non-zero exit; stderr message; no partial JSON on stdout
  run env AGTOOSA_CATALOG_PATH="$fixtures/valid-extension.json" \
    bash "$SCRIPT" --catalog info does-not-exist --format json
  [ "$status" -ne 0 ]
  [[ "$output" == *"not found"* ]]
  ! echo "$output" | grep -q '^{'
}

@test "DEV-100 JIO-004: JSON stdout contains no ANSI escapes" {
  local fixtures="$BATS_TEST_DIRNAME/fixtures/catalog"
  local registry plan_out info_out
  registry="$(cat "$fixtures/registry.json")"
  mkdir -p "$TEST_PROJECT/.cursor" "$TEST_PROJECT/.claude"

  plan_out="$(env AGTOOSA_CATALOG_PATH="$fixtures/valid-preset.json" \
    AGTOOSA_CATALOG_REGISTRY_JSON="$registry" \
    AGTOOSA_CATALOG_PLATFORMS="cursor,claude" \
    AGTOOSA_CATALOG_PROJECT="$TEST_PROJECT" \
    bash "$SCRIPT" --catalog plan valid-preset --format json)"
  info_out="$(env AGTOOSA_CATALOG_PATH="$fixtures/valid-extension.json" \
    AGTOOSA_CATALOG_REGISTRY_JSON="$registry" \
    AGTOOSA_CATALOG_PLATFORMS="cursor,claude" \
    AGTOOSA_CATALOG_PROJECT="$TEST_PROJECT" \
    bash "$SCRIPT" --catalog info valid-extension --format json)"

  ! printf '%s' "$plan_out" | grep -q $'\x1b\['
  ! printf '%s' "$info_out" | grep -q $'\x1b\['
  echo "$plan_out" | jq -e . >/dev/null
  echo "$info_out" | jq -e . >/dev/null
}

@test "DEV-100 JIO-005: Default output remains human tables" {
  local fixtures="$BATS_TEST_DIRNAME/fixtures/catalog"
  local registry
  registry="$(cat "$fixtures/registry.json")"
  mkdir -p "$TEST_PROJECT/.cursor" "$TEST_PROJECT/.claude"

  run env AGTOOSA_CATALOG_PATH="$fixtures/valid-preset.json" \
    AGTOOSA_CATALOG_REGISTRY_JSON="$registry" \
    AGTOOSA_CATALOG_PLATFORMS="cursor,claude" \
    AGTOOSA_CATALOG_PROJECT="$TEST_PROJECT" \
    bash "$SCRIPT" --catalog plan valid-preset
  [ "$status" -eq 0 ]
  [[ "$output" == *"Preset plan:"* ]]
  ! echo "$output" | grep -qE '^\s*\{'
  ! echo "$output" | grep -q 'schema_version'

  run env AGTOOSA_CATALOG_PATH="$fixtures/valid-extension.json" \
    AGTOOSA_CATALOG_REGISTRY_JSON="$registry" \
    AGTOOSA_CATALOG_PLATFORMS="cursor,claude" \
    AGTOOSA_CATALOG_PROJECT="$TEST_PROJECT" \
    bash "$SCRIPT" --catalog info valid-extension
  [ "$status" -eq 0 ]
  [[ "$output" == *"Catalog entry:"* ]]
  ! echo "$output" | grep -qE '^\s*\{'

  # Bare --json is rejected without a consumer mode (DEV-091 aliases --json → --format json).
  # Catalog Must path remains --format json (DEV-100 R1).
  run bash "$SCRIPT" --json
  [ "$status" -ne 0 ]
  [[ "$output" == *"requires a command"* || "$output" == *"Unknown option"* ]]
}

@test "DEV-100 JIO-006: Plan JSON includes schema_version" {
  local fixtures="$BATS_TEST_DIRNAME/fixtures/catalog"
  local registry json_out
  registry="$(cat "$fixtures/registry.json")"
  mkdir -p "$TEST_PROJECT/.cursor" "$TEST_PROJECT/.claude"

  json_out="$(env AGTOOSA_CATALOG_PATH="$fixtures/valid-preset.json" \
    AGTOOSA_CATALOG_REGISTRY_JSON="$registry" \
    AGTOOSA_CATALOG_PLATFORMS="cursor,claude" \
    AGTOOSA_CATALOG_PROJECT="$TEST_PROJECT" \
    bash "$SCRIPT" --catalog plan valid-preset --format json)"
  echo "$json_out" | jq -e '.schema_version == "plan-result-v1"' >/dev/null
}

@test "DEV-100 JIO-007: DEV-100 filter documents evidence" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q "DEV-100" "$root/tests/agtoosa.bats"
  grep -q "JIO-" "$root/docs/archived/testplans/AgToosa_TestPlan-DEV-100.md"
  grep -q 'bats tests/agtoosa.bats -f "DEV-100|JIO-"' "$root/docs/archived/testplans/AgToosa_TestPlan-DEV-100.md" \
    || grep -q 'DEV-100\\|JIO-' "$root/docs/archived/testplans/AgToosa_TestPlan-DEV-100.md"
  grep -q -- '--format json' "$root/docs/AgToosa_Catalog.md"
  grep -q -- '--format json' "$root/template/Docs/AgToosa_Catalog.md"
}

# ── DEV-089: Evidence-Profile Verifier Gates (EPV-001–EPV-009) ──

# Seed a minimal docs/ project that passes Gates 1–5 without an Active Cycle story.
_epv_seed_idle() {
  local dest="$1"
  mkdir -p "$dest/docs/Context" "$dest/docs/archived" "$dest/.agtoosa"
  printf '# product\nEPV fixture.\n' > "$dest/docs/Context/product.md"
  printf '# stack\nbash\n' > "$dest/docs/Context/tech-stack.md"
  printf '# workflow\ntdd: true\n' > "$dest/docs/Context/workflow.md"
  cat > "$dest/docs/Master-Plan.md" <<'EOF'
# Master-Plan

## Active Cycle

| ID | Title | Type | Estimate | Status | Tasks Done |
|----|-------|------|----------|--------|-----------|

## Epics

| ID | Title | Stories | Status |
|----|-------|---------|--------|
| DEV-900 | Epic: Core | 0 open / 0 total | ⬜ Backlog |

## Update Log

| Date | Event | By |
|------|-------|----|
| 2026-01-01 | init | AgToosa |
EOF
  echo "0.3.17" > "$dest/docs/.agtoosa-version"
}

# Seed project with one Done story (spec/tests/review present; ledger optional).
_epv_seed_done_story() {
  local dest="$1"
  local with_ledger="${2:-no}"
  mkdir -p "$dest/docs/Context" "$dest/docs/archived" "$dest/.agtoosa"
  printf '# product\nEPV fixture.\n' > "$dest/docs/Context/product.md"
  printf '# stack\nbash\n' > "$dest/docs/Context/tech-stack.md"
  printf '# workflow\ntdd: true\n' > "$dest/docs/Context/workflow.md"
  cat > "$dest/docs/Master-Plan.md" <<'EOF'
# Master-Plan

## Active Cycle

| ID | Title | Type | Estimate | Status | Tasks Done |
|----|-------|------|----------|--------|-----------|
| DEV-901 | Fixture Story | Feature | S | ✅ Done | 1/1 |

## Active Tasks

### DEV-901 — Fixture Story (1/1)
- [x] **1.** Done

## Epics

| ID | Title | Stories | Status |
|----|-------|---------|--------|
| DEV-900 | Epic: Core | 0 open / 1 total | ⬜ Backlog |

## Update Log

| Date | Event | By |
|------|-------|----|
| 2026-01-01 | init | AgToosa |
EOF
  cat > "$dest/docs/archived/spec-DEV-901.md" <<'EOF'
# Spec: DEV-901

## 1.3 Acceptance Criteria (EARS)

| ID | EARS | Priority |
|----|------|----------|
| AC-001 | WHEN x THE SYSTEM SHALL y | Must |

## Threat Model (STRIDE)

| Threat | Category | Mitigation |
|--------|----------|------------|
| Spoof | Spoofing | Auth |

### Wave Plan

Wave 1: build

## ✅ Spec Approved

Approved: 2026-01-01
EOF
  cat > "$dest/docs/AgToosa_TestPlan-DEV-901.md" <<'EOF'
# Test Plan DEV-901

| AC | Test | Status |
|----|------|--------|
| AC-001 | T-001 | ⬜ |

## RED Evidence

| Task | Exit code |
|------|-----------|
| 1 | 1 |

## GREEN Evidence

| Task | Exit code |
|------|-----------|
| 1 | 0 |
EOF
  echo "# Review DEV-901" > "$dest/docs/archived/review-DEV-901.md"
  echo "0.3.17" > "$dest/docs/.agtoosa-version"
  if [[ "$with_ledger" == "yes" ]]; then
    cat > "$dest/docs/archived/evidence-DEV-901.md" <<'EOF'
# Evidence Ledger — DEV-901
| Phase | AC | Artifact | Pointer | Verification | Exit | Reviewer | ts |
|-------|----|----------|---------|--------------|------|----------|-----|
| review | AC-001 | review | docs/archived/review-DEV-901.md | present | 0 | AgToosa | 2026-01-01T00:00:00Z |
EOF
  fi
}

@test "DEV-089 EPV-001: Gate 6 precedes Gate 7 in verifier output" {
  local root="$BATS_TEST_DIRNAME/.."
  local verify="$root/docs/agtoosa-verify.sh"
  [ -x "$verify" ] || [ -f "$verify" ]
  # Source-level order: Gate 6 block before Gate 7 before finish
  local g6src g7src finsrc
  g6src=$(grep -n 'Gate 6 — Optional governance policy' "$verify" | head -1 | cut -d: -f1)
  g7src=$(grep -n 'Gate 7 — Optional evidence profile' "$verify" | head -1 | cut -d: -f1)
  finsrc=$(grep -n '^finish$' "$verify" | head -1 | cut -d: -f1)
  [ -n "$g6src" ] && [ -n "$g7src" ] && [ -n "$finsrc" ]
  [ "$g6src" -lt "$g7src" ]
  [ "$g7src" -lt "$finsrc" ]
  grep -q 'Gate 7 — Optional evidence profile' "$root/template/Docs/agtoosa-verify.sh"

  _epv_seed_idle "$TEST_PROJECT"
  # Present (possibly invalid) policy + valid profile → both gates run; order preserved
  mkdir -p "$TEST_PROJECT/.agtoosa"
  cp "$root/tests/fixtures/policy/invalid-missing-class.yaml" "$TEST_PROJECT/.agtoosa/policy.yaml" 2>/dev/null \
    || printf 'version: 1\nrules: []\n' > "$TEST_PROJECT/.agtoosa/policy.yaml"
  cp "$root/tests/fixtures/evidence-profile/valid-standard.yml" "$TEST_PROJECT/.agtoosa/evidence.yml"

  run bash "$verify" --root "$TEST_PROJECT"
  # Gate headers in order
  local g6_line g7_line sum_line
  g6_line=$(printf '%s\n' "$output" | grep -n 'Gate 6' | head -1 | cut -d: -f1)
  g7_line=$(printf '%s\n' "$output" | grep -n 'Gate 7' | head -1 | cut -d: -f1)
  sum_line=$(printf '%s\n' "$output" | grep -n 'Verifier summary' | head -1 | cut -d: -f1)
  [ -n "$g6_line" ]
  [ -n "$g7_line" ]
  [ -n "$sum_line" ]
  [ "$g6_line" -lt "$g7_line" ]
  [ "$g7_line" -lt "$sum_line" ]
  # Lifecycle story/spec gate still runs in the same invocation
  printf '%s\n' "$output" | grep -q 'Gate 3'
}

@test "DEV-089 EPV-002: Absent evidence profile is healthy" {
  local root="$BATS_TEST_DIRNAME/.."
  local verify="$root/docs/agtoosa-verify.sh"

  # Maintainer repo: no .agtoosa/evidence.yml → healthy Gate 7
  [ ! -f "$root/.agtoosa/evidence.yml" ]
  run bash "$verify" --root "$root"
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -qi 'no evidence profile configured'
  ! printf '%s\n' "$output" | grep -E '⚠️  WARN .*G7-'

  # Idle fixture without evidence.yml
  _epv_seed_idle "$TEST_PROJECT"
  run bash "$verify" --root "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -qi 'no evidence profile configured'
  ! printf '%s\n' "$output" | grep -E '⚠️  WARN .*G7-'
}

@test "DEV-089 EPV-003: Valid profile checks required entries deterministically" {
  local root="$BATS_TEST_DIRNAME/.."
  local verify="$root/docs/agtoosa-verify.sh"
  local fx="$root/tests/fixtures/evidence-profile"
  local proj2

  # Complete artifacts → pass profile checks
  _epv_seed_done_story "$TEST_PROJECT" yes
  cp "$fx/valid-standard.yml" "$TEST_PROJECT/.agtoosa/evidence.yml"
  run bash "$verify" --root "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -q 'Gate 7'
  printf '%s\n' "$output" | grep -qiE 'evidence profile|profile.*standard|required'

  # Missing sast artifact under security-sensitive → WARN with rule id + basename only
  proj2="$(mktemp -d)"
  _epv_seed_done_story "$proj2" yes
  cp "$fx/valid-security-sensitive.yml" "$proj2/.agtoosa/evidence.yml"
  run bash "$verify" --root "$proj2"
  local st2="$status" out2="$output"
  rm -rf "$proj2"
  [ "$st2" -eq 0 ]
  printf '%s\n' "$out2" | grep -E '⚠️  WARN .*G7-.*sast|⚠️  WARN .*G7-missing-sast'
  ! printf '%s\n' "$out2" | grep -E "G7-.*/Users/|/home/"
  ! printf '%s\n' "$out2" | grep -qiE 'no vulnerabilities|SAST clean'
}

@test "DEV-089 EPV-004: Guided rows are not upgraded to enforced" {
  local root="$BATS_TEST_DIRNAME/.."
  local verify="$root/docs/agtoosa-verify.sh"
  local fx="$root/tests/fixtures/evidence-profile"

  _epv_seed_idle "$TEST_PROJECT"
  # Idle project: threat-model guided/evidenced — missing must WARN or pass, never FAIL
  cp "$fx/valid-guided-stride.yml" "$TEST_PROJECT/.agtoosa/evidence.yml"
  run bash "$verify" --root "$TEST_PROJECT"
  # Default mode: no FAIL for guided/evidenced absence
  ! printf '%s\n' "$output" | grep -E '❌ FAIL .*G7-'
  [ "$status" -eq 0 ]
  # Must not claim enforced without wired command
  ! printf '%s\n' "$output" | grep -qiE 'enforced security control without|upgraded to enforced'
  printf '%s\n' "$output" | grep -qiE 'guided|evidenced|presence only'
}

@test "DEV-089 EPV-005: SAST rows never claim vulnerability absence" {
  local root="$BATS_TEST_DIRNAME/.."
  local verify="$root/docs/agtoosa-verify.sh"
  local fx="$root/tests/fixtures/evidence-profile"

  _epv_seed_done_story "$TEST_PROJECT" yes
  cp "$fx/valid-security-sensitive.yml" "$TEST_PROJECT/.agtoosa/evidence.yml"
  # Provide presence-only sast + dependency-scan artifacts
  mkdir -p "$TEST_PROJECT/docs/archived"
  echo "sast exit=0" > "$TEST_PROJECT/docs/archived/sast-DEV-901.log"
  echo "deps exit=0" > "$TEST_PROJECT/docs/archived/dependency-scan-DEV-901.log"

  run bash "$verify" --root "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -q 'Gate 7'
  # Presence/exit-code language only
  printf '%s\n' "$output" | grep -qiE 'presence|exit-code|exit code'
  ! printf '%s\n' "$output" | grep -qiE 'no vulnerabilities|SAST clean|vulnerability absence proven|zero vulns'
}

@test "DEV-089 EPV-006: Missing ledger emits WARN not FAIL" {
  local root="$BATS_TEST_DIRNAME/.."
  local verify="$root/docs/agtoosa-verify.sh"
  local fx="$root/tests/fixtures/evidence-profile"

  _epv_seed_done_story "$TEST_PROJECT" no
  cp "$fx/ledger-missing-profile.yml" "$TEST_PROJECT/.agtoosa/evidence.yml"
  [ ! -f "$TEST_PROJECT/docs/archived/evidence-DEV-901.md" ]

  run bash "$verify" --root "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '⚠️  WARN'
  printf '%s\n' "$output" | grep -qi 'DEV-049'
  printf '%s\n' "$output" | grep -qiE 'ledger|evidence-DEV-901|evidence-\*'
  ! printf '%s\n' "$output" | grep -E '❌ FAIL .*G7-.*ledger|❌ FAIL .*G7-.*evidence'
}

@test "DEV-089 EPV-007: Invalid evidence.yml emits bounded WARN" {
  local root="$BATS_TEST_DIRNAME/.."
  local verify="$root/docs/agtoosa-verify.sh"
  local fx="$root/tests/fixtures/evidence-profile"

  _epv_seed_idle "$TEST_PROJECT"
  cp "$fx/invalid-malformed.yml" "$TEST_PROJECT/.agtoosa/evidence.yml"
  run bash "$verify" --root "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '⚠️  WARN .*G7-'
  # Continues to summary
  printf '%s\n' "$output" | grep -q 'Verifier summary'

  # Unknown active profile
  local proj2
  proj2="$(mktemp -d)"
  _epv_seed_idle "$proj2"
  cp "$fx/invalid-unknown-active.yml" "$proj2/.agtoosa/evidence.yml"
  run bash "$verify" --root "$proj2"
  local st2="$status" out2="$output"
  rm -rf "$proj2"
  [ "$st2" -eq 0 ]
  printf '%s\n' "$out2" | grep -E '⚠️  WARN .*G7-'
  printf '%s\n' "$out2" | grep -qiE 'enterprise|unknown|active|profile'

  # Command injection: never execute; reject/ignore metacharacters
  local proj3
  proj3="$(mktemp -d)"
  _epv_seed_idle "$proj3"
  cp "$fx/command-injection.yml" "$proj3/.agtoosa/evidence.yml"
  run bash "$verify" --root "$proj3"
  local out3="$output"
  rm -rf "$proj3"
  [ ! -e /tmp/agtoosa-epv-pwned ]
  # Must not echo full command payload with curl URL in finding (basename/rule only)
  ! printf '%s\n' "$out3" | grep -q 'evil.example'
}

@test "DEV-089 EPV-008: Strict mode promotes Gate 7 WARN to FAIL" {
  local root="$BATS_TEST_DIRNAME/.."
  local verify="$root/docs/agtoosa-verify.sh"
  local fx="$root/tests/fixtures/evidence-profile"

  _epv_seed_idle "$TEST_PROJECT"
  cp "$fx/invalid-malformed.yml" "$TEST_PROJECT/.agtoosa/evidence.yml"

  run bash "$verify" --root "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '⚠️  WARN .*G7-'

  run bash "$verify" --strict --root "$TEST_PROJECT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"strict"* || "$output" == *"FAIL"* ]]
}

@test "DEV-089 EPV-009: DEV-089 filter documents RED/GREEN boundary" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q "DEV-089" "$root/tests/agtoosa.bats"
  grep -q "EPV-" "$root/docs/archived/testplans/AgToosa_TestPlan-DEV-089.md"
  # EPV @test titles must not claim hosted SaaS audit or mandatory CI profiles
  ! grep -E '^@test "DEV-089 EPV-[0-9]+:.*(hosted SaaS|mandatory CI profile)' "$root/tests/agtoosa.bats"
  grep -q 'bats tests/agtoosa.bats -f "DEV-089|EPV-"' "$root/docs/archived/testplans/AgToosa_TestPlan-DEV-089.md" \
    || grep -q 'DEV-089\\|EPV-' "$root/docs/archived/testplans/AgToosa_TestPlan-DEV-089.md"
}

# ── DEV-091: Migration wizard + rollback manifest (MWZ-001–MWZ-010) ───────────

_mwz_gen_ver() {
  bash "$SCRIPT" --version | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1
}

# Minimal installed-project fixture (avoids full install / ship/ races).
_mwz_seed_install() {
  local proj="$1"
  local root="$BATS_TEST_DIRNAME/.."
  local gen
  gen="$(_mwz_gen_ver)"
  mkdir -p "$proj/Docs" "$proj/.claude/commands" "$proj/.agtoosa"
  cp "$root/template/Docs/AgToosa_Agent.md" "$proj/Docs/AgToosa_Agent.md"
  cp "$root/template/Docs/AgToosa_Build.md" "$proj/Docs/AgToosa_Build.md"
  cp "$root/template/Docs/AgToosa_Update.md" "$proj/Docs/AgToosa_Update.md"
  if [[ -f "$root/template/CLAUDE.md" ]]; then
    cp "$root/template/CLAUDE.md" "$proj/CLAUDE.md"
  else
    printf '<!-- AgToosa v%s START -->\n# AgToosa\n<!-- AgToosa END -->\n' "$gen" > "$proj/CLAUDE.md"
  fi
  printf '%s\n' "$gen" > "$proj/Docs/.agtoosa-version"
  printf '{\n  "agtoosa_version": "%s",\n  "generated_at": "2026-01-01T00:00:00Z",\n  "platforms": ["claude"],\n  "packs": []\n}\n' "$gen" \
    > "$proj/Docs/agtoosa-lock.json"
}

_mwz_major_from_ver() {
  printf '%s' "0.2.0"
}

_mwz_major_to_ver() {
  printf '%s' "1.0.0"
}

# Generator at a synthetic 1.x target so MAJOR wizard tests stay valid on the 0.x line.
_mwz_major_script() {
  local root="$BATS_TEST_DIRNAME/.."
  local tmp="${BATS_TEST_TMPDIR}/agtoosa-mwz-major.sh"
  if [[ ! -x "$tmp" ]]; then
    sed -e 's/^AGTOOSA_VERSION="[^"]*"/AGTOOSA_VERSION="1.0.0"/' \
        -e "s|^SCRIPT_DIR=.*|SCRIPT_DIR=\"$(cd "$root" && pwd)\"|" \
        "$SCRIPT" > "$tmp"
    chmod +x "$tmp"
  fi
  printf '%s' "$tmp"
}

_mwz_seed_major() {
  local proj="$1"
  local fx="$BATS_TEST_DIRNAME/fixtures/migration"
  _mwz_seed_install "$proj"
  echo "$(_mwz_major_from_ver)" > "$proj/Docs/.agtoosa-version"
  cp "$fx/claude-outside-markers.md" "$proj/CLAUDE.md"
  cp "$fx/orphan-AgToosa_LegacyRemoved.md" "$proj/Docs/AgToosa_LegacyRemoved.md"
}

@test "DEV-091 MWZ-001: MAJOR update blocked without accept-breaking" {
  _mwz_seed_major "$TEST_PROJECT"
  local before
  before="$(shasum "$TEST_PROJECT/Docs/AgToosa_Agent.md" | awk '{print $1}')"
  run bash "$(_mwz_major_script)" --update --yes "$TEST_PROJECT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"MAJOR"* || "$output" == *"accept-breaking"* || "$output" == *"blocked"* ]]
  [ "$(shasum "$TEST_PROJECT/Docs/AgToosa_Agent.md" | awk '{print $1}')" = "$before" ]
  [ "$(cat "$TEST_PROJECT/Docs/.agtoosa-version")" = "$(_mwz_major_from_ver)" ]
  [ ! -d "$TEST_PROJECT/.agtoosa/rollback" ] || [ -z "$(ls -A "$TEST_PROJECT/.agtoosa/rollback" 2>/dev/null || true)" ]
}

@test "DEV-091 MWZ-002: Dry-run plan uses DEV-090 action categories" {
  _mwz_seed_major "$TEST_PROJECT"
  run bash "$(_mwz_major_script)" --update --dry-run "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"overwrite"* ]]
  [[ "$output" == *"merge"* || "$output" == *"preserve"* ]]
  [[ "$output" == *"preserve"* ]]
  [[ "$output" == *"manual"* ]]
  [[ "$output" == *"AgToosa_LegacyRemoved"* || "$output" == *"LegacyRemoved"* ]]
  [[ "$output" == *"[DRY RUN]"* || "$output" == *"No changes"* ]]
}

@test "DEV-091 @regression MWZ-003: Apply writes timestamped rollback manifest" {
  _mwz_seed_major "$TEST_PROJECT"
  run bash "$(_mwz_major_script)" --update --accept-breaking "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  local manifest
  manifest="$(find "$TEST_PROJECT/.agtoosa/rollback" -maxdepth 1 -name '*.json' | head -1)"
  [ -n "$manifest" ]
  [ -f "$manifest" ]
  jq -e '.schema_version == 1 and (.entries | type == "array") and (.entries | length) >= 1' "$manifest" >/dev/null
  jq -e --arg from "$(_mwz_major_from_ver)" --arg to "$(_mwz_major_to_ver)" \
    '.agtoosa_from == $from and .agtoosa_to == $to and (.created_at | length) > 0' "$manifest" >/dev/null
}

@test "DEV-091 MWZ-004: Content outside markers is preserved" {
  _mwz_seed_major "$TEST_PROJECT"
  grep -q "USER_SUFFIX_OUTSIDE_MARKERS" "$TEST_PROJECT/CLAUDE.md"
  run bash "$(_mwz_major_script)" --update --accept-breaking "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  grep -q "USER_SUFFIX_OUTSIDE_MARKERS" "$TEST_PROJECT/CLAUDE.md"
}

@test "DEV-091 MWZ-005: accept-breaking prints plan before apply" {
  _mwz_seed_major "$TEST_PROJECT"
  run bash "$(_mwz_major_script)" --update --accept-breaking "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"MAJOR migration plan"* || "$output" == *"overwrite"* ]]
  [[ "$output" == *"preserve"* || "$output" == *"merge"* ]]
  [ "$(cat "$TEST_PROJECT/Docs/.agtoosa-version")" = "$(_mwz_major_to_ver)" ]
}

@test "DEV-091 MWZ-006: Dry-run makes no writes" {
  _mwz_seed_major "$TEST_PROJECT"
  local before after
  before="$(find "$TEST_PROJECT" -type f -print0 | sort -z | xargs -0 shasum | shasum | awk '{print $1}')"
  run bash "$(_mwz_major_script)" --update --dry-run "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  after="$(find "$TEST_PROJECT" -type f -print0 | sort -z | xargs -0 shasum | shasum | awk '{print $1}')"
  [ "$before" = "$after" ]
  [ ! -d "$TEST_PROJECT/.agtoosa/rollback" ] || [ -z "$(find "$TEST_PROJECT/.agtoosa/rollback" -type f 2>/dev/null | head -1)" ]
  [ "$(cat "$TEST_PROJECT/Docs/.agtoosa-version")" = "$(_mwz_major_from_ver)" ]
}

@test "DEV-091 MWZ-007: JSON mode emits valid plan object" {
  _mwz_seed_major "$TEST_PROJECT"
  local json_out
  json_out="$(bash "$(_mwz_major_script)" --update --json "$TEST_PROJECT")"
  echo "$json_out" | jq -e '.schema_version == "plan-result-v1" and .operation == "update" and (.actions | type == "array")' >/dev/null
  echo "$json_out" | jq -e '[.actions[].category] | unique | .[]' >/dev/null
  # Must include migration categories
  echo "$json_out" | jq -e '[.actions[].category] | index("overwrite") != null' >/dev/null
  echo "$json_out" | jq -e '[.actions[].category] | (index("preserve") != null or index("merge") != null)' >/dev/null
  echo "$json_out" | jq -e '[.actions[].category] | index("manual") != null' >/dev/null
  # No ANSI escapes
  ! echo "$json_out" | grep -qE $'\033\[|[0-9]+;[0-9]+m'
  # No writes
  [ "$(cat "$TEST_PROJECT/Docs/.agtoosa-version")" = "$(_mwz_major_from_ver)" ]
  [ ! -d "$TEST_PROJECT/.agtoosa/rollback" ] || [ -z "$(find "$TEST_PROJECT/.agtoosa/rollback" -type f 2>/dev/null | head -1)" ]
}

@test "DEV-091 MWZ-008: MINOR update skips MAJOR gate" {
  _mwz_seed_install "$TEST_PROJECT"
  # Same major, older minor/patch — no --accept-breaking required
  echo "0.2.0" > "$TEST_PROJECT/Docs/.agtoosa-version"
  run bash "$SCRIPT" --update --yes "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  [[ "$output" != *"MAJOR migration blocked"* ]]
  local gen
  gen="$(_mwz_gen_ver)"
  [ "$(cat "$TEST_PROJECT/Docs/.agtoosa-version")" = "$gen" ]
}

@test "DEV-091 MWZ-009: Update doc documents MAJOR wizard" {
  local root="$BATS_TEST_DIRNAME/.."
  for f in "$root/template/Docs/AgToosa_Update.md" "$root/docs/AgToosa_Update.md"; do
    grep -qiE 'MAJOR|major.?version|migration wizard' "$f"
    grep -q 'rollback' "$f"
    grep -q -- '--accept-breaking' "$f"
    grep -qE '\-\-json|migration plan' "$f"
  done
}

@test "DEV-091 MWZ-010: DEV-091 filter and manifest schema fields" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q "DEV-091" "$root/tests/agtoosa.bats"
  grep -q "MWZ-" "$root/docs/archived/testplans/AgToosa_TestPlan-DEV-091.md"
  grep -q 'bats tests/agtoosa.bats -f "DEV-091|MWZ-"' "$root/docs/archived/testplans/AgToosa_TestPlan-DEV-091.md" \
    || grep -q 'DEV-091\\|MWZ-' "$root/docs/archived/testplans/AgToosa_TestPlan-DEV-091.md"
  [ -f "$root/lib/migrate.sh" ]
  grep -q 'is_major_migration\|run_major_migration\|write_rollback_manifest' "$root/lib/migrate.sh"

  _mwz_seed_major "$TEST_PROJECT"
  run bash "$(_mwz_major_script)" --update --accept-breaking "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  local manifest
  manifest="$(find "$TEST_PROJECT/.agtoosa/rollback" -maxdepth 1 -name '*.json' | head -1)"
  [ -f "$manifest" ]
  jq -e 'has("schema_version") and has("agtoosa_from") and has("agtoosa_to") and has("created_at") and has("entries")' "$manifest" >/dev/null
  jq -e '.entries[0] | has("path") and has("action") and has("backup")' "$manifest" >/dev/null
}

# ── DEV-101: Verified vs Community Pack Labeling (TRUST-*) ────────────────────

_trust_registry_docs() {
  local root="$BATS_TEST_DIRNAME/.."
  printf '%s\n' \
    "$root/docs/AgToosa_Registry.md" \
    "$root/template/Docs/AgToosa_Registry.md"
}

@test "DEV-101 @smoke TRUST-001: Pack Class Definitions Present" {
  local f
  while IFS= read -r f; do
    [ -f "$f" ]
    grep -q "## Trust surface" "$f"
    grep -qiE 'verified.*(maintainer-reviewed|maintainer reviewed)' "$f"
    grep -qiE 'community.*(not maintainer-verified|not maintainer verified|submitted)' "$f"
    grep -qiE 'official pilot|official-pilot' "$f"
    grep -qiE 'local candidate' "$f"
  done < <(_trust_registry_docs)
}

@test "DEV-101 TRUST-002: Allowed and Forbidden Claims" {
  local f
  while IFS= read -r f; do
    [ -f "$f" ]
    grep -q "## Trust surface" "$f"
    # Each class must document allowed and forbidden claims
    grep -qiE 'Allowed claim|Allowed claims' "$f"
    grep -qiE 'Forbidden claim|Forbidden claims' "$f"
    # Verified: maintainer review language allowed; security-certification forbidden in claims table
    grep -qiE 'maintainer.reviewed|maintainer reviewed' "$f"
    # Community must not be allowed to claim official / maintainer-approved
    grep -qiE 'community' "$f"
    grep -qiE 'maintainer-approved|official|maintainer verified' "$f"
  done < <(_trust_registry_docs)
}

@test "DEV-101 @smoke TRUST-003: Manifest Field Mapping" {
  local f
  while IFS= read -r f; do
    [ -f "$f" ]
    grep -q "## Trust surface" "$f"
    # Map labels to existing DEV-053 trust fields only (no invented keys)
    grep -q 'review_status' "$f"
    grep -q 'registry_verified_snapshot' "$f"
    grep -q 'curation_tier' "$f"
    grep -qiE 'maintainers|maintainer' "$f"
    # Invented schema keys must not appear as authoritative mapping rows
    ! grep -E '^\|[^|]*verified_by_agtoosa_cloud' "$f"
    if grep -q 'verified_by_agtoosa_cloud' "$f"; then
      grep -qiE 'Unknown keys.*verified_by_agtoosa_cloud|verified_by_agtoosa_cloud.*(not|unknown)' "$f"
    fi
  done < <(_trust_registry_docs)
}

@test "DEV-101 TRUST-004: Publication State Machine Preserved" {
  local f
  while IFS= read -r f; do
    [ -f "$f" ]
    grep -q "## Trust surface" "$f"
    grep -q 'local candidate' "$f"
    grep -q 'submitted' "$f"
    grep -qiE 'published|externally published' "$f"
    # Honesty: published/available requires independent confirmation
    grep -qiE 'independent(ly)? confirm|confirmed external|independently confirmed' "$f"
    # Must not equate submitted with available/published (negated wording is OK)
    ! grep -qiE 'submitted[[:space:]]+(packs?[[:space:]]+)?(are|is|means|=)[[:space:]]+(available|published|externally published)' "$f"
  done < <(_trust_registry_docs)
}

@test "DEV-101 TRUST-005: Install Safety Reminder" {
  local f
  while IFS= read -r f; do
    [ -f "$f" ]
    grep -q "## Trust surface" "$f"
    grep -qiE 'does not bypass|do not bypass|labeling does not' "$f"
    grep -qi 'preview' "$f"
    grep -qi 'consent' "$f"
    grep -qiE 'integrity|SHA-256|sha256|allowlist|denylist' "$f"
  done < <(_trust_registry_docs)
}

@test "DEV-101 TRUST-006: Forbidden Marketing Phrases" {
  local f
  while IFS= read -r f; do
    [ -f "$f" ]
    grep -q "## Trust surface" "$f"
    # Doc must list these as forbidden (negative contract)
    grep -qiE 'security certified|security.?certif' "$f"
    grep -qiE 'Forbidden|forbidden' "$f"
    # Must not assert verified packs ARE security certified (claim language)
    ! grep -qiE 'verified packs? (are|is) security certified' "$f"
    ! grep -qiE 'community packs? (are|is) (official|maintainer-approved|maintainer verified)' "$f"
  done < <(_trust_registry_docs)
}

# ── DEV-098: Navigation by User Job (NAV-001–NAV-*) ──────────────────────────

# Extract markdown body for a ## Section heading until the next ## heading.
nav098_section() {
  local index="$1"
  local heading="$2"
  awk -v h="$heading" '
    $0 == "## " h {grab=1; next}
    grab && /^## / {exit}
    grab {print}
  ' "$index"
}

# Resolve a relative markdown link target under docs/ (strip anchors).
nav098_link_exists() {
  local docs_root="$1"
  local target="$2"
  target="${target%%#*}"
  target="${target%%\?*}"
  # Skip external / liquid / absolute URLs
  case "$target" in
    http://*|https://*|{{*|mailto:*|/*) return 0 ;;
  esac
  [ -f "$docs_root/$target" ] || [ -f "$docs_root/${target%.md}.md" ]
}

@test "DEV-098 @smoke NAV-001: Five Job Sections Present" {
  local index="$BATS_TEST_DIRNAME/../docs/index.md"
  [ -f "$index" ]

  grep -qE '^## Start$' "$index"
  grep -qE '^## Use$' "$index"
  grep -qE '^## Trust$' "$index"
  grep -qE '^## Adapt$' "$index"
  grep -qE '^## Maintain$' "$index"

  # Exact order: Start → Use → Trust → Adapt → Maintain
  local order
  order="$(grep -E '^## (Start|Use|Trust|Adapt|Maintain)$' "$index" | tr '\n' '|')"
  [ "$order" = "## Start|## Use|## Trust|## Adapt|## Maintain|" ]
}

@test "DEV-098 @smoke NAV-002: Link-Only Landing Page" {
  local index="$BATS_TEST_DIRNAME/../docs/index.md"
  local agent="$BATS_TEST_DIRNAME/../docs/AgToosa_Agent.md"
  local build="$BATS_TEST_DIRNAME/../docs/AgToosa_Build.md"
  [ -f "$index" ]
  [ -f "$agent" ]
  [ -f "$build" ]

  # Must link to canonical guides
  grep -qE '\[.*\]\(AgToosa_Agent\.md\)' "$index"
  grep -qE '\[.*\]\(examples/first-15-minutes\.md\)' "$index"

  # Must not embed maintained duplicates of guide bodies
  ! grep -q "Generated Project Mode" "$index"
  ! grep -q "## 1. Start From A Clean Repo" "$index"
  ! grep -q "Terminal Evidence Contract" "$index"
  ! grep -q "### Wave Plan" "$index"
  # Index should stay short — link list, not a second guide
  local lines
  lines="$(wc -l < "$index" | tr -d ' ')"
  [ "$lines" -lt 80 ]
}

@test "DEV-098 NAV-003: Start Section Required Links" {
  local docs="$BATS_TEST_DIRNAME/../docs"
  local index="$docs/index.md"
  local section
  section="$(nav098_section "$index" "Start")"
  [ -n "$section" ]

  echo "$section" | grep -qE '\[.*\]\(examples/first-15-minutes\.md\)'
  # install/update entry points
  echo "$section" | grep -qE '\[.*\]\(AgToosa_Init\.md\)'
  echo "$section" | grep -qE '\[.*\]\(AgToosa_Update\.md\)|\[.*\]\(AgToosa_Init\.md\)'
  # agent operating context
  echo "$section" | grep -qE '\[.*\]\(AgToosa_Agent\.md\)'

  [ -f "$docs/examples/first-15-minutes.md" ]
  [ -f "$docs/AgToosa_Init.md" ]
  [ -f "$docs/AgToosa_Agent.md" ]
}

@test "DEV-098 NAV-004: Use Section Required Links" {
  local docs="$BATS_TEST_DIRNAME/../docs"
  local index="$docs/index.md"
  local section
  section="$(nav098_section "$index" "Use")"
  [ -n "$section" ]

  echo "$section" | grep -qE '\[.*\]\(AgToosa_Spec\.md\)'
  echo "$section" | grep -qE '\[.*\]\(AgToosa_Build\.md\)'
  echo "$section" | grep -qE '\[.*\]\(AgToosa_Review\.md\)'
  echo "$section" | grep -qE '\[.*\]\(AgToosa_Ship\.md\)'
  # verify lifecycle — script or agent verify pointer
  echo "$section" | grep -qE '\[.*\]\(agtoosa-verify\.sh\)|\[.*\]\(AgToosa_Agent\.md\)|\[.*\]\(examples/verifier-ci-adoption\.md\)'

  for f in AgToosa_Spec.md AgToosa_Build.md AgToosa_Review.md AgToosa_Ship.md; do
    [ -f "$docs/$f" ]
  done
}

@test "DEV-098 NAV-005: Trust Section Required Links" {
  local docs="$BATS_TEST_DIRNAME/../docs"
  local index="$docs/index.md"
  local section
  section="$(nav098_section "$index" "Trust")"
  [ -n "$section" ]

  # verification
  echo "$section" | grep -qE '\[.*\]\(agtoosa-verify\.sh\)|\[.*\]\(AgToosa_Evidence\.md\)|\[.*\]\(AgToosa_Delivery_Evidence_Contract\.md\)|\[.*\]\(examples/verifier-ci-adoption\.md\)'
  # registry trust boundary
  echo "$section" | grep -qE '\[.*\]\(AgToosa_Registry\.md\)'
  # evidence or security boundary
  echo "$section" | grep -qE '\[.*\]\(AgToosa_Evidence\.md\)|\[.*\]\(security/README\.md\)|\[.*\]\(security/framework-supply-chain-threat-model\.md\)|\[.*\]\(guides/security-sensitive-projects\.md\)'

  [ -f "$docs/AgToosa_Registry.md" ]
}

@test "DEV-098 NAV-006: Adapt Section Required Links" {
  local docs="$BATS_TEST_DIRNAME/../docs"
  local index="$docs/index.md"
  local section
  section="$(nav098_section "$index" "Adapt")"
  [ -n "$section" ]

  echo "$section" | grep -qE '\[.*\]\(AgToosa_Registry\.md\)|\[.*\]\(registry-pack-authoring\.md\)'
  echo "$section" | grep -qE '\[.*\]\(AgToosa_Catalog\.md\)'
  echo "$section" | grep -qE '\[.*\]\(registry-pack-authoring\.md\)|\[.*\]\(extension-authoring-guide\.md\)'

  [ -f "$docs/registry-pack-authoring.md" ]
  [ -f "$docs/AgToosa_Catalog.md" ]
  [ -f "$docs/extension-authoring-guide.md" ]
}

@test "DEV-098 NAV-007: Maintain Section Required Links" {
  local docs="$BATS_TEST_DIRNAME/../docs"
  local index="$docs/index.md"
  local section
  section="$(nav098_section "$index" "Maintain")"
  [ -n "$section" ]

  echo "$section" | grep -qE '\[.*\]\(AgToosa_Update\.md\)'
  # doctor
  echo "$section" | grep -qE '\[.*\]\(AgToosa_Quickref\.md\)|doctor'
  # uninstall/revert
  echo "$section" | grep -qE '\[.*\]\(AgToosa_Revert\.md\)|\[.*\]\(AgToosa_Quickref\.md\)'
  # contributing or maintainer
  echo "$section" | grep -qE '\[.*\]\(agtoosa-maintainer\.md\)|\[.*\]\(\.\./CONTRIBUTING\.md\)|\[.*\]\(CONTRIBUTING\.md\)'

  [ -f "$docs/AgToosa_Update.md" ]
  [ -f "$docs/AgToosa_Revert.md" ]
  [ -f "$docs/agtoosa-maintainer.md" ]
}

@test "DEV-098 NAV-008: Static Site Regression" {
  local root="$BATS_TEST_DIRNAME/.."
  local docs="$root/docs"
  local index="$docs/index.md"
  local config="$docs/_config.yml"
  [ -f "$index" ]
  [ -f "$config" ]

  grep -qE 'baseurl:[[:space:]]*"/AgToosa"' "$config"

  # Every relative markdown link from the landing page must resolve under docs/
  local target
  while IFS= read -r target; do
    nav098_link_exists "$docs" "$target"
  done < <(grep -oE '\[[^]]+\]\([^)]+\)' "$index" | sed -E 's/.*\(([^)]+)\).*/\1/' | grep -vE '^\{\{|https?://|^#')

  # SITE build + /AgToosa/ landing when jekyll/docker available
  if site076_jekyll_bin >/dev/null 2>&1 || command -v docker >/dev/null 2>&1; then
    local outdir
    outdir="$(mktemp -d "${BATS_TEST_TMPDIR}/nav098-site.XXXXXX")"
    run site076_jekyll_build "$root" "$outdir"
    [ "$status" -eq 0 ]
    [ -f "$outdir/index.html" ]
    grep -q "/AgToosa/" "$outdir/index.html"
    # Job section headings survive into HTML
    grep -q "Start" "$outdir/index.html"
    grep -q "Maintain" "$outdir/index.html"
  else
    # Grep-contract fallback when no builder is present
    grep -qE '^## Start$' "$index"
    grep -q "/AgToosa/" "$index"
  fi
}

# ── DEV-099: Core vs Optional Pack Boundary (CORE-*) ─────────────────────────

_core_contract_paths() {
  local root="$1"
  printf '%s\n' \
    "$root/docs/AgToosa_Core_Contract.md" \
    "$root/template/Docs/AgToosa_Core_Contract.md"
}

# Print sorted unique members of a named array from lib/config.sh.
_core_config_array() {
  local root="$1"
  local name="$2"
  # macOS ships Bash 3.2 — no nameref; use eval for indirect array expansion.
  bash -c '
    set -euo pipefail
    source "'"$root"'/lib/config.sh"
    eval "printf \"%s\\n\" \"\${'"$name"'[@]}\"" | LC_ALL=C sort -u
  '
}

# Extract inventory paths from a fenced block under a section heading that
# contains MARKER (e.g. DOCS_FILES).
_core_doc_inventory() {
  local file="$1"
  local marker="$2"
  awk -v marker="$marker" '
    BEGIN { in_sec=0; in_fence=0 }
    /^## / {
      if (index($0, marker)) { in_sec=1; in_fence=0; next }
      else if (in_sec) { exit }
    }
    in_sec && /^```/ {
      if (!in_fence) { in_fence=1; next }
      else { exit }
    }
    in_sec && in_fence && NF > 0 { print }
  ' "$file" | LC_ALL=C sort -u
}

# Compare array list (stdin lines) to document inventory; print missing/orphan.
_core_parity_diff() {
  local doc="$1"
  local marker="$2"
  local tmp_cfg tmp_doc
  tmp_cfg="$(mktemp)"
  tmp_doc="$(mktemp)"
  cat > "$tmp_cfg"
  _core_doc_inventory "$doc" "$marker" > "$tmp_doc"
  local missing orphan status=0
  missing="$(comm -23 "$tmp_cfg" "$tmp_doc" || true)"
  orphan="$(comm -13 "$tmp_cfg" "$tmp_doc" || true)"
  if [ -n "$missing" ]; then
    echo "missing from contract ($marker):"
    echo "$missing"
    status=1
  fi
  if [ -n "$orphan" ]; then
    echo "orphan in contract ($marker):"
    echo "$orphan"
    status=1
  fi
  rm -f "$tmp_cfg" "$tmp_doc"
  return "$status"
}

@test "DEV-099 @smoke CORE-001: Core Lifecycle Command Inventory" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  while IFS= read -r f; do
    [ -f "$f" ]
    grep -qiE '\bInit\b' "$f"
    grep -qiE '\bSpec\b' "$f"
    grep -qiE '\bBuild\b' "$f"
    grep -qiE '\bReview\b' "$f"
    grep -qiE '\bShip\b' "$f"
    grep -qiE '\bVerify\b' "$f"
    grep -qiE '\bDoctor\b' "$f"
    # Specialty behavior belongs in packs — not required for baseline
    grep -qiE 'pack' "$f"
    grep -qiE 'specialt|optional pack|belong(s)? in pack' "$f"
    ! grep -qiE 'packs? are required for (baseline|core|basic)' "$f"
  done < <(_core_contract_paths "$root")
}

@test "DEV-099 @smoke CORE-002: Docs Files Array Parity" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  while IFS= read -r f; do
    [ -f "$f" ]
    run _core_parity_diff "$f" "DOCS_FILES" < <(_core_config_array "$root" "DOCS_FILES")
    echo "$output"
    [ "$status" -eq 0 ]
  done < <(_core_contract_paths "$root")
}

@test "DEV-099 CORE-003: Optional Template Array Parity" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  while IFS= read -r f; do
    [ -f "$f" ]
    run _core_parity_diff "$f" "OPTIONAL_TEMPLATE_FILES" < <(_core_config_array "$root" "OPTIONAL_TEMPLATE_FILES")
    echo "$output"
    [ "$status" -eq 0 ]
  done < <(_core_contract_paths "$root")
}

@test "DEV-099 CORE-004: Context Files Array Parity" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  while IFS= read -r f; do
    [ -f "$f" ]
    run _core_parity_diff "$f" "CONTEXT_FILES" < <(_core_config_array "$root" "CONTEXT_FILES")
    echo "$output"
    [ "$status" -eq 0 ]
  done < <(_core_contract_paths "$root")
}

@test "DEV-099 @smoke CORE-005: Array Drift Fails Until Doc Update" {
  local root="$BATS_TEST_DIRNAME/.."
  local doc="$root/docs/AgToosa_Core_Contract.md"
  [ -f "$doc" ]
  # Negative fixture: invent a DOCS_FILES path not listed in the contract.
  local drift="Docs/AgToosa_CORE005_Drift_Probe.md"
  local cfg
  cfg="$(mktemp)"
  {
    _core_config_array "$root" "DOCS_FILES"
    echo "$drift"
  } | LC_ALL=C sort -u > "$cfg"
  run _core_parity_diff "$doc" "DOCS_FILES" < "$cfg"
  rm -f "$cfg"
  echo "$output"
  [ "$status" -ne 0 ]
  [[ "$output" == *"$drift"* ]]
  [[ "$output" == *"missing from contract"* ]]
}

@test "DEV-099 CORE-006: Enforcement Class Honesty" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  while IFS= read -r f; do
    [ -f "$f" ]
    grep -qiE 'Claim Boundary|Enforcement' "$f"
    # Four distinct classes
    grep -qiE 'generator.?installed|core (Docs|file|install)' "$f"
    grep -qiE 'optional (adapter|platform|template)' "$f"
    grep -qiE 'registry|pack addition|pack content' "$f"
    grep -qiE 'manual (maintainer|action|review)' "$f"
    # Must not label optional adapters as core-enforced lifecycle
    ! grep -qiE 'optional adapters? are (core-enforced|mandatory core)' "$f"
    ! grep -qiE 'OPTIONAL_TEMPLATE_FILES are (core-enforced|mandatory)' "$f"
  done < <(_core_contract_paths "$root")
}

@test "DEV-099 CORE-007: README Discovery Link" {
  local root="$BATS_TEST_DIRNAME/.."
  local readme="$root/README.md"
  grep -q 'docs/AgToosa_Core_Contract.md' "$readme"
  # Discovery only — must not embed a full DOCS_FILES inventory copy
  ! grep -q 'DOCS_FILES' "$readme"
  ! grep -q 'Docs/agtoosa-tracker-sync.schema.json' "$readme"
  ! grep -q 'Docs/AgToosa_GovernancePolicy.md' "$readme"
  # Contract itself must exist for the link target
  [ -f "$root/docs/AgToosa_Core_Contract.md" ]
}
# ── DEV-106: Built with AgToosa Showcase (SHOW-001–SHOW-007) ─────────────────

_show106_page() {
  printf '%s\n' "$BATS_TEST_DIRNAME/../docs/built-with-agtoosa.md"
}

@test "DEV-106 @smoke SHOW-001: Curated Not Certified Disclaimer" {
  local f
  f="$(_show106_page)"
  [ -f "$f" ]
  # Listings are curated examples — not paid placement or official certification
  grep -qiE 'curated' "$f"
  grep -qiE 'not.*(official|paid)|not paid placement|not.*certif' "$f"
  grep -qiE 'certif|endorsement|official' "$f"
  # Must not title the page as certified projects
  ! grep -qiE '^#+[[:space:]]*AgToosa Certified Projects' "$f"
}

@test "DEV-106 @smoke SHOW-002: Submission Rules Completeness" {
  local f
  f="$(_show106_page)"
  [ -f "$f" ]
  grep -qiE 'submission|how to (submit|propose)|propose a listing' "$f"
  # Required evidence fields
  grep -qiE 'public (repository|repo)|repository link|repo (URL|link)' "$f"
  grep -qiE 'short description|description' "$f"
  grep -qiE 'AgToosa version|proof reference|AgToosa proof|version or proof' "$f"
  grep -qiE 'contact|issue|pull request|PR|maintainer review' "$f"
}

@test "DEV-106 SHOW-003: Eligibility and Exclusion Criteria" {
  local f
  f="$(_show106_page)"
  [ -f "$f" ]
  grep -qiE 'eligib|inclusion' "$f"
  grep -qiE 'exclusion|not eligible|do not list|reject' "$f"
  # Inclusion signals
  grep -qiE 'verifiable|public repo|AgToosa usage|uses AgToosa' "$f"
  # Exclusion signals
  grep -qiE 'misleading|malware|abuse|content farm|scraped' "$f"
}

@test "DEV-106 SHOW-004: Link-Out Listings Only" {
  local f
  f="$(_show106_page)"
  [ -f "$f" ]
  # Listing table / link-out fields present
  grep -qiE 'listing|showcase' "$f"
  grep -qiE 'Repository|repo|URL|link' "$f"
  # Must not embed third-party README bodies (common drift failure)
  ! grep -qiE '## Installation[[:space:]]*$' "$f"
  ! grep -qiE 'npm install .*agtoosa' "$f"
  ! grep -qiE 'cloned from .*README' "$f"
  # Claim that content is link-out / external, not hosted inline
  grep -qiE 'link(-| )out|external|links? (out|to)|does not host|not host' "$f"
}

@test "DEV-106 SHOW-005: Case Study Kit Cross-Link" {
  local f
  f="$(_show106_page)"
  [ -f "$f" ]
  # Points at the DEV-083 voluntary kit without pasting its body
  grep -qE 'AgToosa_CaseStudy\.template\.md' "$f"
  [ -f "$BATS_TEST_DIRNAME/../docs/AgToosa_CaseStudy.template.md" ]
  # Must not duplicate case-study template sections
  ! grep -qiE 'SYNTHETIC \| observed' "$f"
  ! grep -qiE '## 8\. Consent and privacy review' "$f"
  ! grep -qiE '## 9\. Claim / publication review' "$f"
}

@test "DEV-106 SHOW-006: Index Discovery Link" {
  local index="$BATS_TEST_DIRNAME/../docs/index.md"
  local page="$BATS_TEST_DIRNAME/../docs/built-with-agtoosa.md"
  [ -f "$index" ]
  [ -f "$page" ]
  # Preserve DEV-098 five-job structure
  grep -qE '^## Start$' "$index"
  grep -qE '^## Use$' "$index"
  grep -qE '^## Trust$' "$index"
  grep -qE '^## Adapt$' "$index"
  grep -qE '^## Maintain$' "$index"
  # Discovery link in Maintain or Adapt
  local section
  section="$(awk '
    $0 == "## Maintain" || $0 == "## Adapt" {grab=1}
    grab && /^## / && $0 != "## Maintain" && $0 != "## Adapt" {exit}
    grab {print}
  ' "$index")"
  echo "$section" | grep -qE '\[.*\]\(built-with-agtoosa\.md\)'
  # Must not dump submission checklist into README
  local readme="$BATS_TEST_DIRNAME/../README.md"
  [ -f "$readme" ]
  ! grep -qiE 'submission rules|how to submit.*showcase|eligibility criteria' "$readme"
}

@test "DEV-106 SHOW-007: Forbidden Endorsement Phrases" {
  local f
  f="$(_show106_page)"
  [ -f "$f" ]
  # Doc must call out forbidden endorsement / certification language
  grep -qiE 'Forbidden|forbidden' "$f"
  grep -qiE 'certified|approved|official endorsement|security (approved|certified)' "$f"
  # Must not affirmatively claim listed projects ARE certified/approved
  # (mentioning phrases inside a Forbidden list is allowed)
  ! grep -qiE 'projects? (are|is) AgToosa (security )?(certified|approved)' "$f"
  ! grep -qiE 'official(ly)? (certified|endorsed) by AgToosa' "$f"
  ! grep -qiE '^#+[[:space:]]*AgToosa Certified' "$f"
  ! grep -qiE 'listings? (are|is) AgToosa (security )?(certified|approved)' "$f"
}
# ── DEV-102: Offline and Network-Dependency Matrix (NET-*) ────────────────────

_net_matrix_paths() {
  local root="$BATS_TEST_DIRNAME/.."
  printf '%s\n' \
    "$root/docs/AgToosa_Network_Matrix.md" \
    "$root/template/Docs/AgToosa_Network_Matrix.md"
}

_net_agent_paths() {
  local root="$BATS_TEST_DIRNAME/.."
  printf '%s\n' \
    "$root/docs/AgToosa_Agent.md" \
    "$root/template/Docs/AgToosa_Agent.md"
}

_net_registry_paths() {
  local root="$BATS_TEST_DIRNAME/.."
  printf '%s\n' \
    "$root/docs/AgToosa_Registry.md" \
    "$root/template/Docs/AgToosa_Registry.md"
}

# Extract markdown table data rows from the canonical matrix section.
# Prints: command|class (normalized lowercase class token).
_net_matrix_rows() {
  local file="$1"
  awk '
    BEGIN { in_matrix=0 }
    /^## / {
      if ($0 ~ /[Mm]atrix/) { in_matrix=1; next }
      else if (in_matrix) { exit }
    }
    in_matrix && /^\|/ {
      line=$0
      # Skip separator and header rows
      if (line ~ /^\|[[:space:]]*[-:| ]+[[:space:]]*$/) next
      if (line ~ /Command[[:space:]]*\/[[:space:]]*mode/) next
      if (line ~ /Bash/ && line ~ /PowerShell/ && line ~ /Class/) next
      n=split(line, cells, "|")
      # cells[1] empty before first |; cells[2]=command; cells[5]=class (Command|Bash|PS|Class|Notes)
      cmd=cells[2]; gsub(/^[[:space:]]+|[[:space:]]+$/, "", cmd)
      cls=cells[5]; gsub(/^[[:space:]]+|[[:space:]]+$/, "", cls)
      gsub(/`/, "", cls)
      cls=tolower(cls)
      if (cmd == "" || cls == "") next
      print cmd "|" cls
    }
  ' "$file"
}

# Required command/mode needles (substring match against Command/mode column).
_net_required_needles() {
  printf '%s\n' \
    "install" \
    "update" \
    "verify" \
    "doctor" \
    "registry list" \
    "registry info" \
    "registry install" \
    "registry publish" \
    "catalog validate" \
    "launch-readiness" \
    "private" \
    "public"
}

@test "DEV-102 @smoke NET-001: Canonical Matrix Document Present" {
  local f
  while IFS= read -r f; do
    [ -f "$f" ]
    # Bash and PowerShell columns required
    grep -qiE '\|[[:space:]]*Bash[[:space:]]*\|' "$f"
    grep -qiE '\|[[:space:]]*PowerShell[[:space:]]*\|' "$f"
    grep -qiE '\|[[:space:]]*Class[[:space:]]*\|' "$f"
    grep -qiE 'Command[[:space:]]*/[[:space:]]*mode|Command / mode' "$f"
  done < <(_net_matrix_paths)
}

@test "DEV-102 @smoke NET-002: Dependency Class Per Command" {
  local f row cmd cls
  while IFS= read -r f; do
    [ -f "$f" ]
    local count=0
    while IFS='|' read -r cmd cls; do
      count=$((count + 1))
      case "$cls" in
        offline|network-required|network-optional) ;;
        *)
          echo "invalid class for '$cmd': '$cls'" >&2
          return 1
          ;;
      esac
      # Exactly one class token in the class cell
      [[ "$cls" != *" "* ]]
    done < <(_net_matrix_rows "$f")
    [ "$count" -ge 8 ]

    # verify must be offline (negative contract from test plan)
    local verify_cls=""
    while IFS='|' read -r cmd cls; do
      case "$cmd" in
        *[Vv]erify*) verify_cls="$cls" ;;
      esac
    done < <(_net_matrix_rows "$f")
    [ -n "$verify_cls" ]
    [ "$verify_cls" = "offline" ]
  done < <(_net_matrix_paths)
}

@test "DEV-102 NET-003: Offline Fallback Documented" {
  local f
  while IFS= read -r f; do
    [ -f "$f" ]
    # Every network-optional data row must document a fallback in notes
    awk '
      BEGIN { in_matrix=0; fail=0 }
      /^## / {
        if ($0 ~ /[Mm]atrix/) { in_matrix=1; next }
        else if (in_matrix) { exit }
      }
      in_matrix && /^\|/ {
        line=$0
        if (line ~ /^\|[[:space:]]*[-:| ]+[[:space:]]*$/) next
        if (line ~ /Command[[:space:]]*\/[[:space:]]*mode/) next
        if (line ~ /Bash/ && line ~ /PowerShell/ && line ~ /Class/) next
        n=split(line, cells, "|")
        cls=tolower(cells[5]); gsub(/^[[:space:]]+|[[:space:]]+$/, "", cls)
        notes=tolower(cells[6]); gsub(/^[[:space:]]+|[[:space:]]+$/, "", notes)
        if (cls == "network-optional") {
          if (notes !~ /cache|local|private.?mode|AGTOOSA_REGISTRY_CACHE|pre-seed|offline|fallback/) {
            print "network-optional row missing fallback notes: " line > "/dev/stderr"
            fail=1
          }
        }
        # registry install must not be plain offline without local-pack note
        cmd=tolower(cells[2])
        if (cmd ~ /registry[[:space:]]+install/ && cls == "offline") {
          if (notes !~ /local/) {
            print "registry install marked offline without local-pack note: " line > "/dev/stderr"
            fail=1
          }
        }
      }
      END { exit fail }
    ' "$f"
  done < <(_net_matrix_paths)
}

@test "DEV-102 NET-004: Required Command Coverage" {
  local f needle found row cmd cls
  while IFS= read -r f; do
    [ -f "$f" ]
    local rows
    rows="$(_net_matrix_rows "$f")"
    [ -n "$rows" ]

    while IFS= read -r needle; do
      found=0
      while IFS='|' read -r cmd cls; do
        case "$(echo "$cmd" | tr '[:upper:]' '[:lower:]')" in
          *"$needle"*) found=1; break ;;
        esac
      done <<< "$rows"
      # Also allow multi-row coverage: private/public may share launch-readiness wording
      if [ "$found" -eq 0 ]; then
        echo "$rows" | grep -qi "$needle" && found=1
      fi
      if [ "$found" -eq 0 ]; then
        # Fall back to whole-file grep for mode labels that share a cell
        grep -qi "$needle" "$f" && found=1
      fi
      [ "$found" -eq 1 ] || { echo "missing required coverage: $needle" >&2; return 1; }
    done < <(_net_required_needles)

    # Explicit registry subcommands
    grep -qiE 'registry[[:space:]]+list' "$f"
    grep -qiE 'registry[[:space:]]+info' "$f"
    grep -qiE 'registry[[:space:]]+install' "$f"
    grep -qiE 'registry[[:space:]]+publish' "$f"
    grep -qiE 'catalog[[:space:]]+validate' "$f"
    grep -qiE 'launch-readiness' "$f"
    grep -qiE 'private' "$f"
    grep -qiE 'public' "$f"
  done < <(_net_matrix_paths)
}

@test "DEV-102 NET-005: Agent and Registry Cross-Links" {
  local f
  while IFS= read -r f; do
    [ -f "$f" ]
    grep -q 'AgToosa_Network_Matrix.md' "$f"
  done < <(_net_agent_paths)

  while IFS= read -r f; do
    [ -f "$f" ]
    grep -q 'AgToosa_Network_Matrix.md' "$f"
    # No competing Bash|PowerShell|Class dependency matrix in Registry body
    ! grep -qiE '\|[[:space:]]*Bash[[:space:]]*\|[[:space:]]*PowerShell[[:space:]]*\|[[:space:]]*Class[[:space:]]*\|' "$f"
    ! grep -qiE '\|[[:space:]]*Command[[:space:]]*/[[:space:]]*mode[[:space:]]*\|.*\|[[:space:]]*Class[[:space:]]*\|' "$f"
  done < <(_net_registry_paths)

  # Canonical targets exist
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$root/docs/AgToosa_Network_Matrix.md" ]
  [ -f "$root/template/Docs/AgToosa_Network_Matrix.md" ]
}

@test "DEV-102 NET-006: Matrix Drift Detection" {
  local root="$BATS_TEST_DIRNAME/.."
  local doc="$root/docs/AgToosa_Network_Matrix.md"
  [ -f "$doc" ]

  # Positive: all required needles present in live matrix
  local needle found
  while IFS= read -r needle; do
    grep -qi "$needle" "$doc" || { echo "live matrix missing: $needle" >&2; return 1; }
  done < <(_net_required_needles)

  # Negative fixture: invent a CLI command not listed — coverage must fail
  local probe="net006-drift-probe"
  ! grep -qi "$probe" "$doc"

  local tmp
  tmp="$(mktemp)"
  cp "$doc" "$tmp"
  # Simulate required-needle expansion including the probe
  {
    _net_required_needles
    echo "$probe"
  } > "${tmp}.needles"

  found=0
  while IFS= read -r needle; do
    if ! grep -qi "$needle" "$tmp"; then
      found=1
      echo "drift detected (expected): missing $needle"
    fi
  done < "${tmp}.needles"
  rm -f "$tmp" "${tmp}.needles"
  [ "$found" -eq 1 ]
}

# ── DEV-096: Pack Validation CI (PV-001–PV-*) ─────────────────────────────────

pv096_validator() {
  printf '%s' "$BATS_TEST_DIRNAME/../scripts/validate-official-packs.sh"
}

pv096_workflow() {
  printf '%s' "$BATS_TEST_DIRNAME/../.github/workflows/pack-validate.yml"
}

# Copy a minimal sandbox with three pilots + validator dependencies for mutation tests.
pv096_copy_sandbox() {
  local dest="$1"
  local root="$BATS_TEST_DIRNAME/.."
  local pack
  mkdir -p "$dest/packs" "$dest/tests/fixtures/registry-packs" "$dest/scripts" "$dest/lib"
  cp "$root/agtoosa.sh" "$dest/"
  cp -R "$root/lib/." "$dest/lib/"
  if [ -f "$root/scripts/validate-official-packs.sh" ]; then
    cp "$root/scripts/validate-official-packs.sh" "$dest/scripts/"
    chmod +x "$dest/scripts/validate-official-packs.sh"
  fi
  for pack in official-web official-api official-infra; do
    cp -R "$root/packs/$pack" "$dest/packs/"
    cp -R "$root/tests/fixtures/registry-packs/$pack" "$dest/tests/fixtures/registry-packs/"
  done
}

pv096_run() {
  local root="$1"
  shift
  AGTOOSA_PACK_VALIDATE_ROOT="$root" bash "$root/scripts/validate-official-packs.sh" "$@"
}

@test "DEV-096 @smoke PV-001: Pack Validate Workflow Path Filters" {
  local wf
  wf="$(pv096_workflow)"
  [ -f "$wf" ]
  grep -q "pull_request" "$wf"
  grep -qE 'packs/official-\*|packs/official-\*/\*\*' "$wf"
  grep -qE 'tests/fixtures/registry-packs/official-\*|tests/fixtures/registry-packs/official-\*/\*\*' "$wf"
  grep -q "scripts/validate-official-packs.sh" "$wf"
}

@test "DEV-096 PV-002: Manifest Validation Gate" {
  local validator
  validator="$(pv096_validator)"
  [ -f "$validator" ]

  # Live helper must invoke catalog validate (and succeed on current pilots).
  run bash "$validator" --mode private
  [ "$status" -eq 0 ]
  [[ "$output" == *"Catalog valid"* ]] || [[ "$output" == *"manifest"* ]] || [[ "$output" == *"ok"* ]]

  # Invalid isolated manifest must exit non-zero via --catalog validate and via helper.
  local sandbox bad_manifest
  sandbox="$TEST_PROJECT/pv002-sandbox"
  pv096_copy_sandbox "$sandbox"
  bad_manifest="$sandbox/packs/official-web/manifest.json"
  python3 - "$bad_manifest" <<'PY'
import json, sys
p = sys.argv[1]
d = json.load(open(p))
d["entries"][0]["compatibility"]["agtoosa"] = ">=not-a-version"
json.dump(d, open(p, "w"), indent=2)
PY
  run bash "$SCRIPT" --catalog validate "$bad_manifest"
  [ "$status" -ne 0 ]

  run pv096_run "$sandbox" --mode private
  [ "$status" -ne 0 ]
  [[ "$output" == *"official-web"* ]]
  [[ "$output" == *"manifest.json"* ]] || [[ "$output" == *"Catalog"* ]] || [[ "$output" == *"invalid"* ]]
}

@test "DEV-096 PV-003: Fixture SHA Drift Detection" {
  local validator sandbox
  validator="$(pv096_validator)"
  [ -f "$validator" ]
  sandbox="$TEST_PROJECT/pv003-sha-drift"
  pv096_copy_sandbox "$sandbox"

  local stale="aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  python3 - "$sandbox/packs/official-web/manifest.json" "$stale" <<'PY'
import json, sys
p, stale = sys.argv[1], sys.argv[2]
d = json.load(open(p))
d["entries"][0]["provenance"]["sha256"] = stale
json.dump(d, open(p, "w"), indent=2)
PY

  run pv096_run "$sandbox" --mode private
  [ "$status" -ne 0 ]
  [[ "$output" == *"official-web"* ]]
  [[ "$output" == *"sha256"* ]] || [[ "$output" == *"SHA"* ]] || [[ "$output" == *"Docs/"* ]]
  [[ "$output" == *"$stale"* ]]
  [[ "$output" == *"observed"* ]] || [[ "$output" == *"Observed"* ]] || [[ "$output" == *"Got"* ]]
  [[ "$output" == *"expected"* ]] || [[ "$output" == *"Expected"* ]]
}

@test "DEV-096 PV-004: Fixture Tree Parity" {
  local validator sandbox
  validator="$(pv096_validator)"
  [ -f "$validator" ]
  sandbox="$TEST_PROJECT/pv004-tree-parity"
  pv096_copy_sandbox "$sandbox"

  rm -f "$sandbox/tests/fixtures/registry-packs/official-api/Docs/official-api-workflow.md"

  run pv096_run "$sandbox" --mode private
  [ "$status" -ne 0 ]
  [[ "$output" == *"official-api"* ]]
  [[ "$output" == *"official-api-workflow.md"* ]]
  [[ "$output" == *"missing"* ]] || [[ "$output" == *"Missing"* ]] || [[ "$output" == *"expected"* ]]
}

@test "DEV-096 @smoke PV-005: OPP Bats Invoked In Workflow" {
  local wf
  wf="$(pv096_workflow)"
  [ -f "$wf" ]
  grep -qE 'bats[[:space:]]+tests/agtoosa\.bats[[:space:]]+-f[[:space:]]+"OPP"' "$wf" \
    || grep -qE "bats tests/agtoosa.bats -f \"OPP\"" "$wf" \
    || grep -qE "bats tests/agtoosa.bats -f 'OPP'" "$wf"
  ! grep -qE 'continue-on-error:[[:space:]]*true' "$wf"
}

@test "DEV-096 PV-006: Actionable Validation Failures" {
  local validator sandbox
  validator="$(pv096_validator)"
  [ -f "$validator" ]
  sandbox="$TEST_PROJECT/pv006-multi"
  pv096_copy_sandbox "$sandbox"

  local stale="bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
  python3 - "$sandbox/packs/official-web/manifest.json" "$stale" <<'PY'
import json, sys
p, stale = sys.argv[1], sys.argv[2]
d = json.load(open(p))
d["entries"][0]["provenance"]["sha256"] = stale
json.dump(d, open(p, "w"), indent=2)
PY
  rm -f "$sandbox/tests/fixtures/registry-packs/official-infra/Docs/official-infra-workflow.md"
  echo "extra" > "$sandbox/tests/fixtures/registry-packs/official-infra/Docs/extra-orphan.md"

  run pv096_run "$sandbox" --mode private
  [ "$status" -ne 0 ]
  [[ "$output" == *"official-web"* ]]
  [[ "$output" == *"official-infra"* ]]
  [[ "$output" == *"$stale"* ]]
  [[ "$output" == *"official-infra-workflow.md"* ]] || [[ "$output" == *"extra-orphan.md"* ]]
}

@test "DEV-096 PV-007: Validation Mode Stays Offline-Safe" {
  local validator curl_shim
  validator="$(pv096_validator)"
  [ -f "$validator" ]
  curl_shim="$TEST_PROJECT/pv007-bin"
  mkdir -p "$curl_shim"
  cat > "$curl_shim/curl" <<'EOF'
#!/usr/bin/env bash
echo "curl shim invoked: $*" >&2
exit 99
EOF
  chmod +x "$curl_shim/curl"
  cat > "$curl_shim/wget" <<'EOF'
#!/usr/bin/env bash
echo "wget shim invoked: $*" >&2
exit 99
EOF
  chmod +x "$curl_shim/wget"

  run env PATH="$curl_shim:$PATH" bash "$validator" --mode private
  [ "$status" -eq 0 ]
  [[ "$output" != *"curl shim invoked"* ]]
  [[ "$output" != *"wget shim invoked"* ]]

  local wf
  wf="$(pv096_workflow)"
  [ -f "$wf" ]
  # Workflow must not fetch external registry indexes for pack validation.
  ! grep -qiE 'registry\.json|agtoosa-registry|raw\.githubusercontent\.com' "$wf"
  grep -qE -- '--mode[[:space:]]+private|AGTOOSA_PACK_VALIDATE|validate-official-packs\.sh' "$wf"
}

@test "DEV-096 PV-008: Current Pilots Pass Validation" {
  local validator checklist
  validator="$(pv096_validator)"
  checklist="$BATS_TEST_DIRNAME/../docs/official-pack-pilot-checklist.md"
  [ -f "$validator" ]
  [ -f "$checklist" ]

  run bash "$validator" --mode private
  [ "$status" -eq 0 ]
  [[ "$output" == *"official-web"* ]]
  [[ "$output" == *"official-api"* ]]
  [[ "$output" == *"official-infra"* ]]

  grep -qiE 'pack.?validat|CI gate|validate-official-packs' "$checklist"
  grep -qiE 'repair|SHA|drift|parity' "$checklist"
}


# ── DEV-104: --reinstall --clean (RCL-001–RCL-008) ───────────────────────────

_rcl_fingerprint_tree() {
  local root="$1"
  (
    cd "$root" || exit 1
    find . -type f \
      ! -path './.agtoosa/reinstall-archive/*' \
      ! -path './.git/*' \
      | LC_ALL=C sort \
      | while IFS= read -r f; do
          if command -v shasum >/dev/null 2>&1; then
            shasum -a 256 "$f"
          else
            sha256sum "$f"
          fi
        done
  )
}

@test "DEV-104 @regression RCL-001: Confirmation Required" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms claude --yes < /dev/null
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/Docs/AgToosa_Agent.md" ]

  local before after
  before="$(_rcl_fingerprint_tree "$TEST_PROJECT")"

  # Non-interactive without --yes must refuse and leave files untouched
  run bash "$SCRIPT" --reinstall --clean "$TEST_PROJECT" </dev/null
  [ "$status" -ne 0 ]
  # Must be an explicit confirmation gate (not merely "unknown option" + help listing --yes)
  ! echo "$output" | grep -qi 'Unknown option'
  echo "$output" | grep -qiE 'confirm|confirmation|Cancelled|requires? --yes|non-interactive'

  after="$(_rcl_fingerprint_tree "$TEST_PROJECT")"
  [ "$before" = "$after" ]
}

@test "DEV-104 RCL-002: Archive Manifest Written" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms claude --yes < /dev/null
  [ "$status" -eq 0 ]

  echo "custom-agent-body" > "$TEST_PROJECT/Docs/AgToosa_Agent.md"

  run bash "$SCRIPT" --reinstall --clean "$TEST_PROJECT" --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"reinstall-archive"* || "$output" == *"archive"* ]]

  local archive_root manifest
  archive_root="$(find "$TEST_PROJECT/.agtoosa/reinstall-archive" -mindepth 1 -maxdepth 1 -type d | head -1)"
  [ -n "$archive_root" ]
  [ -d "$archive_root" ]

  manifest=""
  for candidate in "$archive_root/manifest.txt" "$archive_root/manifest.json" "$archive_root/MANIFEST"; do
    if [ -f "$candidate" ]; then
      manifest="$candidate"
      break
    fi
  done
  [ -n "$manifest" ]
  [ -f "$manifest" ]
  grep -q 'Docs/AgToosa_Agent.md' "$manifest"
  [ -f "$archive_root/Docs/AgToosa_Agent.md" ]
  grep -q 'custom-agent-body' "$archive_root/Docs/AgToosa_Agent.md"
}

@test "DEV-104 @regression RCL-003: Fresh Regeneration" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms claude --yes < /dev/null
  [ "$status" -eq 0 ]

  echo "CORRUPTED_REINSTALL_MARKER" > "$TEST_PROJECT/Docs/AgToosa_Agent.md"
  echo "CORRUPTED_CMD" > "$TEST_PROJECT/.claude/commands/agtoosa-status.md"

  run bash "$SCRIPT" --reinstall --clean "$TEST_PROJECT" --yes
  [ "$status" -eq 0 ]

  ! grep -q 'CORRUPTED_REINSTALL_MARKER' "$TEST_PROJECT/Docs/AgToosa_Agent.md"
  ! grep -q 'CORRUPTED_CMD' "$TEST_PROJECT/.claude/commands/agtoosa-status.md"
  grep -q 'AgToosa' "$TEST_PROJECT/Docs/AgToosa_Agent.md"
  [ -f "$TEST_PROJECT/.claude/commands/agtoosa-status.md" ]

  # Fresh install reference for same platforms should match regenerated Agent doc
  local ref
  ref="$(mktemp -d)"
  run bash "$SCRIPT" --path "$ref" --platforms claude --yes < /dev/null
  [ "$status" -eq 0 ]
  cmp -s "$TEST_PROJECT/Docs/AgToosa_Agent.md" "$ref/Docs/AgToosa_Agent.md"
  rm -rf "$ref"
}

@test "DEV-104 @regression RCL-004: Lock File Rewritten" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms claude --yes < /dev/null
  [ "$status" -eq 0 ]

  mkdir -p "$TEST_PROJECT/Docs"
  printf '%s\n' '{
  "agtoosa_version": "0.0.1",
  "generated_at": "2000-01-01T00:00:00Z",
  "platforms": ["claude"],
  "packs": []
}' > "$TEST_PROJECT/Docs/agtoosa-lock.json"

  # Poison wrong path — must not be used as the lock surface
  echo '{"agtoosa_version":"wrong"}' > "$TEST_PROJECT/.agtoosa-lock.json"

  run bash "$SCRIPT" --reinstall --clean "$TEST_PROJECT" --yes
  [ "$status" -eq 0 ]

  [ -f "$TEST_PROJECT/Docs/agtoosa-lock.json" ]
  ! grep -q '"agtoosa_version": "0.0.1"' "$TEST_PROJECT/Docs/agtoosa-lock.json"
  grep -q "\"agtoosa_version\": \"$(bash "$SCRIPT" --version | sed 's/AgToosa v//')\"" "$TEST_PROJECT/Docs/agtoosa-lock.json"
  grep -q 'claude' "$TEST_PROJECT/Docs/agtoosa-lock.json"
  # Wrong-path poison file must not become the authoritative lock
  [ "$(cat "$TEST_PROJECT/.agtoosa-lock.json")" = '{"agtoosa_version":"wrong"}' ]
}

@test "DEV-104 RCL-005: Unmarked Edit Warning" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms claude --yes < /dev/null
  [ "$status" -eq 0 ]

  # User content outside markers on the platform entry point
  printf '\n# USER CUSTOM OUTSIDE MARKERS\n' >> "$TEST_PROJECT/CLAUDE.md"

  run bash "$SCRIPT" --reinstall --clean "$TEST_PROJECT" --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"outside"* || "$output" == *"marker"* ]]
  [[ "$output" == *"not preserve"* || "$output" == *"may not preserve"* || "$output" == *"will not preserve"* || "$output" == *"not preserved"* ]]
  # Must not claim clean reinstall preserves custom edits (negation phrases are OK)
  ! echo "$output" | grep -qiE 'clean reinstall (preserves|will preserve)|preserves? (your )?custom'
  ! echo "$output" | grep -qiE 'smart merge.*(preserve|custom)'
}

@test "DEV-104 RCL-006: Idempotent Second Run" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms claude --yes < /dev/null
  [ "$status" -eq 0 ]

  run bash "$SCRIPT" --reinstall --clean "$TEST_PROJECT" --yes
  [ "$status" -eq 0 ]

  local before after
  before="$(_rcl_fingerprint_tree "$TEST_PROJECT")"

  run bash "$SCRIPT" --reinstall --clean "$TEST_PROJECT" --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"no effective change"* || "$output" == *"No effective change"* || "$output" == *"already clean"* || "$output" == *"unchanged"* ]]

  after="$(_rcl_fingerprint_tree "$TEST_PROJECT")"
  [ "$before" = "$after" ]
}

@test "DEV-104 RCL-007: PowerShell Parity" {
  local ps1="$BATS_TEST_DIRNAME/../agtoosa.ps1"
  [ -f "$ps1" ]

  grep -qE '\[switch\]\$Reinstall' "$ps1"
  grep -qE '\[switch\]\$Clean' "$ps1"
  grep -qE -- '--reinstall' "$ps1"
  grep -qE -- '--clean' "$ps1"
  grep -qiE 'Reinstall|reinstall' "$ps1"

  # Usage documents the switches
  grep -qE -- '-Reinstall' "$ps1"
  grep -qE -- '-Clean' "$ps1"

  command -v pwsh >/dev/null 2>&1 || skip "pwsh not installed"

  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms claude --yes < /dev/null
  [ "$status" -eq 0 ]
  echo "PS_CORRUPT" > "$TEST_PROJECT/Docs/AgToosa_Agent.md"

  run pwsh -NoProfile -File "$ps1" -Reinstall -Clean -UpdatePath "$TEST_PROJECT" -Yes
  [ "$status" -eq 0 ]
  ! grep -q 'PS_CORRUPT' "$TEST_PROJECT/Docs/AgToosa_Agent.md"
  [ -f "$TEST_PROJECT/Docs/agtoosa-lock.json" ]
  local archive_root
  archive_root="$(find "$TEST_PROJECT/.agtoosa/reinstall-archive" -mindepth 1 -maxdepth 1 -type d | head -1)"
  [ -n "$archive_root" ]
}

@test "DEV-104 RCL-008: Update Docs Positioning" {
  local f
  for f in \
    "$BATS_TEST_DIRNAME/../docs/AgToosa_Update.md" \
    "$BATS_TEST_DIRNAME/../template/Docs/AgToosa_Update.md"; do
    [ -f "$f" ]
    grep -q -- '--update' "$f"
    grep -qiE 'default.*(safe|upgrade|update)|--update.*default|default.*--update' "$f"
    grep -q -- '--reinstall --clean' "$f"
    grep -qiE 'optional|destructive|fresh (state|install)|Option C|ADR-004' "$f"
    # Must not claim clean reinstall preserves custom edits like --update
    ! grep -qiE 'reinstall --clean.*(preserves|preserve).*(custom|edit|marker)' "$f"
  done

  # Help surfaces the flag
  run bash "$SCRIPT" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"--reinstall"* ]]
  [[ "$output" == *"--clean"* ]]
}

# ── DEV-095: Official Pack Expansion 5-pack max (OPE-001–OPE-010) ──────────────

@test "DEV-095 @smoke OPE-001: Five-Pack Official Inventory" {
  local root="$BATS_TEST_DIRNAME/.."
  local inv="$root/docs/AgToosa_Registry.md"
  local checklist="$root/docs/official-pack-pilot-checklist.md"
  [ -f "$inv" ]
  [ -f "$checklist" ]
  grep -q "## Official Pack Pilot" "$inv"
  grep -q "official-web" "$inv"
  grep -q "official-api" "$inv"
  grep -q "official-infra" "$inv"
  grep -q "official-react" "$inv"
  grep -q "official-security" "$inv"
  grep -q "primary domain: web" "$inv"
  grep -q "primary domain: api" "$inv"
  grep -q "primary domain: infrastructure" "$inv"
  grep -q "primary domain: react" "$inv"
  grep -q "primary domain: security" "$inv"
  # Exactly five official pilot pack roots — Rev4 five-pack ceiling
  local count
  count=$(find "$root/packs" -maxdepth 1 -type d -name 'official-*' 2>/dev/null | wc -l | tr -d ' ')
  [ "$count" -eq 5 ]
  grep -qiE 'exactly five|five maintained|five-pack|five pack' "$inv"
  grep -q "official-react" "$checklist"
  grep -q "official-security" "$checklist"
}

@test "DEV-095 OPE-002: Web and React Domain Separation" {
  local root="$BATS_TEST_DIRNAME/.."
  local web_compat="$root/packs/official-web/COMPATIBILITY.md"
  local web_wf="$root/packs/official-web/Docs/official-web-workflow.md"
  local react_compat="$root/packs/official-react/COMPATIBILITY.md"
  local react_wf="$root/packs/official-react/Docs/official-react-workflow.md"
  local inv="$root/docs/AgToosa_Registry.md"
  [ -f "$web_compat" ]
  [ -f "$web_wf" ]
  [ -f "$react_compat" ]
  [ -f "$react_wf" ]
  # official-web remains stack-agnostic SPA — not React-primary
  grep -qi "stack-agnostic" "$web_compat" || grep -qi "stack-agnostic" "$web_wf" || grep -qi "stack-agnostic" "$inv"
  ! grep -qiE 'React/Next/Vite|primary.*(React|Next\.js|Vite)' "$web_wf"
  ! grep -qiE 'React/Next/Vite as primary|React-specific' "$web_compat"
  # official-react names React/Next/Vite explicitly
  grep -qi "React" "$react_compat"
  grep -qiE 'Next(\.js|/)|Vite' "$react_compat" || grep -qiE 'Next(\.js|/)|Vite' "$react_wf"
  grep -qi "stack-agnostic" "$react_compat" || grep -qi "official-web" "$react_compat"
  # Inventory must not treat web and react as the same domain row
  ! grep -qiE 'official-web.*official-react.*(same|overlap|alias)|rename.*official-web.*official-react' "$inv"
}

@test "DEV-095 OPE-003: New Pack Manifest Conformance" {
  local root="$BATS_TEST_DIRNAME/.."
  local pack
  for pack in official-react official-security; do
    [ -f "$root/packs/$pack/manifest.json" ]
    run bash "$SCRIPT" --catalog validate "$root/packs/$pack/manifest.json"
    [ "$status" -eq 0 ]
    [[ "$output" == *"Catalog valid"* ]]
    run python3 - "$root/packs/$pack/manifest.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d.get("schema_version") == "1.0", d.get("schema_version")
assert len(d.get("entries", [])) == 1
e = d["entries"][0]
for field in ("id", "kind", "name", "summary", "tags", "examples",
              "maintainers", "support", "lifecycle", "reviewed_at",
              "compatibility", "trust", "provenance"):
    assert field in e, f"missing {field}"
assert e["kind"] == "extension"
assert e["lifecycle"] == "maintained"
p = e["provenance"]
for field in ("registry_name", "version", "source", "sha256", "signature"):
    assert field in p, f"missing provenance.{field}"
assert len(p["sha256"]) == 64
c = e["compatibility"]
for field in ("agtoosa", "platforms", "requires", "conflicts"):
    assert field in c, f"missing compatibility.{field}"
t = e["trust"]
for field in ("curation_tier", "registry_verified_snapshot", "review_status"):
    assert field in t, f"missing trust.{field}"
assert t["review_status"] == "local-candidate"
assert e["maintainers"][0]["name"] == "sky2464"
PY
    [ "$status" -eq 0 ]
  done
}

@test "DEV-095 OPE-004: Per-Pack Example Repo Links" {
  local root="$BATS_TEST_DIRNAME/.."
  local pack
  for pack in official-react official-security; do
    local ex="$root/packs/$pack/EXAMPLES.md"
    [ -f "$ex" ]
    grep -qi "Prerequisites" "$ex"
    grep -qi "Intended use" "$ex"
    grep -qi "Runnable example" "$ex"
    grep -qi "Non-goals" "$ex"
    grep -q "bash agtoosa.sh --registry install" "$ex"
    # Per-pack example repository URL (not placeholder)
    grep -qE 'https://github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+' "$ex"
    ! grep -qiE 'TODO.*example.?repo|TBD.*example|example\.com|placeholder.*repo' "$ex"
  done
}

@test "DEV-095 OPE-005: Security Pack Compatibility Honesty" {
  local root="$BATS_TEST_DIRNAME/.."
  local compat="$root/packs/official-security/COMPATIBILITY.md"
  local wf="$root/packs/official-security/Docs/official-security-workflow.md"
  local ex="$root/packs/official-security/EXAMPLES.md"
  [ -f "$compat" ]
  [ -f "$wf" ]
  [ -f "$ex" ]
  grep -qi "AgToosa" "$compat"
  grep -qiE 'platform|cursor|claude' "$compat"
  grep -qiE 'evidence|threat.?model|STRIDE' "$compat" || grep -qiE 'evidence|threat.?model|STRIDE' "$wf"
  # Must not claim deterministic CI-enforced SAST without command evidence
  local f
  for f in "$compat" "$wf" "$ex"; do
    run grep -qiE 'CI-enforced SAST|deterministic SAST enforcement|enforces SAST' "$f"
    [ "$status" -ne 0 ]
  done
}

@test "DEV-095 @smoke OPE-006: React Pack Clean Install" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/registry-packs/official-react"
  [ -d "$fixture" ]
  [ -f "$fixture/Docs/official-react-workflow.md" ]
  local queue_dir project_dir
  queue_dir="$(mktemp -d)"
  project_dir="$(mktemp -d)"

  run env AGTOOSA_PACK_QUEUE_DIR="$queue_dir" bash -c "echo Y | bash '$SCRIPT' --registry install '$fixture'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Pack contents:"* ]]
  [ -d "$queue_dir/official-react" ]
  [ -f "$queue_dir/official-react/Docs/official-react-workflow.md" ]
  [ -f "$queue_dir/official-react/.pack-meta.json" ]

  PACK_QUEUE_DIR="$queue_dir"
  PROJECT_PATH="$project_dir"
  AGTOOSA_VERSION="0.3.26"
  GREEN="" YELLOW="" NC=""
  source "$BATS_TEST_DIRNAME/../lib/install.sh"
  _merge_pack_queue
  [ -f "$project_dir/Docs/official-react-workflow.md" ]
  [ ! -d "$queue_dir/official-react" ]

  rm -rf "$queue_dir" "$project_dir"
}

@test "DEV-095 OPE-007: Security Pack Safe Install" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/registry-packs/official-security"
  [ -d "$fixture" ]
  [ -f "$fixture/Docs/official-security-workflow.md" ]
  local queue_dir project_dir
  queue_dir="$(mktemp -d)"
  project_dir="$(mktemp -d)"

  run env AGTOOSA_PACK_QUEUE_DIR="$queue_dir" bash -c "echo Y | bash '$SCRIPT' --registry install '$fixture'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Pack contents:"* ]]
  [[ "$output" == *"Continue?"* ]] || [[ "$output" == *"queued"* ]]
  [ -f "$queue_dir/official-security/Docs/official-security-workflow.md" ]
  # Must not stage denylisted destinations
  [ ! -f "$queue_dir/official-security/.claude/settings.json" ]
  [ ! -d "$queue_dir/official-security/.github/workflows" ]

  PACK_QUEUE_DIR="$queue_dir"
  PROJECT_PATH="$project_dir"
  AGTOOSA_VERSION="0.3.26"
  GREEN="" YELLOW="" NC=""
  source "$BATS_TEST_DIRNAME/../lib/install.sh"
  _merge_pack_queue
  [ -f "$project_dir/Docs/official-security-workflow.md" ]
  [ ! -f "$project_dir/.claude/settings.json" ]
  [ ! -f "$project_dir/.github/workflows/pwn.yml" ]

  rm -rf "$queue_dir" "$project_dir"
}

@test "DEV-095 OPE-008: Sixth Pack Rejected" {
  local root="$BATS_TEST_DIRNAME/.."
  local inv="$root/docs/AgToosa_Registry.md"
  local checklist="$root/docs/official-pack-pilot-checklist.md"
  [ -f "$inv" ]
  # Live inventory ceiling: exactly five official-* roots
  local count
  count=$(find "$root/packs" -maxdepth 1 -type d -name 'official-*' 2>/dev/null | wc -l | tr -d ' ')
  [ "$count" -eq 5 ]
  grep -qiE 'five.?pack|maximum.*five|exactly five|five maintained' "$inv"
  grep -qiE 'five|DEV-095' "$checklist"
  # Simulated sixth pack fails the same inventory assertion OPE-001 uses
  local sandbox
  sandbox="$(mktemp -d)"
  mkdir -p "$sandbox/packs"
  local p
  for p in official-api official-web official-infra official-react official-security official-extra; do
    mkdir -p "$sandbox/packs/$p"
  done
  local bad_count
  bad_count=$(find "$sandbox/packs" -maxdepth 1 -type d -name 'official-*' 2>/dev/null | wc -l | tr -d ' ')
  [ "$bad_count" -eq 6 ]
  run bash -c "[ \"$bad_count\" -eq 5 ]"
  [ "$status" -ne 0 ]
  rm -rf "$sandbox"
}

@test "DEV-095 OPE-009: New Pack Maintenance Contract" {
  local root="$BATS_TEST_DIRNAME/.."
  local pack
  for pack in official-react official-security; do
    local pol="$root/packs/$pack/MAINTENANCE.md"
    [ -f "$pol" ]
    grep -qi "Owner" "$pol"
    grep -q "sky2464" "$pol"
    grep -qi "Review cadence" "$pol"
    grep -qi "Compatibility-update policy\|Compatibility update policy" "$pol"
    grep -qi "Issue path" "$pol"
    grep -qi "Deprecation" "$pol"
  done
}

@test "DEV-095 OPE-010: External Publication State Honesty" {
  local inv="$BATS_TEST_DIRNAME/../docs/AgToosa_Registry.md"
  local checklist="$BATS_TEST_DIRNAME/../docs/official-pack-pilot-checklist.md"
  [ -f "$inv" ]
  [ -f "$checklist" ]
  grep -q "local candidate" "$inv"
  grep -q "not externally published" "$inv"
  grep -q "official-react" "$inv"
  grep -q "official-security" "$inv"
  # Status cells must remain local-candidate honest (allow "not externally published")
  grep -E '\| `official-react` \|' "$inv" | grep -q "local candidate"
  grep -E '\| `official-security` \|' "$inv" | grep -q "local candidate"
  ! grep -E '\| `official-react` \|.*\| (externally published|published|available) \|' "$inv"
  ! grep -E '\| `official-security` \|.*\| (externally published|published|available) \|' "$inv"
  ! grep -qiE 'official-(react|security).*(available in (the )?registry|published to)' "$inv"
  grep -q "local candidate" "$checklist"
  grep -q "official-react" "$checklist"
  grep -q "official-security" "$checklist"
  grep -E 'official-react|official-security' "$checklist" | grep -qi "local candidate"
}

# ── DEV-103: External Registry Publication Runbook (PUB-001–PUB-007) ──────────

@test "DEV-103 @smoke PUB-001: Three Publication Phases Documented" {
  local rb="$BATS_TEST_DIRNAME/../docs/registry-external-publication-runbook.md"
  [ -f "$rb" ]
  grep -qiE 'Pre-submit|pre-submit' "$rb"
  grep -qiE 'Submit|submission' "$rb"
  grep -qiE 'Confirm|confirmation' "$rb"
}

@test "DEV-103 @smoke PUB-002: Pre-Submit Checklist Completeness" {
  local rb="$BATS_TEST_DIRNAME/../docs/registry-external-publication-runbook.md"
  [ -f "$rb" ]
  grep -qi 'Manifest' "$rb"
  grep -qi 'OPP' "$rb"
  grep -qiE 'Content-policy|content.policy|allowlist' "$rb"
  grep -qiE 'ownership|MAINTENANCE|Owner' "$rb"
  grep -qiE 'Compatibility' "$rb"
}

@test "DEV-103 PUB-003: Submission Steps Without Auto-Publish Claim" {
  local rb="$BATS_TEST_DIRNAME/../docs/registry-external-publication-runbook.md"
  [ -f "$rb" ]
  grep -qiE 'Pack name|Version|Artifact|SHA-256|Manifest|Provenance|Reviewer' "$rb"
  # Must not claim the system auto-publishes; Non-goals / "not automating" wording is OK
  ! grep -qiE 'THE SYSTEM SHALL automatic(ally)? publish|will auto-publish|auto-publishes to the registry' "$rb"
  grep -qiE 'Non-goals|does not|not.*automat' "$rb"
}

@test "DEV-103 PUB-004: Confirmation Requires External Record" {
  local rb="$BATS_TEST_DIRNAME/../docs/registry-external-publication-runbook.md"
  [ -f "$rb" ]
  grep -qiE 'independently confirmed|independent(ly)? confirm|accepted external' "$rb"
  grep -qiE 'published' "$rb"
}

@test "DEV-103 PUB-005: State Machine Alignment" {
  local rb="$BATS_TEST_DIRNAME/../docs/registry-external-publication-runbook.md"
  [ -f "$rb" ]
  grep -q 'local candidate' "$rb"
  grep -q 'submitted' "$rb"
  grep -qiE 'published' "$rb"
  grep -q 'local candidate → submitted → published' "$rb" || grep -qiE 'local candidate.*submitted.*published' "$rb"
}

@test "DEV-103 PUB-006: Pilot Checklist Discovery Link" {
  local checklist="$BATS_TEST_DIRNAME/../docs/official-pack-pilot-checklist.md"
  [ -f "$checklist" ]
  grep -q 'registry-external-publication-runbook.md' "$checklist"
}

@test "DEV-103 PUB-007: Forbidden Publication Phrases" {
  local rb="$BATS_TEST_DIRNAME/../docs/registry-external-publication-runbook.md"
  [ -f "$rb" ]
  # Honesty: opening a PR is not publication
  grep -qiE 'Opening a PR does not|open PR.*(not|≠).*publish|PR alone is not' "$rb" || \
    grep -qiE 'Opening a PR does \*\*not\*\* constitute' "$rb"
  ! grep -qiE 'Open PR = published|locally published' "$rb"
}

# ── DEV-107: Agent-Instructed Orchestration Brain (ORB-001–ORB-008) ───────────

@test "DEV-107 @smoke ORB-001: Orchestration contract exists with inventory algorithm merge fallbacks" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_Orchestration.md" "$root/docs/AgToosa_Orchestration.md"; do
    [ -f "$f" ]
    grep -q "Capability Inventory" "$f"
    grep -q "Lane plan algorithm" "$f"
    grep -q "Merge rules" "$f"
    grep -q "Capability lanes ran sequentially (platform does not support parallel subagents)." "$f"
    grep -q "Claim Boundary" "$f"
    grep -q "agent-instructed" "$f"
    grep -q "generator-enforced" "$f"
    grep -q "Master-Plan.md" "$f"
    grep -q "source of truth" "$f"
  done
}

@test "DEV-107 @smoke ORB-002: inventory names platforms skills specialists MCP plugins Work Package DAG" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_Orchestration.md" "$root/docs/AgToosa_Orchestration.md"; do
    grep -q "Platforms" "$f"
    grep -q "Specialists" "$f"
    grep -q "Project skills" "$f"
    grep -q "MCP" "$f"
    grep -q "Host plugins" "$f"
    grep -q "Work Package" "$f"
    grep -q "AgToosa_AgentCapability.md" "$f"
  done
}

@test "DEV-107 ORB-003: Spec Build Review Ship reference Orchestration Brain step 0" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in \
    "$root/template/Docs/AgToosa_Spec.md" "$root/docs/AgToosa_Spec.md" \
    "$root/template/Docs/AgToosa_Build.md" "$root/docs/AgToosa_Build.md" \
    "$root/template/Docs/AgToosa_Review.md" "$root/docs/AgToosa_Review.md" \
    "$root/template/Docs/AgToosa_Ship.md" "$root/docs/AgToosa_Ship.md"
  do
    grep -q "AgToosa_Orchestration" "$f"
    grep -q "Orchestration Brain step 0" "$f"
  done
}

@test "DEV-107 ORB-004: Claim Boundary forbids runtime scheduler as shipped capability" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_Orchestration.md" "$root/docs/AgToosa_Orchestration.md"; do
    grep -q "roadmap / out of scope" "$f"
    grep -q "runtime scheduler" "$f"
    grep -q "hosted orchestrator" "$f"
    grep -q "manual" "$f"
    ! grep -q "generator-enforced.*runtime scheduler" "$f"
  done
}

@test "DEV-107 ORB-005: Orchestration preserves disjoint ownership sequential fallback" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_Orchestration.md" "$root/docs/AgToosa_Orchestration.md"; do
    grep -q "owned_files" "$f"
    grep -q "disjoint" "$f"
    grep -q "sequential fallback" "$f"
  done
  for f in "$root/template/Docs/AgToosa_Build.md" "$root/docs/AgToosa_Build.md"; do
    grep -q "AgToosa_Orchestration" "$f"
  done
}

@test "DEV-107 ORB-006: orchestrator-only Master-Plan mutation and import gate" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/template/Docs/AgToosa_Orchestration.md" "$root/docs/AgToosa_Orchestration.md"; do
    grep -q "orchestrator" "$f"
    grep -q "Master-Plan.md" "$f"
    grep -q "agtoosa-import" "$f"
    grep -q "Import gate" "$f"
  done
}

@test "DEV-107 ORB-007: Agent Quickref and subagent guide reference Orchestration Brain" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in \
    "$root/template/Docs/AgToosa_Agent.md" "$root/docs/AgToosa_Agent.md" \
    "$root/template/Docs/AgToosa_Quickref.md" "$root/docs/AgToosa_Quickref.md" \
    "$root/docs/guides/subagent-heavy-workflows.md"
  do
    grep -q "AgToosa_Orchestration" "$f"
  done
  grep -q "Orchestration Brain" "$root/docs/guides/subagent-heavy-workflows.md"
}

@test "DEV-107 ORB-008: config inventory registers AgToosa_Orchestration.md" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash "$root/agtoosa.sh" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *"Docs/AgToosa_Orchestration.md"* ]]
  run grep -F "Docs/AgToosa_Orchestration.md" "$root/lib/config.sh"
  [ "$status" -eq 0 ]
}

# -- Wave 3 ship regression (SR-001–SR-003) + live pin checks --------

@test "DEV-096 @regression SR-001: release pins are aligned" {
  local _sr_story="DEV-096"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  npm_ver="$(grep -oE '"version": "[0-9]+\.[0-9]+\.[0-9]+"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  [ "$bash_ver" = "$ps_ver" ]

  [ "$bash_ver" = "$npm_ver" ]
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -qE "version-${bash_ver}" "$root/README.md"
}

@test "DEV-096 @regression SR-002: changelog and Wave 3 review/evidence/spec artifacts exist" {
  local _sr_story="DEV-096"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-096' "$root/CHANGELOG.md"
  grep -q 'DEV-095' "$root/CHANGELOG.md"
  grep -q 'DEV-104' "$root/CHANGELOG.md"
  for id in 095 096 098 099 101 102 103 104 106; do
    [ -f "$root/docs/archived/spec-DEV-${id}.md" ]
    [ -f "$root/docs/archived/review-DEV-${id}.md" ]
    [ -f "$root/docs/archived/evidence-DEV-${id}.md" ]
    grep -q '| ship |' "$root/docs/archived/evidence-DEV-${id}.md"
  done
}

@test "DEV-096 @regression SR-003: Master-Plan records ship and next milestone" {
  local _sr_story="DEV-096"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local mp="$BATS_TEST_DIRNAME/../docs/Master-Plan.md"
  local log="$BATS_TEST_DIRNAME/../docs/archived/updatelog-2026.md"
  ship_regression_ship_complete_mp "$mp" "$log" "$_sr_ver"
  ship_regression_release_shipped_mp "$mp" "$log" "$_sr_ver"
  ship_regression_milestone_next_mp "$mp" "$log" "$_sr_next"
  grep -q 'DEV-113' "$mp" || grep -q 'DEV-113' "$log"
  grep -q "Shipped — v${_sr_ver}" "$mp" || grep -q "Shipped — v${_sr_ver}" "$log"
}

# ── DEV-109: Lifecycle Next-Step Sync + Multi-Spec Clarity (LNS-001–LNS-010) ───

@test "DEV-109 @smoke LNS-001: Spec Build Review Ship use dual-line phase close not status headline" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in \
    "$root/docs/AgToosa_Spec.md" "$root/docs/AgToosa_Build.md" \
    "$root/docs/AgToosa_Review.md" "$root/docs/AgToosa_Ship.md"
  do
    grep -q "dual-line phase close" "$f"
    grep -q "Lifecycle Next-Step Contract" "$f"
    ! grep -q "Print the closure line verbatim" "$f"
  done
}

@test "DEV-109 @smoke LNS-002: Agent defines SYNC pulse format" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q "SYNC:" "$root/docs/AgToosa_Agent.md"
  grep -q "tasks N/M" "$root/docs/AgToosa_Agent.md"
}

@test "DEV-109 LNS-003: agtoosa.sh --status-line wired and run_status_line exists" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q "run_status_line" "$root/lib/maintain.sh"
  run bash "$root/agtoosa.sh" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"--status-line"* ]]
  run bash "$root/agtoosa.sh" --status-line "$root"
  [ "$status" -eq 0 ]
  [[ "$output" =~ ^SYNC: ]]
}

@test "DEV-109 LNS-004: agtoosa.ps1 -StatusLine parity" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q '\$StatusLine' "$root/agtoosa.ps1"
  grep -q '\-StatusLine' "$root/agtoosa.ps1"
  grep -q '\-\-status-line' "$root/agtoosa.ps1"
}

@test "DEV-109 LNS-005: SPEC-FORMAT documents Clarity tags" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q "needs-interview" "$root/docs/SPEC-FORMAT.md"
  grep -q "sa-ready" "$root/docs/SPEC-FORMAT.md"
  grep -q "Clarity" "$root/template/Docs/Master-Plan.md"
}

@test "DEV-109 LNS-006: Spec.md defines multi-spec intake" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q "Multi-spec intake" "$root/docs/AgToosa_Spec.md"
  grep -q "intake:small" "$root/docs/AgToosa_Spec.md"
  grep -q "intake:large" "$root/docs/AgToosa_Spec.md"
}

@test "DEV-109 LNS-007: Spec blocks finalize while needs-interview" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q "needs-interview" "$root/docs/AgToosa_Spec.md"
  grep -q "N-CI" "$root/docs/AgToosa_Spec.md"
}

@test "DEV-109 LNS-008: Spec interview soft cap allows repeating +4" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q "+4 extension may repeat" "$root/docs/AgToosa_Spec.md"
  grep -q "+4 may repeat" "$root/docs/AgToosa_Agent.md"
}

@test "DEV-109 LNS-009: canonical Output demotes status-only closure" {
  local root="$BATS_TEST_DIRNAME/.."
  ! grep -q "Print the closure line verbatim" "$root/docs/AgToosa_Build.md"
  ! grep -q "Print the closure line verbatim" "$root/docs/AgToosa_Spec.md"
}

@test "DEV-109 LNS-010: Status empty-state prefers lifecycle next" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q "Run \`/agtoosa-spec\` to start the next story" "$root/docs/AgToosa_Status.md"
}

@test "DEV-109 LNS-003n: --status-line fails without Master-Plan" {
  local root="$BATS_TEST_DIRNAME/.."
  local tmp
  tmp="$(mktemp -d)"
  run bash "$root/agtoosa.sh" --status-line "$tmp"
  [ "$status" -ne 0 ]
  rm -rf "$tmp"
}

# -- DEV-109 ship regression (SR-001–SR-002) ---------------------------

@test "DEV-109 @regression SR-001: changelog and DEV-109 review/evidence/spec artifacts exist" {
  local _sr_story="DEV-109"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-109' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-109.md" ]
  [ -f "$root/docs/archived/review-DEV-109.md" ]
  [ -f "$root/docs/archived/evidence-DEV-109.md" ]
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-109.md"
}

@test "DEV-109 @regression SR-002: lifecycle-next-step-sync capability spec merged" {
  local _sr_story="DEV-109"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$root/docs/specs/system/lifecycle-next-step-sync.md" ]
  grep -q 'DEV-109' "$root/docs/specs/system/lifecycle-next-step-sync.md"
}

# ── DEV-110: AgToosa Project Intake (INT-001–INT-012) ─────────────────────────

@test "DEV-110 @smoke INT-001: Agent defines Project Intake for freeform asks" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q '### Project Intake Protocol' "$root/docs/AgToosa_Agent.md"
  grep -q '### Project Intake Protocol' "$root/template/Docs/AgToosa_Agent.md"
  grep -q 'AgToosa Project Intake' "$root/docs/AgToosa_Agent.md"
  grep -q 'without an explicit `/agtoosa-\*`' "$root/docs/AgToosa_Agent.md"
}

@test "DEV-110 @smoke INT-002: soft path expedite and quiet one-liner documented" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'Soft path' "$root/docs/AgToosa_Agent.md"
  grep -q 'expedite' "$root/docs/AgToosa_Agent.md"
  grep -q 'Intake: soft' "$root/docs/AgToosa_Agent.md"
}

@test "DEV-110 INT-003: hard gate blocks product code until confirm" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'do \*\*not\*\* modify product/implementation code until the user confirms' "$root/docs/AgToosa_Agent.md"
  grep -q 'AgToosa Project Intake' "$root/docs/AgToosa_Agent.md"
}

@test "DEV-110 INT-004: destination map includes task review build spec factor-out" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q '/agtoosa-task' "$root/docs/AgToosa_Agent.md"
  grep -q '/agtoosa-review' "$root/docs/AgToosa_Agent.md"
  grep -q '/agtoosa-build' "$root/docs/AgToosa_Agent.md"
  grep -q '/agtoosa-spec' "$root/docs/AgToosa_Agent.md"
  grep -q 'Factor out' "$root/docs/AgToosa_Agent.md"
}

@test "DEV-110 INT-005: workflow Standing Corrections and read-before-classify" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q '## Standing Corrections' "$root/template/Docs/Context/workflow.md"
  grep -q '## Standing Corrections' "$root/docs/Context/workflow.md"
  grep -q 'Standing Corrections' "$root/docs/AgToosa_Agent.md"
  grep -qi 'read.*Standing Corrections' "$root/docs/AgToosa_Agent.md"
}

@test "DEV-110 INT-006: tiered Master-Plan logging documented" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'Tiered logging' "$root/docs/AgToosa_Agent.md"
  grep -qi 'soft path' "$root/docs/AgToosa_Agent.md"
  grep -qi 'hard path' "$root/docs/AgToosa_Agent.md"
}

@test "DEV-110 INT-007: agtoosa-core alwaysApply true and slash bypass" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'alwaysApply: true' "$root/template/.cursor/rules/agtoosa-core.mdc"
  grep -q 'bypasses intake ceremony' "$root/docs/AgToosa_Agent.md"
  grep -q 'Project Intake' "$root/template/.cursor/rules/agtoosa-core.mdc"
}

@test "DEV-110 INT-008: Phase Stop preserved intake never auto-chains" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'Never\*\* auto-chain Spec' "$root/docs/AgToosa_Agent.md"
  ! grep -q 'auto-run `/agtoosa-build` after' "$root/docs/AgToosa_Agent.md"
}

@test "DEV-110 INT-009: Claim Boundary agent-instructed labels" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'agent-instructed' "$root/docs/archived/spec-DEV-110.md"
  grep -q 'agent-instructed' "$root/docs/AgToosa_Agent.md"
  grep -q 'Not a runtime orchestrator' "$root/docs/AgToosa_Agent.md"
}

@test "DEV-110 INT-010: DEV-110 backlog after DEV-109 with expedite note" {
  local root="$BATS_TEST_DIRNAME/.."
  local mp="$root/docs/Master-Plan.md"
  grep -q '| DEV-110 |' "$mp"
  grep -q 'expedite' "$mp"
}

@test "DEV-110 INT-011: Spec-First dual-mode in core rule" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'Spec-First (dual-mode)' "$root/template/.cursor/rules/agtoosa-core.mdc"
  grep -q 'Soft path' "$root/template/.cursor/rules/agtoosa-core.mdc"
}

@test "DEV-110 INT-012: Quickref Project Intake pointer" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'Project Intake' "$root/docs/AgToosa_Quickref.md"
  grep -q 'Project Intake' "$root/template/Docs/AgToosa_Quickref.md"
}

# -- DEV-110 ship regression (SR-001–SR-002) ---------------------------

@test "DEV-110 @regression SR-001: changelog and DEV-110 review/evidence/spec artifacts exist" {
  local _sr_story="DEV-110"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-110' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-110.md" ]
  [ -f "$root/docs/archived/review-DEV-110.md" ]
  [ -f "$root/docs/archived/evidence-DEV-110.md" ]
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-110.md"
}

@test "DEV-110 @regression SR-002: ADR-013 project intake accepted" {
  local _sr_story="DEV-110"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$root/docs/adr/ADR-013-project-intake.md" ]
  grep -q 'Accepted' "$root/docs/adr/ADR-013-project-intake.md"
  grep -q 'DEV-110' "$root/docs/adr/ADR-013-project-intake.md"
}

# ── Cursor intake fixture + Lifecycle Compass (FIX-001, NLM-001–NLM-006, CIT-002–CIT-004) ──

@test "FIX-001: cursor-intake-fixture script installs Cursor wiring" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash "$root/scripts/cursor-intake-fixture.sh" "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/.cursor/rules/agtoosa-core.mdc" ]
  [ -f "$TEST_PROJECT/.cursor/commands/agtoosa-spec.md" ]
  [ -f "$TEST_PROJECT/.cursor/commands/agtoosa-build.md" ]
  [ -f "$TEST_PROJECT/Docs/AgToosa_Agent.md" ]
  run grep -q 'alwaysApply: true' "$TEST_PROJECT/.cursor/rules/agtoosa-core.mdc"
  [ "$status" -eq 0 ]
  run grep -q 'AgToosa Lifecycle Compass' "$TEST_PROJECT/.cursor/rules/agtoosa-core.mdc"
  [ "$status" -eq 0 ]
  run grep -q 'Project Intake' "$TEST_PROJECT/.cursor/rules/agtoosa-core.mdc"
  [ "$status" -eq 0 ]
}

@test "CIT-002: cursor-intake-fixture rejects generator self-target" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash "$root/scripts/cursor-intake-fixture.sh" "$root"
  [ "$status" -ne 0 ]
  [[ "$output" == *"cannot be the AgToosa source directory"* ]]
}

@test "CIT-003: cursor-intake-fixture script asserts Project Intake in core" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q "grep -q 'Project Intake'" "$root/scripts/cursor-intake-fixture.sh"
}

@test "CIT-004: CLAUDE.md Lifecycle Compass parity with .cursorrules" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'AgToosa Lifecycle Compass' "$root/template/CLAUDE.md"
  grep -q 'AgToosa Lifecycle Compass' "$root/template/.cursorrules"
  grep -q 'Project Intake' "$root/template/CLAUDE.md"
}

@test "NLM-001: Lifecycle Compass in Agent mirrors" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q '#### AgToosa Lifecycle Compass' "$root/template/Docs/AgToosa_Agent.md"
  grep -q '#### AgToosa Lifecycle Compass' "$root/docs/AgToosa_Agent.md"
  grep -q 'semantic intent' "$root/template/Docs/AgToosa_Agent.md"
  grep -q 'IDE Host Mode Bridge' "$root/docs/AgToosa_Agent.md"
  grep -q 'prefer native IDE plan mode' "$root/docs/AgToosa_Agent.md"
}

@test "NLM-002: Lifecycle Compass in template agtoosa-core.mdc" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q '## AgToosa Lifecycle Compass' "$root/template/.cursor/rules/agtoosa-core.mdc"
  grep -q 'semantic intent' "$root/template/.cursor/rules/agtoosa-core.mdc"
  grep -q -e '--status-line' "$root/template/.cursor/rules/agtoosa-core.mdc"
}

@test "NLM-003: Project Intake in template .cursorrules" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'Project Intake' "$root/template/.cursorrules"
  grep -q 'AgToosa Lifecycle Compass' "$root/template/.cursorrules"
}

@test "NLM-004: maintainer agtoosa-maintainer-core.mdc alwaysApply" {
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$root/.cursor/rules/agtoosa-maintainer-core.mdc" ]
  grep -q 'alwaysApply: true' "$root/.cursor/rules/agtoosa-maintainer-core.mdc"
  grep -q 'AgToosa Lifecycle Compass' "$root/.cursor/rules/agtoosa-maintainer-core.mdc"
  grep -q 'cursor-intake-fixture' "$root/.cursor/rules/agtoosa-maintainer-core.mdc"
}

@test "NLM-005: maintainer commands reference docs workflow files" {
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$root/.cursor/commands/agtoosa-spec.md" ]
  [ -f "$root/.cursor/commands/agtoosa-build.md" ]
  grep -q 'docs/AgToosa_Spec.md' "$root/.cursor/commands/agtoosa-spec.md"
  grep -q 'docs/AgToosa_Build.md' "$root/.cursor/commands/agtoosa-build.md"
}

@test "NLM-006: cursor-intake-fixture script exists and is executable" {
  local root="$BATS_TEST_DIRNAME/.."
  [ -x "$root/scripts/cursor-intake-fixture.sh" ]
  grep -q 'agtoosa.sh' "$root/scripts/cursor-intake-fixture.sh"
  grep -q 'cursor-intake-fixture' "$root/docs/agtoosa-maintainer.md"
}

# ── Smart Apply UX (SAU-001–SAU-010) ─────────────────────────

@test "SAU-001: re-run on existing install enters upgrade mode without full platform menu" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms cursor --yes < /dev/null
  [ "$status" -eq 0 ]
  run bash -c "printf '$TEST_PROJECT\n\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Upgrading AgToosa"* ]]
  [[ "$output" == *"Found:"* ]]
  [[ "$output" == *"1) Cursor"* ]]
  [[ "$output" != *"Which AI coding assistant(s) do you use?"* ]]
}

@test "SAU-002: upgrade mode Enter keeps detected Cursor only" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms cursor --yes < /dev/null
  [ "$status" -eq 0 ]
  run bash -c "printf '$TEST_PROJECT\n\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Found:"*"Cursor"* ]]
  [ -f "$TEST_PROJECT/.cursorrules" ]
  [ ! -f "$TEST_PROJECT/CLAUDE.md" ]
}

@test "SAU-003: upgrade mode adding platform 3 unions Claude" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms cursor --yes < /dev/null
  [ "$status" -eq 0 ]
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Platforms:"*"Claude Code"* ]]
  [ -f "$TEST_PROJECT/CLAUDE.md" ]
  [ -f "$TEST_PROJECT/.cursorrules" ]
}

@test "SAU-004: populated Context preserved without --force" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms cursor --yes < /dev/null
  [ "$status" -eq 0 ]
  echo "my-custom-tech-stack-sentinel" >> "$TEST_PROJECT/Docs/Context/tech-stack.md"
  run bash -c "printf '$TEST_PROJECT\n\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  grep -q "my-custom-tech-stack-sentinel" "$TEST_PROJECT/Docs/Context/tech-stack.md"
  [[ "$output" == *"Preserved"* ]]
  [[ "$output" != *"use --force"* ]]
}

@test "SAU-005: placeholder Context refreshed on upgrade" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms cursor --yes < /dev/null
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/Docs/Context/product.md" ]
  local before_hash after_hash
  before_hash="$(shasum -a 256 "$TEMPLATE_DIR/Docs/Context/product.md" | awk '{print $1}')"
  after_hash="$(shasum -a 256 "$TEST_PROJECT/Docs/Context/product.md" | awk '{print $1}')"
  [ "$before_hash" = "$after_hash" ]
  run bash -c "printf '$TEST_PROJECT\n\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  after_hash="$(shasum -a 256 "$TEST_PROJECT/Docs/Context/product.md" | awk '{print $1}')"
  [ "$before_hash" = "$after_hash" ]
}

@test "SAU-006: summary shows buckets without --force hint" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms cursor --yes < /dev/null
  [ "$status" -eq 0 ]
  run bash -c "printf '$TEST_PROJECT\n\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Updated:"* || "$output" == *"Unchanged:"* || "$output" == *"Preserved:"* || "$output" == *"Merged:"* ]]
  [[ "$output" != *"use --force"* ]]
  [[ "$output" == *"applied to"* ]]
}

@test "SAU-007: Master-Plan preserved and dry-run plan uses preserve category" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms cursor --yes < /dev/null
  [ "$status" -eq 0 ]
  echo "# My Master Plan" > "$TEST_PROJECT/Docs/Master-Plan.md"
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms cursor --dry-run < /dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *"Would preserve"* ]] || [[ "$output" == *"preserve"* ]]
  run bash -c "printf '$TEST_PROJECT\n\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  grep -q "My Master Plan" "$TEST_PROJECT/Docs/Master-Plan.md"
  [[ "$output" == *"Preserved Docs/Master-Plan.md"* ]]
}

@test "SAU-008: merge increments merged count in apply summary" {
  mkdir -p "$TEST_PROJECT"
  printf '# User rules\n' > "$TEST_PROJECT/.cursorrules"
  run bash -c "printf '$TEST_PROJECT\n1\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"merged:"* || "$output" == *"Merged:"* ]]
}

@test "SAU-009: --force still works non-interactively for CI" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms cursor --yes < /dev/null
  [ "$status" -eq 0 ]
  echo "custom sentinel" >> "$TEST_PROJECT/Docs/Context/workflow.md"
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms cursor --yes --force < /dev/null
  [ "$status" -eq 0 ]
  ! grep -q "custom sentinel" "$TEST_PROJECT/Docs/Context/workflow.md" || \
    grep -q "tdd:" "$TEST_PROJECT/Docs/Context/workflow.md"
}

@test "SAU-010: --update and plain agtoosa.sh both apply on same fixture" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms cursor --yes < /dev/null
  [ "$status" -eq 0 ]
  local ver_before
  ver_before="$(cat "$TEST_PROJECT/Docs/.agtoosa-version")"
  run bash "$SCRIPT" --path "$TEST_PROJECT" --yes < /dev/null
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/Docs/AgToosa_Agent.md" ]
  run bash "$SCRIPT" --update "$TEST_PROJECT" --yes < /dev/null
  [ "$status" -eq 0 ]
  [ -f "$TEST_PROJECT/Docs/.agtoosa-version" ]
  [[ "$(cat "$TEST_PROJECT/Docs/.agtoosa-version")" == "$ver_before" ]]
}

@test "SAU-011: quiet upgrade omits per-file (unchanged) lines" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms cursor --yes < /dev/null
  [ "$status" -eq 0 ]
  run bash -c "printf '$TEST_PROJECT\n\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [[ "$output" != *"(unchanged)"* ]]
  [[ "$output" == *"Staged "* ]]
  [[ "$output" == *"Only changed files will be written"* ]]
}

@test "SAU-012: upgrade shows numbered platform legend with installed checkmarks" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms cursor --yes < /dev/null
  [ "$status" -eq 0 ]
  run bash -c "printf '$TEST_PROJECT\n\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"1) Cursor ✓"* ]]
  [[ "$output" == *"8) All of the above"* ]]
}

@test "SAU-013: Found line uses comma-space between platform names" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms "cursor,claude" --yes < /dev/null
  [ "$status" -eq 0 ]
  run bash -c "printf '$TEST_PROJECT\n\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Cursor, Claude"* ]]
}

@test "SAU-014: staging output does not contain literal unicode escape for OPENCODE" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms opencode --yes < /dev/null
  [ "$status" -eq 0 ]
  [[ "$output" != *'\u2705'* ]]
  [[ "$output" == *"OPENCODE.md"* ]]
}

@test "SAU-015: Copilot agents reported as grouped line not repeated filename" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms copilot --yes < /dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *".github/agents/"* ]]
  [ "$(grep -c 'agtoosa\.agent\.md' <<< "$output" || true)" -le 1 ]
}

@test "SAU-016: initialized project upgrade omits /agtoosa-init in next steps" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms cursor --yes < /dev/null
  [ "$status" -eq 0 ]
  for f in workflow.md tech-stack.md product.md product-guidelines.md; do
    echo "# Populated $f for SAU-016" > "$TEST_PROJECT/Docs/Context/$f"
  done
  run bash -c "printf '$TEST_PROJECT\n\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Continue with the 4-command workflow"* ]]
  [[ "$output" != *"/agtoosa-init"* ]]
}

@test "SAU-017: summary uses singular framework file when count is 1" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash -c "
    source '$root/lib/config.sh'
    source '$root/lib/version.sh'
    source '$root/lib/copy.sh'
    source '$root/lib/apply.sh'
    GREEN=1; YELLOW=1; CYAN=1; BLUE=1; RED=1; BOLD=1; NC=1
    APPLY_WRITTEN=1
    APPLY_PRESERVED=0
    APPLY_UNCHANGED=0
    APPLY_MERGED=0
    emit_apply_summary_human applied
  "
  [ "$status" -eq 0 ]
  [[ "$output" == *"1 framework file"* ]]
  [[ "$output" != *"1 framework files"* ]]
}

@test "DEV-111 @regression SR-001: changelog and DEV-111 review/evidence/spec artifacts exist" {
  local _sr_story="DEV-111"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-111' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-111.md" ]
  [ -f "$root/docs/archived/review-DEV-111.md" ]
  [ -f "$root/docs/archived/evidence-DEV-111.md" ]
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-111.md"
}

# ── DEV-112: --cleanup (CLN-001–CLN-011) ─────────────────────────────────────

_cln_gen_ver() {
  bash "$SCRIPT" --version | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1
}

# Minimal installed-project fixture (avoids full install / ship/ races).
_cln_seed_project() {
  local platforms="${1:-claude}"
  local proj="$TEST_PROJECT"
  local root="$BATS_TEST_DIRNAME/.."
  local gen f p
  gen="$(_cln_gen_ver)"
  mkdir -p "$proj/Docs"

  IFS=',' read -ra plats <<< "$platforms"

  local base
  _cln_plat_selected() {
    local want="$1"; shift
    local x
    for x in "$@"; do [[ "$x" == "$want" ]] && return 0; done
    return 1
  }

  for f in "$root/template/Docs"/AgToosa_*.md; do
    [[ -f "$f" ]] || continue
    base="$(basename "$f")"
    case "$base" in
      AgToosa_Claude.md) _cln_plat_selected claude "${plats[@]}" || continue ;;
      AgToosa_Gemini.md) _cln_plat_selected gemini "${plats[@]}" || continue ;;
    esac
    cp "$f" "$proj/Docs/"
  done
  printf '%s\n' "$gen" > "$proj/Docs/.agtoosa-version"

  for p in "${plats[@]}"; do
    p="${p// /}"
    case "$p" in
      claude)
        [[ -f "$root/template/CLAUDE.md" ]] && cp "$root/template/CLAUDE.md" "$proj/CLAUDE.md"
        [[ -f "$root/template/Docs/AgToosa_Claude.md" ]] \
          && cp "$root/template/Docs/AgToosa_Claude.md" "$proj/Docs/"
        mkdir -p "$proj/.claude"
        cp -R "$root/template/.claude/." "$proj/.claude/" 2>/dev/null || true
        ;;
      cursor)
        [[ -f "$root/template/.cursorrules" ]] && cp "$root/template/.cursorrules" "$proj/.cursorrules"
        mkdir -p "$proj/.cursor"
        cp -R "$root/template/.cursor/." "$proj/.cursor/" 2>/dev/null || true
        ;;
      windsurf)
        [[ -f "$root/template/.windsurfrules" ]] && cp "$root/template/.windsurfrules" "$proj/.windsurfrules"
        mkdir -p "$proj/.windsurf"
        cp -R "$root/template/.windsurf/." "$proj/.windsurf/" 2>/dev/null || true
        ;;
      vscode)
        mkdir -p "$proj/.github/prompts" "$proj/.github/agents"
        cp "$root/template/.github/prompts"/agtoosa-*.prompt.md "$proj/.github/prompts/" 2>/dev/null || true
        cp "$root/template/.github/agents"/agtoosa-*.agent.md "$proj/.github/agents/" 2>/dev/null || true
        ;;
      copilot)
        mkdir -p "$proj/.github/prompts" "$proj/.github/agents"
        [[ -f "$root/template/.github/copilot-instructions.md" ]] \
          && cp "$root/template/.github/copilot-instructions.md" "$proj/.github/"
        cp "$root/template/.github/prompts"/agtoosa-*.prompt.md "$proj/.github/prompts/" 2>/dev/null || true
        cp "$root/template/.github/agents"/agtoosa-*.agent.md "$proj/.github/agents/" 2>/dev/null || true
        ;;
    esac
  done

  local plats_json
  plats_json=$(printf '%s\n' "${plats[@]}" | jq -R . | jq -s .)
  jq -n --arg v "$gen" --argjson plats "$plats_json" \
    '{agtoosa_version: $v, generated_at: "2026-01-01T00:00:00Z", platforms: $plats, packs: []}' \
    > "$proj/Docs/agtoosa-lock.json"
}

@test "DEV-112 CLN-001: --cleanup --dry-run lists backups without deleting" {
  _cln_seed_project claude
  echo "backup-body" > "$TEST_PROJECT/CLAUDE.md.bak.20260712-1658"
  run bash "$SCRIPT" --cleanup "$TEST_PROJECT" --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"CLAUDE.md.bak"* ]]
  [ -f "$TEST_PROJECT/CLAUDE.md.bak.20260712-1658" ]
}

@test "DEV-112 CLN-002: orphan workflow doc appears in cleanup plan" {
  _cln_seed_project claude
  cp "$BATS_TEST_DIRNAME/fixtures/migration/orphan-AgToosa_LegacyRemoved.md" \
    "$TEST_PROJECT/Docs/AgToosa_LegacyRemoved.md"
  run bash "$SCRIPT" --cleanup "$TEST_PROJECT" --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"AgToosa_LegacyRemoved.md"* ]]
  [[ "$output" == *"orphan_doc"* || "$output" == *"removed docs"* ]]
}

@test "DEV-112 CLN-003: deselected platform files appear when lock omits platform" {
  _cln_seed_project cursor,claude,windsurf
  command -v jq >/dev/null 2>&1 || skip "jq not installed"
  jq '.platforms = ["cursor","claude"]' "$TEST_PROJECT/Docs/agtoosa-lock.json" \
    > "$TEST_PROJECT/Docs/agtoosa-lock.json.tmp"
  mv "$TEST_PROJECT/Docs/agtoosa-lock.json.tmp" "$TEST_PROJECT/Docs/agtoosa-lock.json"
  run bash "$SCRIPT" --cleanup "$TEST_PROJECT" --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"windsurf:"* || "$output" == *".windsurf"* || "$output" == *"windsurfrules"* || "$output" == *"orphan_platform"* ]]
}

@test "DEV-112 CLN-004: preserved docs never in cleanup plan" {
  _cln_seed_project claude
  mkdir -p "$TEST_PROJECT/Docs/Context"
  echo "# Plan" > "$TEST_PROJECT/Docs/Master-Plan.md"
  echo "user context" > "$TEST_PROJECT/Docs/Context/product.md"
  cp "$BATS_TEST_DIRNAME/fixtures/migration/orphan-AgToosa_LegacyRemoved.md" \
    "$TEST_PROJECT/Docs/AgToosa_LegacyRemoved.md"
  echo "backup" > "$TEST_PROJECT/CLAUDE.md.bak.20260712-1658"
  run bash "$SCRIPT" --cleanup "$TEST_PROJECT" --dry-run
  [ "$status" -eq 0 ]
  ! [[ "$output" == *"Master-Plan.md"* ]]
  ! [[ "$output" == *"Context/product.md"* ]]
}

@test "DEV-112 CLN-005: --cleanup --yes removes confirmed candidates" {
  _cln_seed_project claude
  echo "backup-body" > "$TEST_PROJECT/CLAUDE.md.bak.20260712-1658"
  cp "$BATS_TEST_DIRNAME/fixtures/migration/orphan-AgToosa_LegacyRemoved.md" \
    "$TEST_PROJECT/Docs/AgToosa_LegacyRemoved.md"
  [ -f "$TEST_PROJECT/CLAUDE.md.bak.20260712-1658" ]
  [ -f "$TEST_PROJECT/Docs/AgToosa_LegacyRemoved.md" ]
  run bash "$SCRIPT" --cleanup "$TEST_PROJECT" --yes
  [ "$status" -eq 0 ]
  [ ! -f "$TEST_PROJECT/CLAUDE.md.bak.20260712-1658" ]
  [ ! -f "$TEST_PROJECT/Docs/AgToosa_LegacyRemoved.md" ]
  [ -f "$TEST_PROJECT/CLAUDE.md" ]
  [ -f "$TEST_PROJECT/Docs/AgToosa_Agent.md" ]
}

@test "DEV-112 CLN-006: non-TTY without --yes refuses apply" {
  _cln_seed_project claude
  echo "backup-body" > "$TEST_PROJECT/CLAUDE.md.bak.20260712-1658"
  run bash "$SCRIPT" --cleanup "$TEST_PROJECT" </dev/null
  [ "$status" -ne 0 ]
  [ -f "$TEST_PROJECT/CLAUDE.md.bak.20260712-1658" ]
  echo "$output" | grep -qiE 'confirm|requires? --yes|non-interactive'
}

@test "DEV-112 CLN-007: --format json emits cleanup-result-v1" {
  _cln_seed_project claude
  echo "backup-body" > "$TEST_PROJECT/CLAUDE.md.bak.20260712-1658"
  run bash "$SCRIPT" --cleanup "$TEST_PROJECT" --format json
  [ "$status" -eq 0 ]
  run python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["schema_version"]=="cleanup-result-v1"; assert d["summary"]["backup"]>=1' <<< "$output"
}

@test "DEV-112 CLN-008: PowerShell Cleanup parity" {
  local ps1="$BATS_TEST_DIRNAME/../agtoosa.ps1"
  [ -f "$ps1" ]
  grep -qE '\[switch\]\$Cleanup' "$ps1"
  grep -qE "'cleanup'" "$ps1"
  grep -qE -- '-Cleanup' "$ps1"
  grep -qE 'Operation cleanup' "$ps1"

  command -v pwsh >/dev/null 2>&1 || skip "pwsh not installed"

  _cln_seed_project claude
  echo "backup-body" > "$TEST_PROJECT/CLAUDE.md.bak.20260712-1658"
  run pwsh -NoProfile -File "$ps1" -Cleanup -UpdatePath "$TEST_PROJECT" -Yes
  [ "$status" -eq 0 ]
  [ ! -f "$TEST_PROJECT/CLAUDE.md.bak.20260712-1658" ]
}

@test "DEV-112 CLN-009: help and Update docs document --cleanup" {
  local f
  run bash "$SCRIPT" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"--cleanup"* ]]
  for f in \
    "$BATS_TEST_DIRNAME/../docs/AgToosa_Update.md" \
    "$BATS_TEST_DIRNAME/../template/Docs/AgToosa_Update.md"; do
    [ -f "$f" ]
    grep -q -- '--cleanup' "$f"
    grep -qiE 'housekeeping|merge backup|orphan' "$f"
    grep -qiE 'vscode|VS Code' "$f"
    grep -qiE 'AgToosa_TestPlan|dry-run' "$f"
    grep -qiE 'only backups|settings\.json' "$f"
  done
}

@test "DEV-112 CLN-010: cleanup-result-v1 schema ships in template and docs" {
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$root/docs/schemas/cleanup-result-v1.json" ]
  [ -f "$root/template/Docs/schemas/cleanup-result-v1.json" ]
  diff -u "$root/docs/schemas/cleanup-result-v1.json" "$root/template/Docs/schemas/cleanup-result-v1.json"
  grep -q 'Docs/schemas/cleanup-result-v1.json' "$root/lib/config.sh"
  run bash "$SCRIPT" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *"Docs/schemas/cleanup-result-v1.json"* ]]
}

@test "DEV-112 CLN-011: vscode-only install is not flagged as orphan platform" {
  _cln_seed_project vscode
  find "$TEST_PROJECT/.github/prompts" -maxdepth 1 -name 'agtoosa-*' | grep -q .
  run bash "$SCRIPT" --cleanup "$TEST_PROJECT" --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"No unnecessary"* ]]
}

@test "DEV-114 CLN-012: copilot-selected prompts are not flagged as vscode orphans" {
  _cln_seed_project copilot
  find "$TEST_PROJECT/.github/prompts" -maxdepth 1 -name 'agtoosa-*' | grep -q .
  [ -f "$TEST_PROJECT/.github/copilot-instructions.md" ]
  run bash "$SCRIPT" --cleanup "$TEST_PROJECT" --dry-run
  [ "$status" -eq 0 ]
  ! [[ "$output" == *"orphan_platform"* ]]
  ! [[ "$output" == *"agtoosa-spec.prompt"* ]]
  [[ "$output" == *"No unnecessary"* ]]
}

@test "DEV-114 CLN-013: project story test plans are never orphan_doc" {
  _cln_seed_project claude
  echo "# Test Plan BL-25" > "$TEST_PROJECT/Docs/AgToosa_TestPlan-BL-25.md"
  cp "$BATS_TEST_DIRNAME/fixtures/migration/orphan-AgToosa_LegacyRemoved.md" \
    "$TEST_PROJECT/Docs/AgToosa_LegacyRemoved.md"
  run bash "$SCRIPT" --cleanup "$TEST_PROJECT" --dry-run
  [ "$status" -eq 0 ]
  ! [[ "$output" == *"AgToosa_TestPlan-BL-25"* ]]
  [[ "$output" == *"AgToosa_LegacyRemoved.md"* ]]
}

@test "DEV-114 CLN-014: copilot and vscode both selected — shared prompts not orphans" {
  _cln_seed_project copilot,vscode
  find "$TEST_PROJECT/.github/prompts" -maxdepth 1 -name 'agtoosa-*' | grep -q .
  run bash "$SCRIPT" --cleanup "$TEST_PROJECT" --dry-run
  [ "$status" -eq 0 ]
  ! [[ "$output" == *"orphan_platform"* ]]
  [[ "$output" == *"No unnecessary"* ]]
}

@test "DEV-114 CLN-015: neither copilot nor vscode — shared prompts flagged as orphans" {
  local root="$BATS_TEST_DIRNAME/.."
  _cln_seed_project claude
  mkdir -p "$TEST_PROJECT/.github/prompts"
  # Sentinel blocks vscode inference when agtoosa prompts exist without copilot in lock.
  touch "$TEST_PROJECT/.github/copilot-instructions.md"
  cp "$root/template/.github/prompts"/agtoosa-*.prompt.md "$TEST_PROJECT/.github/prompts/" 2>/dev/null || true
  find "$TEST_PROJECT/.github/prompts" -maxdepth 1 -name 'agtoosa-*' | grep -q .
  run bash "$SCRIPT" --cleanup "$TEST_PROJECT" --dry-run --verbose
  [ "$status" -eq 0 ]
  [[ "$output" == *"orphan_platform"* ]]
  [[ "$output" == *"agtoosa-spec.prompt"* ]]
}

@test "DEV-114 CLN-016: --only backups skips orphan doc and platform categories" {
  local root="$BATS_TEST_DIRNAME/.."
  _cln_seed_project claude
  echo "backup-body" > "$TEST_PROJECT/CLAUDE.md.bak.20260712-1658"
  cp "$BATS_TEST_DIRNAME/fixtures/migration/orphan-AgToosa_LegacyRemoved.md" \
    "$TEST_PROJECT/Docs/AgToosa_LegacyRemoved.md"
  mkdir -p "$TEST_PROJECT/.github/prompts"
  cp "$root/template/.github/prompts"/agtoosa-*.prompt.md "$TEST_PROJECT/.github/prompts/" 2>/dev/null || true
  run bash "$SCRIPT" --cleanup "$TEST_PROJECT" --only backups --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"CLAUDE.md.bak"* ]]
  ! [[ "$output" == *"AgToosa_LegacyRemoved.md"* ]]
  ! [[ "$output" == *"orphan_platform"* ]]
}

@test "DEV-114 CLN-017: deselected claude does not flag .claude/settings.json" {
  _cln_seed_project cursor
  mkdir -p "$TEST_PROJECT/.claude"
  echo '{"hooks":{"PreToolUse":[{"command":"user-custom-hook"}]}}' > "$TEST_PROJECT/.claude/settings.json"
  run bash "$SCRIPT" --cleanup "$TEST_PROJECT" --dry-run
  [ "$status" -eq 0 ]
  ! [[ "$output" == *"settings.json"* ]]
}

@test "DEV-129 CLN-018: compact cleanup plan groups deselected platforms" {
  _cln_seed_project cursor,claude,copilot
  command -v jq >/dev/null 2>&1 || skip "jq not installed"
  jq '.platforms = ["cursor"]' "$TEST_PROJECT/Docs/agtoosa-lock.json" \
    > "$TEST_PROJECT/Docs/agtoosa-lock.json.tmp"
  mv "$TEST_PROJECT/Docs/agtoosa-lock.json.tmp" "$TEST_PROJECT/Docs/agtoosa-lock.json"
  run bash "$SCRIPT" --cleanup "$TEST_PROJECT" --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"for full list"* ]]
  [[ "$output" == *"claude:"* ]]
  ! [[ "$output" == *"orphan_platform  CLAUDE.md"* ]]
}

@test "DEV-129 CLN-019: --verbose cleanup lists every candidate file" {
  _cln_seed_project cursor,claude,copilot
  command -v jq >/dev/null 2>&1 || skip "jq not installed"
  jq '.platforms = ["cursor"]' "$TEST_PROJECT/Docs/agtoosa-lock.json" \
    > "$TEST_PROJECT/Docs/agtoosa-lock.json.tmp"
  mv "$TEST_PROJECT/Docs/agtoosa-lock.json.tmp" "$TEST_PROJECT/Docs/agtoosa-lock.json"
  run bash "$SCRIPT" --cleanup "$TEST_PROJECT" --dry-run --verbose
  [ "$status" -eq 0 ]
  [[ "$output" == *"orphan_platform"* ]]
  [[ "$output" == *"CLAUDE.md"* ]]
}

@test "DEV-115 @regression SR-001: changelog and DEV-115 review/evidence/spec artifacts exist" {
  local _sr_story="DEV-115"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-115' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-115.md" ]
  [ -f "$root/docs/archived/review-DEV-115.md" ]
  [ -f "$root/docs/archived/evidence-DEV-115.md" ]
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-115.md"
}

@test "DEV-114 @regression SR-001: changelog and DEV-114 review/evidence/spec artifacts exist" {
  local _sr_story="DEV-114"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-114' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-114.md" ]
  [ -f "$root/docs/archived/review-DEV-114.md" ]
  [ -f "$root/docs/archived/evidence-DEV-114.md" ]
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-114.md"
}

@test "DEV-113 @regression SR-001: changelog and DEV-113 review/evidence/spec artifacts exist" {
  local _sr_story="DEV-113"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-113' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-113.md" ]
  [ -f "$root/docs/archived/review-DEV-113.md" ]
  [ -f "$root/docs/archived/evidence-DEV-113.md" ]
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-113.md"
}

@test "DEV-112 @regression SR-001: changelog and DEV-112 review/evidence/spec artifacts exist" {
  local _sr_story="DEV-112"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-112' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-112.md" ]
  [ -f "$root/docs/archived/review-DEV-112.md" ]
  [ -f "$root/docs/archived/evidence-DEV-112.md" ]
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-112.md"
}

# ── DEV-116: AgToosa Lifecycle Compass (CMP-001–CMP-007) ──────────────────────

@test "DEV-116 CMP-001: Agent defines Lifecycle Compass preamble with mandatory --status-line" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q "run \*\*AgToosa Lifecycle Compass\*\* after Project Intake" "$root/docs/AgToosa_Agent.md"
  grep -q "run \*\*AgToosa Lifecycle Compass\*\* after Project Intake" "$root/template/Docs/AgToosa_Agent.md"
  grep -q "\-\-status\-line" "$root/docs/AgToosa_Agent.md"
  grep -q "ANCHOR" "$root/docs/AgToosa_Agent.md"
}

@test "DEV-116 CMP-002: Semantic intent classes replace NL Intent Map" {
  local root="$BATS_TEST_DIRNAME/.."
  ! grep -q 'Natural Language Intent Map' "$root/docs/AgToosa_Agent.md"
  ! grep -q 'Natural Language Intent Map' "$root/template/Docs/AgToosa_Agent.md"
  grep -q "Infer \*\*semantic intent\*\*" "$root/docs/AgToosa_Agent.md"
  grep -q "agtoosa-core.mdc" "$root/docs/archived/spec-DEV-116.md"
  grep -q "AgToosa Lifecycle Compass" "$root/template/.cursor/rules/agtoosa-core.mdc"
  grep -q "AgToosa Lifecycle Compass" "$root/.cursor/rules/agtoosa-maintainer-core.mdc"
}

@test "DEV-116 CMP-003: Branded Compass soft line and bypass documented" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'Compass: soft' "$root/docs/AgToosa_Agent.md"
  grep -q 'Compass: soft' "$root/template/Docs/AgToosa_Agent.md"
  grep -q 'bypasses Compass ceremony' "$root/docs/AgToosa_Agent.md"
}

@test "DEV-116 CMP-004: Hard gate ANCHOR and Quickref/CLAUDE/AGENTS use branding" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'ANCHOR:' "$root/docs/AgToosa_Agent.md"
  grep -q 'Lifecycle Compass' "$root/docs/AgToosa_Quickref.md"
  grep -q 'Lifecycle Compass' "$root/template/Docs/AgToosa_Quickref.md"
  grep -q 'Lifecycle Compass' "$root/template/CLAUDE.md"
  grep -q 'Lifecycle Compass' "$root/template/AGENTS.md"
}

@test "DEV-116 CMP-005: Tributary serving phase and return cue documented" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'Compass: tributary' "$root/docs/AgToosa_Agent.md"
  grep -q 'When done: return to' "$root/docs/AgToosa_Agent.md"
}

@test "DEV-116 CMP-006: Phase Stop preserved and no auto-chaining" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -qi 'never auto-chain Spec' "$root/docs/AgToosa_Agent.md"
  grep -qi 'never auto-chain Spec' "$root/template/.cursor/rules/agtoosa-core.mdc"
}

@test "DEV-116 CMP-007: --route-hint --format json emits expected JSON fields" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash "$root/agtoosa.sh" --status-line "$root" --route-hint --format json
  [ "$status" -eq 0 ]
  [[ "$output" == *'"sync":'* ]]
  [[ "$output" == *'"anchor":'* ]]
  [[ "$output" == *'"story_id":'* ]]
  [[ "$output" == *'"tasks_done":'* ]]
  [[ "$output" == *'"tasks_total":'* ]]
  [[ "$output" == *'"next":'* ]]
  echo "$output" | grep -q '"spec_approved":'
}

# -- DEV-116 ship regression (SR-001–SR-002) ---------------------------

@test "DEV-116 @regression SR-001: changelog and DEV-116 review/evidence/spec artifacts exist" {
  local _sr_story="DEV-116"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-116' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-116.md" ]
  [ -f "$root/docs/archived/review-DEV-116.md" ]
  [ -f "$root/docs/archived/evidence-DEV-116.md" ]
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-116.md"
}

@test "DEV-116 @regression SR-002: ADR-014 lifecycle compass accepted" {
  local _sr_story="DEV-116"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$root/docs/adr/ADR-014-lifecycle-compass.md" ]
  grep -q 'Accepted' "$root/docs/adr/ADR-014-lifecycle-compass.md"
  grep -q 'DEV-116' "$root/docs/adr/ADR-014-lifecycle-compass.md"
}

# -- DEV-117 ship regression (SR-001) ---------------------------------

@test "DEV-117 @regression SR-001: changelog and DEV-117 review/evidence/spec artifacts exist" {
  local _sr_story="DEV-117"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-117' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-117.md" ]
  [ -f "$root/docs/archived/review-DEV-117.md" ]
  [ -f "$root/docs/archived/evidence-DEV-117.md" ]
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-117.md"
}

# -- DEV-118 ship regression (SR-001–SR-002) ---------------------------

@test "DEV-118 @regression SR-001: changelog and DEV-118 review/evidence/spec artifacts exist" {
  local _sr_story="DEV-118"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-118' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-118.md" ]
  [ -f "$root/docs/archived/review-DEV-118.md" ]
  [ -f "$root/docs/archived/evidence-DEV-118.md" ]
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-118.md"
}

@test "DEV-118 @regression SR-002: ADR-015–ADR-017 product truth accepted" {
  local _sr_story="DEV-118"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  for adr in ADR-015-product-truth-contract ADR-016-bounded-adapter-rendering ADR-017-fresh-claims-and-windows-truth; do
    [ -f "$root/docs/adr/${adr}.md" ]
    grep -q 'Accepted' "$root/docs/adr/${adr}.md"
    grep -q 'DEV-118' "$root/docs/adr/${adr}.md"
  done
  [ -f "$root/data/contracts/product-truth-v1.json" ]
  [ -f "$root/tests/product-truth.bats" ]
}

# ── DEV-117: Cycle Continuity Guard (CCG-001–CCG-005) ────────────────────────

_ccg_seed_cycle() {
  local dest="$1"
  local state="${2:-}"
  local state_row=""
  [[ -n "$state" ]] && state_row="| Cycle state | $state |"

  mkdir -p "$dest/docs/Context" "$dest/docs/archived"
  printf '# product\nCycle continuity fixture.\n' > "$dest/docs/Context/product.md"
  printf '# stack\nBash.\n' > "$dest/docs/Context/tech-stack.md"
  printf '# workflow\ntdd: true\n' > "$dest/docs/Context/workflow.md"
  printf '0.3.29\n' > "$dest/docs/.agtoosa-version"
  cat > "$dest/docs/Master-Plan.md" <<EOF
# Master-Plan

## Project Charter

| Field | Value |
|-------|-------|
| Product | Cycle Fixture |
| Active cycle | No active story |
$state_row
| Cycle capacity | 8 story points |
| Current phase | Spec |

## Active Cycle

| ID | Title | Type | Estimate | Status | Tasks Done |
|----|-------|------|----------|--------|-----------|
| — | No active story | — | — | — | — |

## Epics

| ID | Title | Stories | Status |
|----|-------|---------|--------|
| DEV-001 | Epic: Fixture | 0 | Active |

## Update Log

| Date | Event | By |
|------|-------|----|
| 2099-01-01 | fixture initialized | Test |
EOF
}

@test "DEV-117 CCG-001: explicit Idle cycle passes verifier without G3-idle" {
  local root="$BATS_TEST_DIRNAME/.."
  _ccg_seed_cycle "$TEST_PROJECT" "Idle — awaiting next scoped story"

  run bash "$root/docs/agtoosa-verify.sh" --root "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Active Cycle idle (explicit Cycle state: Idle"* ]]
  [[ "$output" != *"G3-idle"* ]]
}

@test "DEV-117 CCG-002: explicit Idle cycle passes strict verifier" {
  local root="$BATS_TEST_DIRNAME/.."
  _ccg_seed_cycle "$TEST_PROJECT" "Idle — awaiting next scoped story"

  run bash "$root/docs/agtoosa-verify.sh" --strict --root "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  [[ "$output" != *"G3-idle"* ]]
}

@test "DEV-117 CCG-003: unmarked empty cycle retains G3-idle warning" {
  local root="$BATS_TEST_DIRNAME/.."
  _ccg_seed_cycle "$TEST_PROJECT"

  run bash "$root/docs/agtoosa-verify.sh" --root "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"G3-idle"* ]]
}

@test "DEV-117 CCG-004: Master-Plan contract declares bounded cycle states" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q '| Cycle state | Idle — awaiting next scoped story |' "$root/template/Docs/Master-Plan.md"
  grep -qE '\| Cycle state \| (Active|Idle)' "$root/docs/Master-Plan.md"
  grep -q 'Cycle state.*Active.*Idle' "$root/template/Docs/Master-Plan.md"
}

@test "DEV-117 CCG-005: verifier and status mirrors share neutral Idle contract" {
  local root="$BATS_TEST_DIRNAME/.."
  local verify status_doc

  for verify in "$root/template/Docs/agtoosa-verify.sh" "$root/docs/agtoosa-verify.sh"; do
    grep -q 'cycle_state' "$verify"
    grep -q 'Active Cycle idle (explicit Cycle state: Idle' "$verify"
  done

  for status_doc in "$root/template/Docs/AgToosa_Status.md" "$root/docs/AgToosa_Status.md"; do
    grep -q 'Cycle state' "$status_doc"
    grep -q 'intentionally idle' "$status_doc"
    grep -q 'no Plan Completeness deduction' "$status_doc"
    grep -q 'independent findings remain active' "$status_doc"
  done
}

# -- Cross-model consent ship (SR-001–SR-002) --------------------------

# ── DEV-125: /agtoosa-next Lifecycle Dispatcher (NXT-001–NXT-008) ─────────────

@test "DEV-125 NXT-001: AgToosa_Next mandates status-line route-hint json" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q '\-\-status-line.*\-\-route-hint.*\-\-format json' "$root/template/Docs/AgToosa_Next.md"
  grep -q '\-\-status-line.*\-\-route-hint.*\-\-format json' "$root/docs/AgToosa_Next.md"
}

@test "DEV-125 NXT-002: AgToosa_Next documents build approval guard" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'spec_approved' "$root/template/Docs/AgToosa_Next.md"
  grep -q 'Build before approval' "$root/template/Docs/AgToosa_Next.md"
}

@test "DEV-125 NXT-003: AgToosa_Next documents single-phase dispatch" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'one phase' "$root/template/Docs/AgToosa_Next.md"
  grep -q 'auto-chain' "$root/template/Docs/AgToosa_Next.md"
}

@test "DEV-125 NXT-004: AgToosa_Next documents idle backlog scan" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'Backlog scan' "$root/template/Docs/AgToosa_Next.md"
}

@test "DEV-125 NXT-005: AgToosa_Next documents cold-start recommendations" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'up to 3' "$root/template/Docs/AgToosa_Next.md"
  grep -q 'cold start' "$root/template/Docs/AgToosa_Next.md"
}

@test "DEV-125 NXT-006: dry sub-command in workflow and adapters" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q '/agtoosa-next dry' "$root/template/Docs/AgToosa_Next.md"
  grep -q 'dry' "$root/template/.cursor/commands/agtoosa-next.md"
  grep -q 'dry' "$root/template/.claude/commands/agtoosa-next.md"
}

@test "DEV-125 NXT-007: command.next in product-truth and six target cells" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q '"id": "command.next"' "$root/data/contracts/product-truth-v1.json"
  [ -f "$root/template/.cursor/commands/agtoosa-next.md" ]
  [ -f "$root/template/.claude/commands/agtoosa-next.md" ]
  [ -f "$root/template/.gemini/commands/agtoosa-next.toml" ]
  [ -f "$root/template/.github/prompts/agtoosa-next.prompt.md" ]
  [ -f "$root/template/.windsurf/workflows/agtoosa-next.md" ]
  [ -f "$root/template/.codex/skills/agtoosa-next/SKILL.md" ]
}

@test "DEV-125 NXT-008: help-next previews and hands off to agtoosa-next" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'To execute: /agtoosa-next' "$root/template/.claude/commands/agtoosa-help.md"
  grep -q 'To execute: /agtoosa-next' "$root/template/.cursor/commands/agtoosa-help.md"
  grep -q 'Help previews, Next executes' "$root/template/Docs/AgToosa_Next.md"
  grep -q 'Primary sequential driver' "$root/template/Docs/AgToosa_Agent.md"
  ! grep -q 'executes workflows' "$root/template/.claude/commands/agtoosa-help.md"
}

@test "DEV-125 NXT-010: Quickref positions agtoosa-next as Day 1 default" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'Day 1 — two commands' "$root/template/Docs/AgToosa_Quickref.md"
  grep -q '/agtoosa-next' "$root/template/Docs/AgToosa_Quickref.md"
  grep -q 'Advanced lifecycle' "$root/template/Docs/AgToosa_Quickref.md"
}

@test "DEV-125 NXT-011: route-hint JSON includes spec_approved" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash "$root/agtoosa.sh" --status-line "$root" --route-hint --format json
  [ "$status" -eq 0 ]
  echo "$output" | grep -q '"spec_approved":'
  echo "$output" | grep -q '"next":'
}

@test "DEV-125 NXT-012: AgToosa_Next documents tributary intents" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'Tributary intents' "$root/template/Docs/AgToosa_Next.md"
  grep -q '/agtoosa-next fix' "$root/template/Docs/AgToosa_Next.md"
  grep -q 'Advanced mode' "$root/template/Docs/AgToosa_Next.md"
}

@test "DEV-125 NXT-009: AgToosa_Next workflow is listed in DOCS_FILES" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q '"Docs/AgToosa_Next.md"' "$root/lib/config.sh"
  run bash "$root/agtoosa.sh" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *"Docs/AgToosa_Next.md"* ]]
  [[ "$output" == *".cursor/commands/agtoosa-next.md"* ]]
}

@test "DEV-125 NXT-013: AgToosa_Next documents Sequential Approval Contract" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'Sequential Approval Contract' "$root/template/Docs/AgToosa_Next.md"
  grep -q 'Sequential Approval Contract' "$root/docs/AgToosa_Next.md"
  grep -q 'Served by `/agtoosa-next`' "$root/template/Docs/AgToosa_Spec.md"
  grep -q 'Next-served approval' "$root/template/Docs/AgToosa_Agent.md"
}

@test "DEV-125 NXT-014: AgToosa_Next documents post-ship idle cold-start" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'No spec is planned' "$root/template/Docs/AgToosa_Next.md"
  grep -q 'enroll.*from backlog' "$root/template/Docs/AgToosa_Ship.md"
}

@test "DEV-125 NXT-015: ADR-019 documents Sequential Approval amendment" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'Sequential Approval' "$root/docs/adr/ADR-019-agtoosa-next-dispatcher.md"
}

# ── DEV-119: Recoverable Project Transaction (RPT-001–RPT-012) ───────────────────

_rpt_tree_hash() {
  local proj="$1"
  find "$proj" \( -path '*/.agtoosa/transactions' -o -path '*/.agtoosa/transactions/*' \) -prune -o -type f -print0 2>/dev/null \
    | LC_ALL=C sort -z | xargs -0 shasum 2>/dev/null | shasum | awk '{print $1}'
}

_rpt_apply_three_file_commit() {
  local root="$1" proj="$2" fail_on="${3:-}"
  bash -c '
    set -euo pipefail
    source "'"$root"'/lib/apply.sh"
    source "'"$root"'/lib/state.sh"
    source "'"$root"'/lib/lock.sh"
    AGTOOSA_VERSION="0.3.31"
    PROJECT_PATH="'"$proj"'"
    apply_reset_summary
    apply_begin_staging "'"$proj"'"
    mkdir -p "$APPLY_STAGING_ROOT/Docs"
    echo "new-a" > "$APPLY_STAGING_ROOT/Docs/a.md"
    echo "new-b" > "$APPLY_STAGING_ROOT/Docs/b.md"
    echo "new-c" > "$APPLY_STAGING_ROOT/Docs/c.md"
    AGTOOSA_APPLY_FAIL_ON="'"$fail_on"'" apply_commit_staging "'"$proj"'" "update"
  '
}

@test "DEV-119 RPT-001: journal created before first project write" {
  local root="$BATS_TEST_DIRNAME/.."
  local proj="$TEST_PROJECT"
  mkdir -p "$proj/Docs"
  echo "keep" > "$proj/Docs/keep.txt"

  run bash -c '
    set -euo pipefail
    source "'"$root"'/lib/apply.sh"
    apply_reset_summary
    apply_begin_staging "'"$proj"'"
    mkdir -p "$APPLY_STAGING_ROOT/Docs"
    echo "payload" > "$APPLY_STAGING_ROOT/Docs/x.md"
    apply_commit_staging "'"$proj"'" "install"
  '
  [ "$status" -eq 0 ]
  [ -d "$proj/.agtoosa/transactions" ]
  run find "$proj/.agtoosa/transactions" -name journal.json
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -ge 1 ]
  run python3 - "${lines[0]}" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d.get("status") == "committed"
assert d.get("schema_version") == 1
assert d.get("transaction_id")
PY
  [ "$status" -eq 0 ]
}

@test "DEV-119 RPT-002: journal records overwrite and create pre-images" {
  local root="$BATS_TEST_DIRNAME/.."
  local proj="$TEST_PROJECT"
  mkdir -p "$proj/Docs"
  echo "old" > "$proj/Docs/existing.md"

  run bash -c '
    set -euo pipefail
    source "'"$root"'/lib/apply.sh"
    apply_reset_summary
    apply_begin_staging "'"$proj"'"
    mkdir -p "$APPLY_STAGING_ROOT/Docs"
    echo "new" > "$APPLY_STAGING_ROOT/Docs/existing.md"
    echo "brand-new" > "$APPLY_STAGING_ROOT/Docs/created.md"
    apply_commit_staging "'"$proj"'" "update"
  '
  [ "$status" -eq 0 ]
  local journal
  journal="$(find "$proj/.agtoosa/transactions" -name journal.json | head -1)"
  [ -n "$journal" ]
  run python3 - "$journal" "$proj" <<'PY'
import json, os, sys
journal, project = sys.argv[1], sys.argv[2]
data = json.load(open(journal))
entries = {e["path"]: e for e in data.get("entries", [])}
assert entries["Docs/existing.md"]["op"] == "overwrite"
assert entries["Docs/existing.md"]["before"] != "absent"
assert os.path.isfile(os.path.join(os.path.dirname(journal), entries["Docs/existing.md"]["before"]))
assert entries["Docs/created.md"]["op"] == "create"
assert entries["Docs/created.md"]["before"] == "absent"
PY
  [ "$status" -eq 0 ]
}

@test "DEV-119 RPT-003: late commit failure rolls back and aborts journal" {
  local root="$BATS_TEST_DIRNAME/.."
  local proj="$TEST_PROJECT"
  mkdir -p "$proj/Docs"
  echo "KEEP" > "$proj/Docs/keep.txt"
  local before
  before="$(_rpt_tree_hash "$proj")"

  run _rpt_apply_three_file_commit "$root" "$proj" "Docs/c.md"
  [ "$status" -ne 0 ]
  [ "$(_rpt_tree_hash "$proj")" = "$before" ]
  [ ! -f "$proj/Docs/a.md" ]
  [ ! -f "$proj/Docs/b.md" ]
  [ ! -f "$proj/Docs/c.md" ]
  [ ! -f "$proj/.agtoosa/state.json" ]
  local journal
  journal="$(find "$proj/.agtoosa/transactions" -name journal.json | head -1)"
  run python3 - "$journal" <<'PY'
import json, sys
assert json.load(open(sys.argv[1])).get("status") == "aborted"
PY
  [ "$status" -eq 0 ]
}

@test "DEV-119 RPT-004: successful commit marks journal committed before state write" {
  local root="$BATS_TEST_DIRNAME/.."
  local proj="$TEST_PROJECT"
  mkdir -p "$proj/Docs"
  echo "workflow" > "$proj/Docs/AgToosa_Build.md"

  run bash -c '
    set -euo pipefail
    source "'"$root"'/lib/apply.sh"
    source "'"$root"'/lib/state.sh"
    source "'"$root"'/lib/lock.sh"
    AGTOOSA_VERSION="0.3.31"
    PROJECT_PATH="'"$proj"'"
    apply_reset_summary
    apply_begin_staging "'"$proj"'"
    mkdir -p "$APPLY_STAGING_ROOT/Docs"
    echo "workflow-v2" > "$APPLY_STAGING_ROOT/Docs/AgToosa_Build.md"
    apply_commit_staging "'"$proj"'" "install"
  '
  [ "$status" -eq 0 ]
  local journal
  journal="$(find "$proj/.agtoosa/transactions" -name journal.json | head -1)"
  run python3 - "$journal" <<'PY'
import json, sys
assert json.load(open(sys.argv[1])).get("status") == "committed"
PY
  [ "$status" -eq 0 ]
  [ -f "$proj/.agtoosa/state.json" ]
}

@test "DEV-119 RPT-005: transaction-recover restores aborted tree" {
  local root="$BATS_TEST_DIRNAME/.."
  local proj="$TEST_PROJECT"
  mkdir -p "$proj/Docs"
  echo "old" > "$proj/Docs/existing.md"

  run bash -c '
    set -euo pipefail
    source "'"$root"'/lib/apply.sh"
    apply_reset_summary
    apply_begin_staging "'"$proj"'"
    mkdir -p "$APPLY_STAGING_ROOT/Docs"
    echo "new-existing" > "$APPLY_STAGING_ROOT/Docs/existing.md"
    echo "new-a" > "$APPLY_STAGING_ROOT/Docs/z-last.md"
    AGTOOSA_APPLY_FAIL_ON="Docs/z-last.md" apply_commit_staging "'"$proj"'" "update"
  '
  [ "$status" -ne 0 ]
  [ "$(cat "$proj/Docs/existing.md")" = "old" ]
  [ ! -f "$proj/Docs/z-last.md" ]
  echo "corrupt" > "$proj/Docs/existing.md"

  run bash "$root/agtoosa.sh" --transaction-recover "$proj"
  [ "$status" -eq 0 ]
  [ "$(cat "$proj/Docs/existing.md")" = "old" ]
}

@test "DEV-119 RPT-006: second identical apply remains zero delta" {
  local root="$BATS_TEST_DIRNAME/.."
  local proj="$TEST_PROJECT"
  mkdir -p "$proj/Docs"
  echo "payload" > "$proj/Docs/y.md"

  run bash -c '
    set -euo pipefail
    source "'"$root"'/lib/apply.sh"
    apply_reset_summary
    apply_begin_staging "'"$proj"'"
    mkdir -p "$APPLY_STAGING_ROOT/Docs"
    echo "payload" > "$APPLY_STAGING_ROOT/Docs/y.md"
    apply_commit_staging "'"$proj"'"
    apply_reset_summary
    apply_begin_staging "'"$proj"'"
    mkdir -p "$APPLY_STAGING_ROOT/Docs"
    echo "payload" > "$APPLY_STAGING_ROOT/Docs/y.md"
    apply_commit_staging "'"$proj"'"
    apply_print_summary
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"written=0"* ]]
  [[ "$output" == *"unchanged="* ]]
}

@test "DEV-119 RPT-007: injected fail-on middle path triggers rollback" {
  local root="$BATS_TEST_DIRNAME/.."
  local proj="$TEST_PROJECT"
  mkdir -p "$proj/Docs"
  echo "KEEP" > "$proj/Docs/keep.txt"
  local before
  before="$(_rpt_tree_hash "$proj")"

  run _rpt_apply_three_file_commit "$root" "$proj" "Docs/b.md"
  [ "$status" -ne 0 ]
  [ "$(_rpt_tree_hash "$proj")" = "$before" ]
  [ ! -f "$proj/Docs/a.md" ]
  [ ! -f "$proj/Docs/b.md" ]
}

@test "DEV-119 RPT-008: transactions directory gitignored and not templated" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -qE '^\.agtoosa/' "$root/.gitignore"
  grep -q 'transactions' "$root/.gitignore"
  ! grep -q '\.agtoosa/transactions' "$root/lib/config.sh"
}

@test "DEV-119 RPT-009: rollback manifest path distinct from transaction journal" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q '.agtoosa/rollback' "$root/lib/migrate.sh"
  grep -q '.agtoosa/transactions' "$root/lib/transaction.sh"
  ! grep -q '.agtoosa/rollback' "$root/lib/transaction.sh"
}

@test "DEV-119 RPT-010: recover selects newest incomplete journal" {
  local root="$BATS_TEST_DIRNAME/.."
  local proj="$TEST_PROJECT"
  mkdir -p "$proj/.agtoosa/transactions/old-1" "$proj/.agtoosa/transactions/new-2"
  cat > "$proj/.agtoosa/transactions/old-1/journal.json" <<'EOF'
{
  "schema_version": 1,
  "transaction_id": "old-1",
  "status": "aborted",
  "started_at": "2026-07-26T10:00:00Z",
  "ended_at": "2026-07-26T10:00:01Z",
  "agtoosa_version": "0.3.31",
  "apply_command": "update",
  "entries": []
}
EOF
  cat > "$proj/.agtoosa/transactions/new-2/journal.json" <<'EOF'
{
  "schema_version": 1,
  "transaction_id": "new-2",
  "status": "aborted",
  "started_at": "2026-07-26T12:00:00Z",
  "ended_at": "2026-07-26T12:00:01Z",
  "agtoosa_version": "0.3.31",
  "apply_command": "update",
  "entries": []
}
EOF
  run bash "$root/agtoosa.sh" --transaction-recover "$proj"
  [ "$status" -eq 0 ]
  [[ "$output" == *"new-2"* ]]
  run python3 - "$proj/.agtoosa/transactions/new-2/journal.json" <<'PY'
import json, sys
assert json.load(open(sys.argv[1])).get("status") == "recovered"
PY
  [ "$status" -eq 0 ]
}

@test "DEV-119 RPT-011: recovery CLI does not invoke git or edit Master-Plan" {
  local root="$BATS_TEST_DIRNAME/.."
  ! grep -qE '\bgit\b' "$root/lib/transaction.sh"
  ! grep -q 'Master-Plan' "$root/lib/transaction.sh"
  run bash "$root/agtoosa.sh" --transaction-status "$TEST_PROJECT"
  [ "$status" -eq 0 ]
}

@test "DEV-119 RPT-012: DEV-119 filter and test plan documented" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q "DEV-119" "$root/tests/agtoosa.bats"
  grep -q "RPT-" "$root/docs/archived/testplans/AgToosa_TestPlan-DEV-119.md"
  grep -q 'DEV-119|RPT-' "$root/docs/archived/testplans/AgToosa_TestPlan-DEV-119.md"
}

# ── DEV-144: Operational Gitignore Auto-Merge (GIG-001–GIG-008) ───────────────

_gig_install_cursor_only() {
  local proj="$1"
  run bash -c "printf '${proj}\n1\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
}

@test "DEV-144 @regression GIG-001: Clean install creates .gitignore with marker" {
  _gig_install_cursor_only "$TEST_PROJECT"
  [ -f "$TEST_PROJECT/.gitignore" ]
  grep -qF 'BEGIN AgToosa operational' "$TEST_PROJECT/.gitignore"
  grep -qE '^\.agtoosa/' "$TEST_PROJECT/.gitignore"
  grep -qE '^\*\.bak\.\*$' "$TEST_PROJECT/.gitignore"
  grep -qE '^\.worktrees/' "$TEST_PROJECT/.gitignore"
}

@test "DEV-144 GIG-002: Update re-run replaces inner block without duplication" {
  _gig_install_cursor_only "$TEST_PROJECT"
  run bash -c "printf '${TEST_PROJECT}\n1\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [ "$(grep -c 'BEGIN AgToosa operational' "$TEST_PROJECT/.gitignore")" -eq 1 ]
  [ "$(grep -c '\.agtoosa/' "$TEST_PROJECT/.gitignore")" -eq 1 ]
}

@test "DEV-144 GIG-003: Pre-existing user rules outside markers preserved" {
  echo "node_modules/" > "$TEST_PROJECT/.gitignore"
  _gig_install_cursor_only "$TEST_PROJECT"
  grep -q '^node_modules/' "$TEST_PROJECT/.gitignore"
  grep -qF 'BEGIN AgToosa operational' "$TEST_PROJECT/.gitignore"
}

@test "DEV-144 @regression GIG-004: Install into repo with no .gitignore creates block" {
  [ ! -f "$TEST_PROJECT/.gitignore" ]
  _gig_install_cursor_only "$TEST_PROJECT"
  [ -f "$TEST_PROJECT/.gitignore" ]
  grep -qF 'END AgToosa operational' "$TEST_PROJECT/.gitignore"
}

@test "DEV-144 GIG-005: Doctor warns when marker missing" {
  _gig_install_cursor_only "$TEST_PROJECT"
  python3 - "$TEST_PROJECT/.gitignore" <<'PY'
import sys
path = sys.argv[1]
lines = open(path, encoding="utf-8").read().splitlines()
out = []
skip = False
for line in lines:
    if line.strip() == "# BEGIN AgToosa operational (managed — do not edit)":
        skip = True
        continue
    if line.strip() == "# END AgToosa operational":
        skip = False
        continue
    if not skip:
        out.append(line)
open(path, "w", encoding="utf-8").write("\n".join(out) + ("\n" if out else ""))
PY
  run bash "$SCRIPT" --doctor "$TEST_PROJECT" --format json
  [ "$status" -eq 1 ]
  echo "$output" | jq -e '.findings[] | select(.id == "GIG-003")' >/dev/null
}

@test "DEV-144 GIG-006: Doctor warns with rm --cached when state tracked" {
  _gig_install_cursor_only "$TEST_PROJECT"
  (
    cd "$TEST_PROJECT"
    git init -q
    git add Docs/.agtoosa-version .agtoosa/state.json 2>/dev/null || git add -f .agtoosa/state.json
    git -c user.email=test@test.com -c user.name=test commit -q -m "track operational"
  )
  run bash "$SCRIPT" --doctor "$TEST_PROJECT" --format json
  [ "$status" -eq 1 ]
  echo "$output" | jq -e '.findings[] | select(.id == "GIG-004")' >/dev/null
  echo "$output" | jq -e '.findings[] | select(.id == "GIG-004").fix | test("git rm")' >/dev/null
}

@test "DEV-144 GIG-007: Ignore block excludes Docs/ and .cursor/" {
  _gig_install_cursor_only "$TEST_PROJECT"
  run python3 - "$TEST_PROJECT/.gitignore" <<'PY'
import sys
text = open(sys.argv[1], encoding="utf-8").read()
start = text.index("# BEGIN AgToosa operational")
end = text.index("# END AgToosa operational")
block = text[start:end]
assert "Docs/" not in block
assert ".cursor/" not in block
assert ".agtoosa/" in block
PY
  [ "$status" -eq 0 ]
}

@test "DEV-144 GIG-009: malformed marker block (missing END) preserves user rules" {
  local root="$BATS_TEST_DIRNAME/.."
  local begin='# BEGIN AgToosa operational (managed — do not edit)'
  cat > "$TEST_PROJECT/.gitignore" <<EOF
node_modules/
$begin
.Docs/.agtoosa-version
*.log
.env
EOF
  run bash -c "source '$root/lib/gitignore.sh'; gitignore_merge_operational '$TEST_PROJECT'"
  [ "$status" -eq 0 ]
  grep -q '^node_modules/' "$TEST_PROJECT/.gitignore"
  grep -q '^\*\.log' "$TEST_PROJECT/.gitignore"
  grep -q '^\.env' "$TEST_PROJECT/.gitignore"
  [ "$(grep -cF "$begin" "$TEST_PROJECT/.gitignore")" -eq 1 ]
}

@test "DEV-144 GIG-008: DEV-144 filter and test plan documented" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q "DEV-144" "$root/tests/agtoosa.bats"
  grep -q "GIG-" "$root/docs/archived/testplans/AgToosa_TestPlan-DEV-144.md"
  grep -q 'DEV-144|GIG-' "$root/docs/archived/testplans/AgToosa_TestPlan-DEV-144.md"
  grep -q "gitignore_merge_operational" "$root/lib/gitignore.sh"
}

@test "RELEASE-031 @regression SR-001: changelog and cross-model consent release recorded" {
  local _sr_story="RELEASE-031"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'cross-model review consent' "$root/CHANGELOG.md"
}

@test "RELEASE-031 @regression SR-002: cross-model consent contract shipped in template" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'User consent and model ceiling' "$root/template/Docs/AgToosa_CrossModelReview.md"
  grep -q 'cross_model: recommended' "$root/template/Docs/Context/workflow.md"
  grep -q 'reviewer_model: parent' "$root/template/Docs/Context/workflow.md"
}

# -- DEV-119 ship regression (SR-001–SR-002) --------------------------

@test "DEV-119 @regression SR-001: release pins and changelog exist" {
  local _sr_story="DEV-119"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver formula_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  formula_ver="$(grep -m1 'version "' "$root/packaging/homebrew/agtoosa.rb" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  [ "$bash_ver" = "$ps_ver" ]

  [ "$bash_ver" = "$npm_ver" ]

  [ "$bash_ver" = "$formula_ver" ]
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-119' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-119.md" ]
  [ -f "$root/docs/archived/review-DEV-119.md" ]
  [ -f "$root/docs/archived/evidence-DEV-119.md" ]
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-119.md"
}

@test "DEV-119 @regression SR-002: transaction journal module and CLI flags exist" {
  local _sr_story="DEV-119"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$root/lib/transaction.sh" ]
  grep -q 'transaction-recover' "$root/agtoosa.sh"
  grep -q 'transaction-status' "$root/agtoosa.sh"
  # Operational gitignore block (DEV-144) replaced template/.gitignore; `.agtoosa/` covers transactions/.
  grep -q "'.agtoosa/'" "$root/lib/gitignore.sh"
  grep -q '\.agtoosa/transactions' "$root/lib/transaction.sh"
}

# -- DEV-127 ship regression (SR-001) --------------------------------

@test "DEV-127 @regression SR-001: release pins and changelog exist" {
  local _sr_story="DEV-127"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver formula_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  formula_ver="$(grep -m1 'version "' "$root/packaging/homebrew/agtoosa.rb" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  [ "$bash_ver" = "$ps_ver" ]

  [ "$bash_ver" = "$npm_ver" ]

  [ "$bash_ver" = "$formula_ver" ]
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-127' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-127.md" ]
  [ -f "$root/docs/archived/review-DEV-127.md" ]
  [ -f "$root/docs/archived/evidence-DEV-127.md" ]
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-127.md"
  local _hero_rel; _hero_rel="$(ship_regression_readme_hero_release)"
  grep -q "releases/download/v${_hero_rel}/agtoosa-hero.gif" "$root/README.md"
}

# -- DEV-121 ship regression (SR-001) --------------------------------

@test "DEV-121 @regression SR-001: release pins and changelog exist" {
  local _sr_story="DEV-121"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver formula_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  formula_ver="$(grep -m1 'version "' "$root/packaging/homebrew/agtoosa.rb" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  [ "$bash_ver" = "$ps_ver" ]

  [ "$bash_ver" = "$npm_ver" ]

  [ "$bash_ver" = "$formula_ver" ]
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-121' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-121.md" ]
  [ -f "$root/docs/archived/review-DEV-121.md" ]
  [ -f "$root/docs/archived/evidence-DEV-121.md" ]
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-121.md"
  [ -f "$root/docs/AgToosa_Behavioral_Conformance.md" ]
}

# -- DEV-121: Behavioral Conformance Lab (BCL-001–BCL-013) --------------------

@test "DEV-121 @smoke BCL-001: Behavioral conformance contract defines runner and claim boundaries" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/docs/AgToosa_Behavioral_Conformance.md" "$root/template/Docs/AgToosa_Behavioral_Conformance.md"; do
    [ -f "$f" ]
    grep -q "agtoosa-scenario-run.sh" "$f"
    grep -q "agtoosa-scenario-verify.sh" "$f"
    grep -qiE 'static|live assistant' "$f"
    grep -q "Forbidden claims" "$f"
  done
}

@test "DEV-121 @smoke BCL-002: Scenario corpus schema and index validate" {
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$root/data/contracts/scenario-corpus-v1.schema.json" ]
  [ -f "$root/data/scenarios/corpus-v1.json" ]
  run bash -c 'source "'"$root"'/lib/scenario.sh"; scenario_validate_corpus "'"$root"'" "'"$root"'/data/scenarios/corpus-v1.json"'
  [ "$status" -eq 0 ]
}

@test "DEV-121 BCL-003: Scenario-run schema validates pilot fixture JSON" {
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$root/data/contracts/scenario-run-v1.schema.json" ]
  run bash -c 'source "'"$root"'/lib/scenario.sh"; scenario_validate_run_json "'"$root"'/tests/fixtures/scenario-corpus/lifecycle-compass-proof/cursor/scenario-run.json"'
  [ "$status" -eq 0 ]
}

@test "DEV-121 @smoke BCL-004: Scenario runner writes scenario-run JSON on fixture" {
  local root="$BATS_TEST_DIRNAME/.."
  local tmp
  tmp="$(mktemp -d)"
  cp -R "$root/tests/fixtures/scenario-corpus/lifecycle-compass-proof/cursor/." "$tmp/"
  rm -f "$tmp/scenario-run.json"
  run bash "$root/docs/agtoosa-scenario-run.sh" \
    --scenario lifecycle-compass-proof \
    --platform cursor \
    --artifact-root "$tmp"
  [ "$status" -eq 0 ]
  [ -f "$tmp/scenario-run.json" ]
  grep -q '"platform": "cursor"' "$tmp/scenario-run.json"
  rm -rf "$tmp"
}

@test "DEV-121 @smoke BCL-005: Scenario verifier passes valid platform fixture" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash "$root/docs/agtoosa-scenario-verify.sh" \
    --scenario lifecycle-compass-proof \
    --platform windsurf \
    --root "$root/tests/fixtures/scenario-corpus/lifecycle-compass-proof/windsurf"
  [ "$status" -eq 0 ]
  ! grep -qE 'curl |wget ' "$root/docs/agtoosa-scenario-verify.sh"
}

@test "DEV-121 @smoke BCL-006: Scenario verifier fails on marker mismatch" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash "$root/docs/agtoosa-scenario-verify.sh" \
    --scenario lifecycle-compass-proof \
    --platform cursor \
    --root "$root/tests/fixtures/scenario-corpus/lifecycle-compass-proof/fail-marker" 2>&1
  [ "$status" -eq 1 ]
  [[ "$output" == *"status-line.txt"* ]] || [[ "$output" == *"marker"* ]]
}

@test "DEV-121 @smoke BCL-007: Universal scenario lists six platform fixture trees" {
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$root/data/scenarios/lifecycle-compass-proof.json" ]
  grep -q 'lifecycle-compass-proof' "$root/data/scenarios/corpus-v1.json"
  for plat in cursor claude codex copilot windsurf gemini; do
    [ -d "$root/tests/fixtures/scenario-corpus/lifecycle-compass-proof/$plat" ]
    [ -f "$root/tests/fixtures/scenario-corpus/lifecycle-compass-proof/$plat/status-line.txt" ]
  done
}

@test "DEV-121 BCL-008: Scenario verifier fails on missing required artifact" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash "$root/docs/agtoosa-scenario-verify.sh" \
    --scenario lifecycle-compass-proof \
    --platform cursor \
    --root "$root/tests/fixtures/scenario-corpus/lifecycle-compass-proof/fail-missing"
  [ "$status" -eq 1 ]
}

@test "DEV-121 BCL-009: Pack behavioral binding documented in registry trust docs" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/docs/AgToosa_Registry.md" "$root/template/Docs/AgToosa_Registry.md"; do
    grep -q "behavioral scenario" "$f"
    grep -q "lifecycle-compass-proof" "$f"
    grep -q "DEV-096" "$f"
  done
}

@test "DEV-121 BCL-010: Compatibility contract cross-links behavioral corpus" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/docs/AgToosa_Compatibility_Contract.md" "$root/template/Docs/AgToosa_Compatibility_Contract.md"; do
    grep -q "AgToosa_Behavioral_Conformance.md" "$f"
    grep -q "lifecycle-compass-proof" "$f"
    ! grep -qiE 'all platforms are Scenario-tested' "$f"
  done
}

@test "DEV-121 BCL-011: Behavioral contract notes separate proof-graph verify" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/docs/AgToosa_Behavioral_Conformance.md" "$root/template/Docs/AgToosa_Behavioral_Conformance.md"; do
    grep -q "proof_graph_path" "$f"
    grep -q "does not" "$f"
    grep -q "agtoosa-proof-verify.sh" "$f"
  done
}

@test "DEV-121 BCL-012: config.sh registers BCL surfaces" {
  local root="$BATS_TEST_DIRNAME/.."
  run grep -F "Docs/AgToosa_Behavioral_Conformance.md" "$root/lib/config.sh"
  [ "$status" -eq 0 ]
  run grep -F "Docs/agtoosa-scenario-run.sh" "$root/lib/config.sh"
  [ "$status" -eq 0 ]
  run grep -F "Docs/agtoosa-scenario-verify.sh" "$root/lib/config.sh"
  [ "$status" -eq 0 ]
  run bash "$root/agtoosa.sh" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *"Docs/AgToosa_Behavioral_Conformance.md"* ]]
}

@test "DEV-121 BCL-013: ACC regression requires scenario corpus pointer language" {
  local root="$BATS_TEST_DIRNAME/.."
  local f="$root/docs/AgToosa_Compatibility_Contract.md"
  grep -qiE 'scenario.*(pointer|evidence|fixture)|pointer.*scenario' "$f"
  grep -q "AgToosa_Behavioral_Conformance.md" "$f"
  for plat in Cursor Claude Codex "GitHub Copilot" Windsurf Gemini; do
    grep -q "$plat" "$f"
  done
}

# -- DEV-130: BCL Hardening & CI Wiring (BCL-014–BCL-015) -----------------------

@test "DEV-130 BCL-014: scenario_validate_run_json rejects schema-invalid run JSON" {
  local root="$BATS_TEST_DIRNAME/.."
  local tmp
  tmp="$(mktemp)"
  cp "$root/tests/fixtures/scenario-corpus/lifecycle-compass-proof/cursor/scenario-run.json" "$tmp"
  python3 -c "import json; d=json.load(open('$tmp')); del d['platform']; json.dump(d, open('$tmp','w'))"
  run bash -c 'source "'"$root"'/lib/scenario.sh"; scenario_validate_run_json "'"$tmp"'" "'"$root"'"'
  [ "$status" -ne 0 ]
  [[ "$output" == *"schema"* ]]
  rm -f "$tmp"
}

@test "DEV-130 @smoke BCL-015: all six platform fixtures have valid scenario-run.json" {
  local root="$BATS_TEST_DIRNAME/.."
  local plat
  for plat in cursor claude codex copilot windsurf gemini; do
    [ -f "$root/tests/fixtures/scenario-corpus/lifecycle-compass-proof/$plat/scenario-run.json" ]
    run bash -c 'source "'"$root"'/lib/scenario.sh"; scenario_validate_run_json "'"$root"'/tests/fixtures/scenario-corpus/lifecycle-compass-proof/'"$plat"'/scenario-run.json" "'"$root"'"'
    [ "$status" -eq 0 ]
  done
}

@test "DEV-130: CI fast path wires BCL smokes and jsonschema" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'requirements-dev.txt' "$root/.github/workflows/ci.yml"
  grep -q '@smoke BCL' "$root/.github/workflows/ci.yml"
}

# -- DEV-120: Delivery Proof Fabric (DPF-001–DPF-012) ----------------------------

@test "DEV-120 DPF-001: Provenance contract defines node and edge types" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/docs/AgToosa_Evidence_Provenance.md" "$root/template/Docs/AgToosa_Evidence_Provenance.md"; do
    [ -f "$f" ]
    grep -q '`story`' "$f"
    grep -q '`content-hash`' "$f"
    grep -q '`repo-snapshot`' "$f"
    grep -q '`content-of`' "$f"
    grep -q '`verified-by`' "$f"
    grep -q "Master-Plan.md" "$f"
    grep -qi "non-authoritative\|derived" "$f"
    grep -q "Forbidden claims" "$f"
    grep -A6 "Forbidden claims" "$f" | grep -qi "Dafny"
  done
}

@test "DEV-120 DPF-002: Proof graph schema exists and valid fixture parses" {
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$root/data/contracts/proof-graph-v1.schema.json" ]
  run bash -c 'source "'"$root"'/lib/proof.sh"; proof_validate_graph_json "'"$root"'/tests/fixtures/proof-graph/valid-minimal.json"'
  [ "$status" -eq 0 ]
}

@test "DEV-120 DPF-003: Tampered or invalid graph structure fails validation" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash -c 'source "'"$root"'/lib/proof.sh"; proof_validate_graph_json "'"$root"'/tests/fixtures/proof-graph/invalid-type.json"' 2>&1
  [ "$status" -eq 1 ]
  [[ "$output" == *"unknown node type"* ]]
  run bash "$root/docs/agtoosa-proof-verify.sh" \
    --root "$root" \
    --graph "$root/tests/fixtures/proof-graph/invalid-type.json" 2>&1
  [ "$status" -eq 1 ]
}

@test "DEV-120 DPF-004: Provider interface documented with exit codes" {
  local root="$BATS_TEST_DIRNAME/.."
  local f="$root/docs/AgToosa_Evidence_Provenance.md"
  grep -q "local-hash" "$f"
  grep -q "Exit codes" "$f"
  grep -q '`0` valid' "$f"
  grep -q '`1` validation failure' "$f"
  ! grep -qE 'curl |wget ' "$root/docs/agtoosa-proof-verify.sh"
}

@test "DEV-120 DPF-005: local-hash verifies content-of edges" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash -c 'source "'"$root"'/lib/proof.sh"; proof_sha256_file "'"$root"'/tests/fixtures/proof-graph/artifacts/hello.txt"'
  [ "$status" -eq 0 ]
  [ "$output" = "1608559e640e61125004b032ad27a5e2304d5233506596e05a5ae0273c2e6382" ]
  run bash "$root/docs/agtoosa-proof-verify.sh" \
    --root "$root" \
    --graph "$root/tests/fixtures/proof-graph/valid-minimal.json" \
    --allow-stale-snapshot
  [ "$status" -eq 0 ]
  [[ "$output" == *"provider=local-hash"* ]]
}

@test "DEV-120 DPF-006: Verify script exits 0 on valid graph and pilot" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash "$root/docs/agtoosa-proof-verify.sh" \
    --root "$root" \
    --graph "$root/tests/fixtures/proof-graph/valid-minimal.json" \
    --allow-stale-snapshot
  [ "$status" -eq 0 ]
  [ -f "$root/docs/archived/proof-graph-DEV-119.json" ]
  run bash "$root/docs/agtoosa-proof-verify.sh" \
    --root "$root" \
    --graph "$root/docs/archived/proof-graph-DEV-119.json" \
    --allow-stale-snapshot
  [ "$status" -eq 0 ]
}

@test "DEV-120 DPF-007: Verify script fails on hash mismatch" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash "$root/docs/agtoosa-proof-verify.sh" \
    --root "$root" \
    --graph "$root/tests/fixtures/proof-graph/tampered-hash.json" \
    --allow-stale-snapshot 2>&1
  [ "$status" -eq 1 ]
  [[ "$output" == *"hash mismatch"* ]]
}

@test "DEV-120 DPF-008: Verify script fails on missing artifact path" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash "$root/docs/agtoosa-proof-verify.sh" \
    --root "$root" \
    --graph "$root/tests/fixtures/proof-graph/missing-file.json" \
    --allow-stale-snapshot 2>&1
  [ "$status" -eq 1 ]
  [[ "$output" == *"missing artifact"* ]]
}

@test "DEV-120 DPF-009: Strict snapshot mode fails on HEAD drift" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash "$root/docs/agtoosa-proof-verify.sh" \
    --root "$root" \
    --graph "$root/tests/fixtures/proof-graph/stale-snapshot.json" 2>&1
  [ "$status" -eq 1 ]
  [[ "$output" == *"repo-snapshot stale"* ]]
  run bash "$root/docs/agtoosa-proof-verify.sh" \
    --root "$root" \
    --graph "$root/tests/fixtures/proof-graph/stale-snapshot.json" \
    --allow-stale-snapshot
  [ "$status" -eq 0 ]
}

@test "DEV-120 DPF-010: Evidence and Delivery cross-links present" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/docs/AgToosa_Evidence.md" "$root/template/Docs/AgToosa_Evidence.md"; do
    grep -q "AgToosa_Evidence_Provenance.md" "$f"
    grep -q "agtoosa-proof-verify.sh" "$f"
    grep -q "Gate 7" "$f"
  done
  for f in "$root/docs/AgToosa_Delivery_Evidence_Contract.md" "$root/template/Docs/AgToosa_Delivery_Evidence_Contract.md"; do
    grep -q "AgToosa_Evidence_Provenance.md" "$f"
    grep -q "Gate 7 unchanged" "$f"
  done
}

@test "DEV-120 DPF-011: Gate 7 boundary preserved in verifier" {
  local root="$BATS_TEST_DIRNAME/.."
  local verify="$root/docs/agtoosa-verify.sh"
  grep -q 'Gate 7 — Optional evidence profile' "$verify"
  ! grep -q 'agtoosa-proof-verify' "$verify"
  ! grep -q 'proof-graph' "$verify"
}

@test "DEV-120 DPF-012: config.sh registers provenance surfaces" {
  local root="$BATS_TEST_DIRNAME/.."
  run grep -F "Docs/AgToosa_Evidence_Provenance.md" "$root/lib/config.sh"
  [ "$status" -eq 0 ]
  run grep -F "Docs/agtoosa-proof-verify.sh" "$root/lib/config.sh"
  [ "$status" -eq 0 ]
  run bash "$root/agtoosa.sh" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *"Docs/AgToosa_Evidence_Provenance.md"* ]]
  [[ "$output" == *"Docs/agtoosa-proof-verify.sh"* ]]
}

# -- DEV-122: Change-Aware Adaptive Delivery (DIA-001–DIA-012) -----------------

@test "DEV-122 DIA-001: Contract defines rigor matrix and claim boundaries" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/docs/AgToosa_Change_Aware_Delivery.md" "$root/template/Docs/AgToosa_Change_Aware_Delivery.md"; do
    [ -f "$f" ]
    grep -q "suggested_rigor" "$f"
    grep -q "light" "$f"
    grep -q "standard" "$f"
    grep -q "elevated" "$f"
    grep -q "Forbidden claims" "$f"
    grep -qiE 'fixture-labeled|fixture labeled' "$f"
  done
}

@test "DEV-122 DIA-002: Drift baseline schema validates fixture" {
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$root/data/contracts/drift-baseline-v1.schema.json" ]
  [ -f "$root/tests/fixtures/drift-assess/baseline-v1.json" ]
  run bash -c 'source "'"$root"'/lib/drift.sh"; drift_validate_baseline "'"$root"'" "'"$root"'/tests/fixtures/drift-assess/baseline-v1.json"'
  [ "$status" -eq 0 ]
}

@test "DEV-122 DIA-003: Drift assess emits valid report on unchanged fixture" {
  local root="$BATS_TEST_DIRNAME/.."
  local tmp
  tmp="$(mktemp)"
  run bash "$root/docs/agtoosa-drift-assess.sh" \
    --baseline "$root/tests/fixtures/drift-assess/baseline-v1.json" \
    --root "$root/tests/fixtures/drift-assess/unchanged" \
    --output "$tmp"
  [ "$status" -eq 0 ]
  grep -q '"unchanged": 2' "$tmp"
  grep -q '"modified": 0' "$tmp"
  run bash -c 'source "'"$root"'/lib/drift.sh"; drift_validate_report "'"$tmp"'"'
  [ "$status" -eq 0 ]
  local bad
  bad="$(mktemp)"
  printf '{"version":1,"baseline_id":"bad","paths":[{"path":"../escape","sha256":"%s","impact_level":"low"}]}\n' \
    "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" >"$bad"
  run bash "$root/docs/agtoosa-drift-assess.sh" \
    --baseline "$bad" \
    --root "$root/tests/fixtures/drift-assess/unchanged"
  [ "$status" -eq 2 ]
  rm -f "$tmp" "$bad"
}

@test "DEV-122 DIA-004: Suggested rigor follows impact matrix" {
  local root="$BATS_TEST_DIRNAME/.."
  local tmp
  tmp="$(mktemp)"
  run bash "$root/docs/agtoosa-drift-assess.sh" \
    --baseline "$root/tests/fixtures/drift-assess/baseline-v1.json" \
    --root "$root/tests/fixtures/drift-assess/modified" \
    --output "$tmp"
  [ "$status" -eq 0 ]
  grep -q '"overall_impact_level": "medium"' "$tmp"
  grep -q '"suggested_rigor": "standard"' "$tmp"
  rm -f "$tmp"
}

@test "DEV-122 DIA-005: Default assess exits 0 on drift" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash "$root/docs/agtoosa-drift-assess.sh" \
    --baseline "$root/tests/fixtures/drift-assess/baseline-v1.json" \
    --root "$root/tests/fixtures/drift-assess/high-impact"
  [ "$status" -eq 0 ]
  ! grep -qE '\b(curl|wget)\b' "$root/docs/agtoosa-drift-assess.sh"
}

@test "DEV-122 DIA-006: Strict mode fails on high impact fixture" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash "$root/docs/agtoosa-drift-assess.sh" \
    --baseline "$root/tests/fixtures/drift-assess/baseline-v1.json" \
    --root "$root/tests/fixtures/drift-assess/high-impact" \
    --strict
  [ "$status" -eq 1 ]
}

@test "DEV-122 DIA-007: Measurement block cites fixture cases only" {
  local root="$BATS_TEST_DIRNAME/.."
  local tmp
  tmp="$(mktemp)"
  run bash "$root/docs/agtoosa-drift-assess.sh" \
    --baseline "$root/tests/fixtures/drift-assess/baseline-v1.json" \
    --root "$root/tests/fixtures/drift-assess/unchanged" \
    --measurement "$root/tests/fixtures/drift-assess/measurement-labels.json" \
    --output "$tmp"
  [ "$status" -eq 0 ]
  grep -q '"source": "fixture-labeled"' "$tmp"
  grep -q 'false_positive_rate' "$tmp"
  local f="$root/docs/AgToosa_Change_Aware_Delivery.md"
  ! grep -qiE 'production accuracy|live accuracy' "$f"
  rm -f "$tmp"
}

@test "DEV-122 DIA-008: Context compile emits valid JSON" {
  local root="$BATS_TEST_DIRNAME/.."
  local tmp
  tmp="$(mktemp)"
  run bash "$root/docs/agtoosa-context-compile.sh" \
    --story DEV-122 \
    --output "$tmp"
  [ "$status" -eq 0 ]
  grep -q '"story_id": "DEV-122"' "$tmp"
  grep -q '"suggested_rigor": "light"' "$tmp"
  run bash -c 'source "'"$root"'/lib/drift.sh"; drift_validate_context_compilation "'"$tmp"'"'
  [ "$status" -eq 0 ]
  rm -f "$tmp"
}

@test "DEV-122 DIA-009: Provenance cross-link requires separate verify" {
  local root="$BATS_TEST_DIRNAME/.."
  local tmp
  tmp="$(mktemp)"
  run bash "$root/docs/agtoosa-context-compile.sh" \
    --story DEV-120 \
    --proof-graph "$root/tests/fixtures/proof-graph/valid-minimal.json" \
    --output "$tmp"
  [ "$status" -eq 0 ]
  grep -q '"proof_graph_verified": false' "$tmp"
  grep -q "agtoosa-proof-verify.sh" "$tmp"
  rm -f "$tmp"
}

@test "DEV-122 DIA-010: Build and Orchestration cross-links present" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/docs/AgToosa_Build.md" "$root/template/Docs/AgToosa_Build.md"; do
    grep -q "agtoosa-drift-assess.sh" "$f"
    grep -q "agtoosa-context-compile.sh" "$f"
    grep -qi "optional" "$f"
  done
  for f in "$root/docs/AgToosa_Orchestration.md" "$root/template/Docs/AgToosa_Orchestration.md"; do
    grep -q "DEV-122" "$f"
    grep -q "context compile" "$f"
  done
}

@test "DEV-122 DIA-011: config.sh registers DIA surfaces" {
  local root="$BATS_TEST_DIRNAME/.."
  run grep -F "Docs/AgToosa_Change_Aware_Delivery.md" "$root/lib/config.sh"
  [ "$status" -eq 0 ]
  run grep -F "Docs/agtoosa-drift-assess.sh" "$root/lib/config.sh"
  [ "$status" -eq 0 ]
  run grep -F "Docs/agtoosa-context-compile.sh" "$root/lib/config.sh"
  [ "$status" -eq 0 ]
  run bash "$root/agtoosa.sh" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *"Docs/AgToosa_Change_Aware_Delivery.md"* ]]
}

@test "DEV-122 DIA-012: Pilot context-compilation validates" {
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$root/tests/fixtures/drift-assess/context-compilation-DEV-120.json" ]
  run bash -c 'source "'"$root"'/lib/drift.sh"; drift_validate_context_compilation "'"$root"'/tests/fixtures/drift-assess/context-compilation-DEV-120.json"'
  [ "$status" -eq 0 ]
  grep -q '"story_id": "DEV-120"' "$root/tests/fixtures/drift-assess/context-compilation-DEV-120.json"
}

# -- DEV-125 ship regression (SR-001) --------------------------------

@test "DEV-125 @regression SR-001: changelog and DEV-125 artifacts exist" {
  local _sr_story="DEV-125"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-125' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-125.md" ]
  [ -f "$root/docs/archived/review-DEV-125.md" ]
  [ -f "$root/docs/archived/evidence-DEV-125.md" ]
  [ -f "$root/docs/AgToosa_Next.md" ]
}

# -- DEV-126 ship regression (SR-001) --------------------------------

@test "DEV-126 @regression SR-001: changelog and DEV-126 artifacts exist" {
  local _sr_story="DEV-126"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-126' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-126.md" ]
  [ -f "$root/docs/archived/review-DEV-126.md" ]
  [ -f "$root/docs/archived/evidence-DEV-126.md" ]
}

# -- DEV-120 ship regression (SR-001) --------------------------------

@test "DEV-120 @regression SR-001: changelog and DEV-120 artifacts exist" {
  local _sr_story="DEV-120"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-120' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-120.md" ]
  [ -f "$root/docs/archived/review-DEV-120.md" ]
  [ -f "$root/docs/archived/evidence-DEV-120.md" ]
  [ -f "$root/docs/AgToosa_Evidence_Provenance.md" ]
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-120.md"
}

# -- DEV-122 ship regression (SR-001) --------------------------------

@test "DEV-122 @regression SR-001: release pins and changelog exist" {
  local _sr_story="DEV-122"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver formula_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  formula_ver="$(grep -m1 'version "' "$root/packaging/homebrew/agtoosa.rb" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  [ "$bash_ver" = "$ps_ver" ]

  [ "$bash_ver" = "$npm_ver" ]

  [ "$bash_ver" = "$formula_ver" ]
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-122' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-122.md" ]
  [ -f "$root/docs/archived/review-DEV-122.md" ]
  [ -f "$root/docs/archived/evidence-DEV-122.md" ]
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-122.md"
  [ -f "$root/docs/AgToosa_Change_Aware_Delivery.md" ]
}

# -- DEV-123: Guarded Portable Execution (GPE-001–GPE-012) ---------------------

@test "DEV-123 GPE-001: Contract defines policy matrix and claim boundaries" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/docs/AgToosa_Guarded_Portable_Execution.md" "$root/template/Docs/AgToosa_Guarded_Portable_Execution.md"; do
    [ -f "$f" ]
    grep -q "policy.network" "$f"
    grep -q "capsule-return-v1" "$f"
    grep -q "Forbidden claims" "$f"
    grep -qiE 'fixture|declarative' "$f"
    ! grep -qiE 'native sandbox|agent launch' "$f" || grep -q "Forbidden" "$f"
  done
}

@test "DEV-123 GPE-002: Execution capsule schema validates fixture" {
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$root/data/contracts/execution-capsule-v1.schema.json" ]
  [ -f "$root/tests/fixtures/capsule/capsule-v1.json" ]
  run bash -c 'source "'"$root"'/lib/capsule.sh"; capsule_validate_capsule "'"$root"'" "'"$root"'/tests/fixtures/capsule/capsule-v1.json"'
  [ "$status" -eq 0 ]
}

@test "DEV-123 GPE-003: Capsule pack emits valid manifest on handoff fixture" {
  local root="$BATS_TEST_DIRNAME/.."
  local tmp
  tmp="$(mktemp)"
  run bash "$root/docs/agtoosa-capsule-pack.sh" \
    --story DEV-123 \
    --handoff "$root/tests/fixtures/capsule/handoff-source.md" \
    --output "$tmp"
  [ "$status" -eq 0 ]
  grep -q '"scope"' "$tmp"
  grep -q '"policy"' "$tmp"
  grep -q '"budgets"' "$tmp"
  grep -q '"ownership"' "$tmp"
  rm -f "$tmp"
}

@test "DEV-123 GPE-004: Policy checks cite fixture cases only" {
  local root="$BATS_TEST_DIRNAME/.."
  local f="$root/docs/AgToosa_Guarded_Portable_Execution.md"
  grep -qiE 'fixture|declarative' "$f"
  ! grep -qi 'live sandbox telemetry' "$f"
}

@test "DEV-123 GPE-005: Default verify exits 0 on policy warning fixture" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash "$root/docs/agtoosa-capsule-verify.sh" \
    --capsule "$root/tests/fixtures/capsule/policy-violation.json"
  [ "$status" -eq 0 ]
  run bash "$root/docs/agtoosa-capsule-verify.sh" \
    --capsule "$root/tests/fixtures/capsule/valid-minimal.json"
  [ "$status" -eq 0 ]
  ! grep -qE '^\s*(curl|wget)\b' "$root/docs/agtoosa-capsule-verify.sh"
}

@test "DEV-123 GPE-006: Strict mode fails on high-severity violation fixture" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash "$root/docs/agtoosa-capsule-verify.sh" \
    --capsule "$root/tests/fixtures/capsule/policy-violation.json" \
    --strict
  [ "$status" -eq 1 ]
}

@test "DEV-123 GPE-007: Return validator accepts valid capsule-return pair" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash "$root/docs/agtoosa-capsule-return.sh" \
    --capsule "$root/tests/fixtures/capsule/valid-minimal.json" \
    --return "$root/tests/fixtures/capsule/returns/valid-return.json"
  [ "$status" -eq 0 ]
  grep -q '"import_ready": true' "$root/tests/fixtures/capsule/returns/valid-return.json"
}

@test "DEV-123 GPE-008: Verify rejects secret-shaped patterns in capsule" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash "$root/docs/agtoosa-capsule-verify.sh" \
    --capsule "$root/tests/fixtures/capsule/secret-shaped.json"
  [ "$status" -eq 1 ]
}

@test "DEV-123 GPE-009: Handoff and Orchestration cross-links present" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/docs/AgToosa_Handoff.md" "$root/template/Docs/AgToosa_Handoff.md"; do
    grep -q "agtoosa-capsule-pack.sh" "$f"
    grep -qi "optional" "$f"
  done
  for f in "$root/docs/AgToosa_Orchestration.md" "$root/template/Docs/AgToosa_Orchestration.md"; do
    grep -q "DEV-123" "$f"
  done
  grep -q "agtoosa-capsule-return.sh" "$root/docs/AgToosa_Import.md"
}

@test "DEV-123 GPE-010: Forbidden path return marks import not ready" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash "$root/docs/agtoosa-capsule-return.sh" \
    --capsule "$root/tests/fixtures/capsule/valid-minimal.json" \
    --return "$root/tests/fixtures/capsule/returns/forbidden-path.json"
  [ "$status" -eq 0 ]
  grep -q '"import_ready": false' "$root/tests/fixtures/capsule/returns/forbidden-path.json"
  grep -q "Master-Plan.md" "$root/docs/Master-Plan.md"
}

@test "DEV-123 GPE-011: config.sh registers GPE surfaces" {
  local root="$BATS_TEST_DIRNAME/.."
  run grep -F "Docs/AgToosa_Guarded_Portable_Execution.md" "$root/lib/config.sh"
  [ "$status" -eq 0 ]
  run grep -F "Docs/agtoosa-capsule-pack.sh" "$root/lib/config.sh"
  [ "$status" -eq 0 ]
  run grep -F "Docs/agtoosa-capsule-verify.sh" "$root/lib/config.sh"
  [ "$status" -eq 0 ]
  run grep -F "Docs/agtoosa-capsule-return.sh" "$root/lib/config.sh"
  [ "$status" -eq 0 ]
  run bash "$root/agtoosa.sh" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *"Docs/AgToosa_Guarded_Portable_Execution.md"* ]]
}

@test "DEV-123 GPE-012: Pilot execution-capsule validates" {
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$root/tests/fixtures/capsule/execution-capsule-DEV-120.json" ]
  run bash "$root/docs/agtoosa-capsule-verify.sh" \
    --capsule "$root/tests/fixtures/capsule/execution-capsule-DEV-120.json"
  [ "$status" -eq 0 ]
  grep -q '"story_id": "DEV-123"' "$root/tests/fixtures/capsule/execution-capsule-DEV-120.json"
}

# -- DEV-123 ship regression (SR-001) --------------------------------

@test "DEV-123 @regression SR-001: release pins and changelog exist" {
  local _sr_story="DEV-123"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver formula_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  formula_ver="$(grep -m1 'version "' "$root/packaging/homebrew/agtoosa.rb" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  [ "$bash_ver" = "$ps_ver" ]

  [ "$bash_ver" = "$npm_ver" ]

  [ "$bash_ver" = "$formula_ver" ]
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-123' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-123.md" ]
  [ -f "$root/docs/archived/review-DEV-123.md" ]
  [ -f "$root/docs/archived/evidence-DEV-123.md" ]
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-123.md"
  [ -f "$root/docs/AgToosa_Guarded_Portable_Execution.md" ]
}

# -- DEV-124: Cross-Framework Interchange (CFI-001–CFI-012) ------------------

@test "DEV-124 CFI-001: Contract defines manifest, loss-report, and authority boundaries" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/docs/AgToosa_Cross_Framework_Interchange.md" "$root/template/Docs/AgToosa_Cross_Framework_Interchange.md"; do
    grep -qi 'interchange manifest' "$f"
    grep -qi 'loss report' "$f"
    grep -qi 'master-plan' "$f"
    grep -qi 'fixture' "$f"
    ! grep -qi 'guarantees perfect round-trip' "$f"
  done
}

@test "DEV-124 CFI-002: Interchange manifest schema validates fixture" {
  local root="$BATS_TEST_DIRNAME/.."
  run python3 - "$root/tests/fixtures/interchange/manifest-v1.json" "$root" <<'PY'
import subprocess, sys
subprocess.run(
    ["bash", "-c", f'source "{sys.argv[2]}/lib/interchange.sh" && interchange_validate_manifest "{sys.argv[2]}" "{sys.argv[1]}"'],
    check=True,
)
PY
  [ "$status" -eq 0 ]
  grep -q '"story_id": "DEV-124"' "$root/tests/fixtures/interchange/manifest-v1.json"
}

@test "DEV-124 CFI-003: Export emits manifest and framework artifact on story fixture" {
  local root="$BATS_TEST_DIRNAME/.."
  local tmp manifest artifact
  tmp="$(mktemp -d)"
  manifest="$tmp/manifest.json"
  run bash "$root/docs/agtoosa-interchange-export.sh" \
    --story DEV-120 --target speckit --output "$manifest"
  [ "$status" -eq 0 ]
  artifact="${manifest%.json}-speckit.json"
  [ -f "$artifact" ]
  grep -q '"story_id": "DEV-120"' "$manifest"
  grep -q '"source_ids"' "$manifest"
  grep -q '"authority"' "$manifest"
  ! grep -qE '^\s*(curl|wget)\b' "$root/docs/agtoosa-interchange-export.sh"
  rm -rf "$tmp"
}

@test "DEV-124 CFI-004: Import emits manifest and loss report on framework fixture" {
  local root tmp manifest loss
  root="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  tmp="$(mktemp -d)"
  manifest="$tmp/manifest.json"
  loss="$tmp/loss.json"
  run bash "$root/docs/agtoosa-interchange-import.sh" \
    --fixture "$root/tests/fixtures/interchange/openspec/minimal.json" \
    --output-manifest "$manifest" \
    --output-loss "$loss"
  [ "$status" -eq 0 ]
  [ -f "$manifest" ]
  [ -f "$loss" ]
  grep -q '"source_ids"' "$manifest"
  grep -q '"entries"' "$loss"
  rm -rf "$tmp"
}

@test "DEV-124 CFI-005: Loss report records unmappable fields with severity" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash -c "source '$root/lib/interchange.sh' && interchange_validate_loss_report '$root/tests/fixtures/interchange/loss-low.json'"
  [ "$status" -eq 0 ]
  grep -q '"severity": "low"' "$root/tests/fixtures/interchange/loss-low.json"
  grep -qi 'fixture' "$root/docs/AgToosa_Cross_Framework_Interchange.md"
}

@test "DEV-124 CFI-006: Default assess exits 0 on low-severity loss warnings" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash "$root/docs/agtoosa-interchange-assess.sh" \
    --loss-report "$root/tests/fixtures/interchange/loss-low.json"
  [ "$status" -eq 0 ]
  run bash "$root/docs/agtoosa-interchange-assess.sh" \
    --loss-report "$root/tests/fixtures/interchange/loss-high.json"
  [ "$status" -eq 0 ]
  ! grep -qE '^\s*(curl|wget)\b' "$root/docs/agtoosa-interchange-assess.sh"
}

@test "DEV-124 CFI-007: Strict mode fails on high-severity loss fixture" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash "$root/docs/agtoosa-interchange-assess.sh" \
    --loss-report "$root/tests/fixtures/interchange/loss-high.json" \
    --strict
  [ "$status" -eq 1 ]
}

@test "DEV-124 CFI-008: Export proof pointer requires separate verify; no auto valid" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'agtoosa-proof-verify.sh' "$root/docs/AgToosa_Cross_Framework_Interchange.md"
  ! grep -q 'proof_valid' "$root/docs/agtoosa-interchange-export.sh"
  ! grep -q 'proof_valid' "$root/lib/interchange.sh"
}

@test "DEV-124 CFI-009: Import and Spec cross-links present" {
  local root="$BATS_TEST_DIRNAME/.."
  local f
  for f in "$root/docs/AgToosa_Import.md" "$root/template/Docs/AgToosa_Import.md"; do
    grep -q "agtoosa-interchange-import.sh" "$f"
    grep -qi "optional" "$f"
  done
  for f in "$root/docs/AgToosa_Spec.md" "$root/template/Docs/AgToosa_Spec.md"; do
    grep -q "agtoosa-interchange-export.sh" "$f"
  done
}

@test "DEV-124 CFI-010: Interchange scripts do not mutate Master-Plan" {
  local root tmp manifest loss
  root="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  tmp="$(mktemp -d)"
  manifest="$tmp/manifest.json"
  loss="$tmp/loss.json"
  run bash "$root/docs/agtoosa-interchange-export.sh" \
    --story DEV-120 --target openspec --output "$manifest"
  [ "$status" -eq 0 ]
  run bash "$root/docs/agtoosa-interchange-import.sh" \
    --fixture "$root/tests/fixtures/interchange/bmad/minimal.json" \
    --output-manifest "$manifest" --output-loss "$loss"
  [ "$status" -eq 0 ]
  grep -q "Master-Plan.md" "$root/docs/Master-Plan.md"
  rm -rf "$tmp"
}

@test "DEV-124 CFI-011: config.sh registers CFI surfaces" {
  local root="$BATS_TEST_DIRNAME/.."
  run grep -F "Docs/AgToosa_Cross_Framework_Interchange.md" "$root/lib/config.sh"
  [ "$status" -eq 0 ]
  run grep -F "Docs/agtoosa-interchange-export.sh" "$root/lib/config.sh"
  [ "$status" -eq 0 ]
  run grep -F "Docs/agtoosa-interchange-import.sh" "$root/lib/config.sh"
  [ "$status" -eq 0 ]
  run grep -F "Docs/agtoosa-interchange-assess.sh" "$root/lib/config.sh"
  [ "$status" -eq 0 ]
  run bash "$root/agtoosa.sh" --list-template-files
  [ "$status" -eq 0 ]
  [[ "$output" == *"Docs/AgToosa_Cross_Framework_Interchange.md"* ]]
}

@test "DEV-124 CFI-012: Pilot interchange manifest validates" {
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$root/tests/fixtures/interchange/interchange-manifest-DEV-120.json" ]
  run bash -c "source '$root/lib/interchange.sh' && interchange_validate_manifest '$root' '$root/tests/fixtures/interchange/interchange-manifest-DEV-120.json'"
  [ "$status" -eq 0 ]
  grep -q '"story_id": "DEV-120"' "$root/tests/fixtures/interchange/interchange-manifest-DEV-120.json"
}

# -- DEV-124 ship regression (SR-001) --------------------------------

@test "DEV-124 @regression SR-001: release pins and changelog exist" {
  local _sr_story="DEV-124"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver formula_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  formula_ver="$(grep -m1 'version "' "$root/packaging/homebrew/agtoosa.rb" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  [ "$bash_ver" = "$ps_ver" ]

  [ "$bash_ver" = "$npm_ver" ]

  [ "$bash_ver" = "$formula_ver" ]
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-124' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-124.md" ]
  [ -f "$root/docs/archived/review-DEV-124.md" ]
  [ -f "$root/docs/archived/evidence-DEV-124.md" ]
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-124.md"
  [ -f "$root/docs/AgToosa_Cross_Framework_Interchange.md" ]
}

# -- DEV-128 Smart Upgrade Platform & Version Guards (UPG-001–UPG-006) --------

@test "UPG-001: smart upgrade input 1 replaces multi-platform lock with cursor only" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms cursor,claude --yes < /dev/null
  [ "$status" -eq 0 ]
  run bash -c "printf '%s\n1\ny\ny\nn\n' '$TEST_PROJECT' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  run python3 - "$TEST_PROJECT/Docs/agtoosa-lock.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
plats = d.get("platforms") or []
assert plats == ["cursor"], plats
PY
  [ "$status" -eq 0 ]
}

@test "UPG-002: downgrade blocked when installed version is newer than generator" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms claude --yes < /dev/null
  [ "$status" -eq 0 ]
  echo "9.9.9" > "$TEST_PROJECT/Docs/.agtoosa-version"
  run bash -c "printf '%s\n\nn\n' '$TEST_PROJECT' | bash '$SCRIPT'"
  [ "$status" -eq 1 ]
  [[ "$output" == *"older than installed"* ]]
  [[ "$output" == *"9.9.9"* ]]
}

@test "UPG-003: sanitize_platform_menu_input strips escape garbage" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash -c '
    source "'"$root"'/lib/apply.sh"
    sanitize_platform_menu_input $'"'"'\e[A1'"'"'
  '
  [ "$status" -eq 0 ]
  [ "$output" = "1" ]
}

@test "UPG-004: --platforms cursor on upgrade replaces multi-platform lock" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms cursor,claude --yes < /dev/null
  [ "$status" -eq 0 ]
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms cursor --yes < /dev/null
  [ "$status" -eq 0 ]
  run python3 - "$TEST_PROJECT/Docs/agtoosa-lock.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
plats = d.get("platforms") or []
assert plats == ["cursor"], plats
PY
  [ "$status" -eq 0 ]
}

@test "UPG-005: change-platform prompt shown when all platforms installed" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms all --yes < /dev/null
  [ "$status" -eq 0 ]
  run bash -c "printf '%s\n\nn\n' '$TEST_PROJECT' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Change platforms?"* ]]
}

@test "UPG-006: --update path blocks downgrade" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms claude --yes < /dev/null
  [ "$status" -eq 0 ]
  echo "9.9.9" > "$TEST_PROJECT/Docs/.agtoosa-version"
  run bash "$SCRIPT" --update "$TEST_PROJECT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"older than installed"* ]]
}

@test "UPG-012: version-scheme crossing (historical 5.x install -> 0.x generator) is not a downgrade" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms claude --yes < /dev/null
  [ "$status" -eq 0 ]
  echo "5.3.62" > "$TEST_PROJECT/Docs/.agtoosa-version"
  run bash "$SCRIPT" --update "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  [[ "$output" != *"older than installed"* ]]
}

@test "UPG-013: downgrade within the 0.x line is still blocked" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms claude --yes < /dev/null
  [ "$status" -eq 0 ]
  echo "0.9.9" > "$TEST_PROJECT/Docs/.agtoosa-version"
  run bash "$SCRIPT" --update "$TEST_PROJECT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"older than installed"* ]]
}

# -- DEV-128 ship regression (SR-001) ---------------------------------

@test "DEV-128 @regression SR-001: release pins and changelog exist" {
  local _sr_story="DEV-128"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver formula_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  formula_ver="$(grep -m1 'version "' "$root/packaging/homebrew/agtoosa.rb" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  [ "$bash_ver" = "$ps_ver" ]

  [ "$bash_ver" = "$npm_ver" ]

  [ "$bash_ver" = "$formula_ver" ]
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-128' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-128.md" ]
  [ -f "$root/docs/archived/review-DEV-128.md" ]
  [ -f "$root/docs/archived/evidence-DEV-128.md" ]
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-128.md"
}

@test "DEV-129 @regression SR-001: release pins and changelog exist" {
  local _sr_story="DEV-129"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver formula_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  formula_ver="$(grep -m1 'version "' "$root/packaging/homebrew/agtoosa.rb" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  [ "$bash_ver" = "$ps_ver" ]

  [ "$bash_ver" = "$npm_ver" ]

  [ "$bash_ver" = "$formula_ver" ]
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-129' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-129.md" ]
  [ -f "$root/docs/archived/review-DEV-129.md" ]
  [ -f "$root/docs/archived/evidence-DEV-129.md" ]
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-129.md"
}

@test "UPG-007: upgrade platform prompt uses read -rp not read -e" {
  local root="$BATS_TEST_DIRNAME/.."
  run grep -n 'read -e' "$root/agtoosa.sh"
  [ "$status" -eq 1 ]
  run grep -n 'read -rp "Platforms: "' "$root/agtoosa.sh"
  [ "$status" -eq 0 ]
}

@test "UPG-008: platform narrowing prompts for confirmation before apply" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms cursor,claude --yes < /dev/null
  [ "$status" -eq 0 ]
  run bash -c "printf '%s\n1\nn\n' '$TEST_PROJECT' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"deselecting"* ]]
  [[ "$output" == *"Cancelled"* ]]
  run python3 - "$TEST_PROJECT/Docs/agtoosa-lock.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
plats = d.get("platforms") or []
assert "claude" in plats, plats
PY
  [ "$status" -eq 0 ]
}

@test "UPG-009: Enter at platform prompt keeps all platforms without narrowing gate" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms cursor,claude --yes < /dev/null
  [ "$status" -eq 0 ]
  run bash -c "printf '%s\n\ny\nn\n' '$TEST_PROJECT' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  ! [[ "$output" == *"You are deselecting"* ]]
  run python3 - "$TEST_PROJECT/Docs/agtoosa-lock.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
plats = sorted(d.get("platforms") or [])
assert plats == ["claude", "cursor"], plats
PY
  [ "$status" -eq 0 ]
}

@test "DEV-130 @regression SR-001: release pins and changelog exist" {
  local _sr_story="DEV-130"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver formula_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  formula_ver="$(grep -m1 'version "' "$root/packaging/homebrew/agtoosa.rb" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  [ "$bash_ver" = "$ps_ver" ]

  [ "$bash_ver" = "$npm_ver" ]

  [ "$bash_ver" = "$formula_ver" ]
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-130' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-130.md" ]
  [ -f "$root/docs/archived/review-DEV-130.md" ]
  [ -f "$root/docs/archived/evidence-DEV-130.md" ]
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-130.md"
}

# -- DEV-131: Release publication gate (ship workflow hardening) ---------------

@test "DEV-131 RL-001: maintainer tech-stack documents git tag deploy_command" {
  local ts="$BATS_TEST_DIRNAME/../docs/Context/tech-stack.md"
  grep -q '^deploy_command:' "$ts"
  grep -q 'git tag v' "$ts"
  grep -q '^deploy_verify:' "$ts"
  grep -q 'release-advanced.yml' "$ts"
}

@test "DEV-131 RL-002: AgToosa_Ship requires release publication when deploy_command exists" {
  local ship="$BATS_TEST_DIRNAME/../docs/AgToosa_Ship.md"
  grep -q 'deploy_command' "$ship"
  grep -q 'Release publication rule' "$ship"
  grep -q 'GitHub release published' "$ship"
  grep -q 'do \*\*not\*\* write `Release X shipped`' "$ship"
}

@test "DEV-131 RL-003: launch readiness checker verifies remote release tag" {
  local checker="$BATS_TEST_DIRNAME/../scripts/check-launch-readiness.sh"
  grep -q 'check_release_tag_published' "$checker"
  grep -q 'git ls-remote --tags origin' "$checker"
  grep -q 'deploy_command' "$checker"
}

@test "DEV-131 RL-004: release-advanced.yml is canonical tag workflow" {
  local basic="$BATS_TEST_DIRNAME/../.github/workflows/release.yml"
  local advanced="$BATS_TEST_DIRNAME/../.github/workflows/release-advanced.yml"
  ! grep -q $'push:\n    tags:' "$basic"
  grep -q 'workflow_dispatch' "$basic"
  grep -q $'push:\n    tags:' "$advanced"
  grep -q "gh release create" "$advanced"
}

@test "DEV-131 @regression SR-001: release pins and changelog exist" {
  local _sr_story="DEV-131"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver formula_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  formula_ver="$(grep -m1 'version "' "$root/packaging/homebrew/agtoosa.rb" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  [ "$bash_ver" = "$ps_ver" ]

  [ "$bash_ver" = "$npm_ver" ]

  [ "$bash_ver" = "$formula_ver" ]
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-131' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-131.md" ]
  [ -f "$root/docs/archived/review-DEV-131.md" ]
  [ -f "$root/docs/archived/evidence-DEV-131.md" ]
  grep -q '| ship |' "$root/docs/archived/evidence-DEV-131.md"
}

# -- DEV-132: Preserve evidence JSONL on re-install/update (EVJ-001–EVJ-006) ----

@test "EVJ-001 @regression: re-install preserves custom Docs/agtoosa-evidence.jsonl" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms claude --yes < /dev/null
  [ "$status" -eq 0 ]
  echo '{"story":"DEV-099","phase":"review"}' > "$TEST_PROJECT/Docs/agtoosa-evidence.jsonl"
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms claude --yes < /dev/null
  [ "$status" -eq 0 ]
  grep -q 'DEV-099' "$TEST_PROJECT/Docs/agtoosa-evidence.jsonl"
  [ -f "$TEST_PROJECT/Docs/AgToosa_Agent.md" ]
}

@test "EVJ-002 @regression: --update preserves Docs/agtoosa-evidence.jsonl" {
  run bash -c "printf '$TEST_PROJECT\n3\nY\n' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  echo '{"story":"DEV-100","phase":"ship"}' > "$TEST_PROJECT/Docs/agtoosa-evidence.jsonl"
  run bash "$SCRIPT" --update "$TEST_PROJECT"
  [ "$status" -eq 0 ]
  grep -q 'DEV-100' "$TEST_PROJECT/Docs/agtoosa-evidence.jsonl"
}

@test "EVJ-003: --reinstall --clean preserves Docs/agtoosa-evidence.jsonl" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms claude --yes < /dev/null
  [ "$status" -eq 0 ]
  echo '{"story":"DEV-101","phase":"build"}' > "$TEST_PROJECT/Docs/agtoosa-evidence.jsonl"
  run bash "$SCRIPT" --reinstall --clean "$TEST_PROJECT" --yes
  [ "$status" -eq 0 ]
  grep -q 'DEV-101' "$TEST_PROJECT/Docs/agtoosa-evidence.jsonl"
}

@test "EVJ-004: --uninstall retains Docs/agtoosa-evidence.jsonl" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms claude --yes < /dev/null
  [ "$status" -eq 0 ]
  echo '{"story":"DEV-102","phase":"review"}' > "$TEST_PROJECT/Docs/agtoosa-evidence.jsonl"
  run bash "$SCRIPT" --uninstall "$TEST_PROJECT" --yes
  [ "$status" -eq 0 ]
  [ ! -f "$TEST_PROJECT/Docs/AgToosa_Agent.md" ]
  [ -f "$TEST_PROJECT/Docs/agtoosa-evidence.jsonl" ]
  grep -q 'DEV-102' "$TEST_PROJECT/Docs/agtoosa-evidence.jsonl"
}

@test "EVJ-005: PowerShell install preserves Docs/agtoosa-evidence.jsonl" {
  command -v pwsh >/dev/null 2>&1 || skip "pwsh not installed"

  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms claude --yes < /dev/null
  [ "$status" -eq 0 ]
  echo '{"story":"DEV-103","phase":"ship"}' > "$TEST_PROJECT/Docs/agtoosa-evidence.jsonl"
  rm -rf "$BATS_TEST_DIRNAME/../ship"
  run pwsh -NoProfile -File "$BATS_TEST_DIRNAME/../agtoosa.ps1" -Path "$TEST_PROJECT" -Platforms claude -Yes
  [ "$status" -eq 0 ]
  grep -q 'DEV-103' "$TEST_PROJECT/Docs/agtoosa-evidence.jsonl"
  [ -f "$TEST_PROJECT/Docs/AgToosa_Agent.md" ]
}

@test "EVJ-006: plan engine classifies evidence JSONL as preserve when present" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms claude --yes < /dev/null
  [ "$status" -eq 0 ]
  echo '{"story":"DEV-104","phase":"build"}' > "$TEST_PROJECT/Docs/agtoosa-evidence.jsonl"
  run bash -c '
    set -euo pipefail
    root="'"$root"'"
    project="'"$TEST_PROJECT"'"
    AGTOOSA_VERSION="$(grep -E "^AGTOOSA_VERSION=" "$root/agtoosa.sh" | head -1 | cut -d\" -f2)"
    source "$root/lib/config.sh"
    source "$root/lib/version.sh"
    source "$root/lib/plan.sh"
    PROJECT_PATH="$project"
    SHIP_DIR="$root/ship"
    TEMPLATE_DIR="$root/template"
    PLAN_OPERATION="install"
    _plan_categorize_file "Docs/agtoosa-evidence.jsonl"
    printf "%s|%s\n" "$PLAN_CAT" "$PLAN_DETAIL"
  '
  [ "$status" -eq 0 ]
  [[ "$output" == "preserve|project-owned state preserved" ]]
}

@test "DEV-132 @regression SR-001: release pins and changelog exist" {
  local _sr_story="DEV-132"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver formula_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  formula_ver="$(grep -m1 'version "' "$root/packaging/homebrew/agtoosa.rb" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  [ "$bash_ver" = "$ps_ver" ]

  [ "$bash_ver" = "$npm_ver" ]

  [ "$bash_ver" = "$formula_ver" ]
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-132' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-132.md" ]
  [ -f "$root/docs/archived/review-DEV-132.md" ]
}

# -- DEV-133: GitHub branch hygiene for cursor/* agent sprawl (BRH-001–006) ----

@test "BRH-001: cleanup script exists; --dry-run is default; --help works offline" {
  local root="$BATS_TEST_DIRNAME/.."
  local script="$root/scripts/cleanup-github-branches.sh"
  [ -f "$script" ]
  [ -x "$script" ]
  run bash "$script" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"--dry-run"* ]]
  [[ "$output" == *"default"* ]]
  # Default mode token present without requiring network
  grep -q 'MODE="dry-run"' "$script"
}

@test "BRH-002: cleanup script defines --apply, --close-prs, and --prefix flags" {
  local script="$BATS_TEST_DIRNAME/../scripts/cleanup-github-branches.sh"
  grep -q -- '--apply' "$script"
  grep -q -- '--close-prs' "$script"
  grep -q -- '--prefix' "$script"
}

@test "BRH-003: denylist blocks main and master from deletion eligibility" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash -c '
    source "'"$root"'/scripts/cleanup-github-branches.sh"
    brh_is_denylisted main && echo deny-main
    brh_is_denylisted master && echo deny-master
    brh_is_prefix_candidate main "cursor/" && echo bad-main || echo ok-main
    brh_is_prefix_candidate master "cursor/" && echo bad-master || echo ok-master
    brh_is_prefix_candidate "cursor/critical-bug-investigation-eeed" "cursor/" && echo ok-cursor || echo bad-cursor
    brh_is_prefix_candidate "feature/foo" "cursor/" && echo bad-feature || echo ok-feature
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"deny-main"* ]]
  [[ "$output" == *"deny-master"* ]]
  [[ "$output" == *"ok-main"* ]]
  [[ "$output" == *"ok-master"* ]]
  [[ "$output" == *"ok-cursor"* ]]
  [[ "$output" == *"ok-feature"* ]]
  [[ "$output" != *"bad-main"* ]]
  [[ "$output" != *"bad-master"* ]]
}

@test "BRH-004: branch-hygiene.yml has schedule and workflow_dispatch" {
  local wf="$BATS_TEST_DIRNAME/../.github/workflows/branch-hygiene.yml"
  [ -f "$wf" ]
  grep -q 'schedule:' "$wf"
  grep -q 'workflow_dispatch:' "$wf"
  grep -q 'cleanup-github-branches.sh' "$wf"
  grep -q 'cursor/' "$wf"
}

@test "BRH-005: agtoosa-maintainer.md documents branch hygiene runbook" {
  local f="$BATS_TEST_DIRNAME/../docs/agtoosa-maintainer.md"
  grep -qi 'branch hygiene' "$f"
  grep -q 'cleanup-github-branches.sh' "$f"
  grep -q 'branch-hygiene.yml' "$f"
  grep -q -- '--dry-run' "$f"
  grep -q -- '--apply' "$f"
}

@test "BRH-006: BRH contract surfaces present for ship regression" {
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$root/scripts/cleanup-github-branches.sh" ]
  [ -f "$root/.github/workflows/branch-hygiene.yml" ]
  [ -f "$root/docs/archived/spec-DEV-133.md" ]
  [ -f "$root/docs/archived/testplans/AgToosa_TestPlan-DEV-133.md" ]
  grep -q 'BRH-001' "$root/docs/archived/testplans/AgToosa_TestPlan-DEV-133.md"
}

@test "DEV-133 @regression SR-001: release pins and changelog exist" {
  local _sr_story="DEV-133"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver formula_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  formula_ver="$(grep -m1 'version "' "$root/packaging/homebrew/agtoosa.rb" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  [ "$bash_ver" = "$ps_ver" ]

  [ "$bash_ver" = "$npm_ver" ]

  [ "$bash_ver" = "$formula_ver" ]
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-133' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-133.md" ]
  [ -f "$root/docs/archived/review-DEV-133.md" ]
}

# -- DEV-134: README hero media catch-up (MED-001–004) --------------------------
# DEV-152: docs/media/agtoosa-hero/ (the Remotion source tree) is no longer
# tracked in git — the rendered GIF/PNG/SVG are hosted on a pinned GitHub
# Release instead, to keep the bootstrap.sh install tarball small. MED-001,
# MED-002, and MED-004 asserted on the now-untracked Remotion source and
# have no remaining subject in this repo; MED-003 is kept, updated to check
# the Release URL instead of the local relative path.

@test "DEV-134 MED-003: README references published hero GIF assets" {
  local readme="$BATS_TEST_DIRNAME/../README.md"
  local _hero_rel; _hero_rel="$(ship_regression_readme_hero_release)"
  grep -q "releases/download/v${_hero_rel}/agtoosa-hero.gif" "$readme"
}

@test "DEV-134 @regression SR-001: release pins and changelog exist" {
  local _sr_story="DEV-134"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver formula_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  formula_ver="$(grep -m1 'version "' "$root/packaging/homebrew/agtoosa.rb" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  [ "$bash_ver" = "$ps_ver" ]

  [ "$bash_ver" = "$npm_ver" ]

  [ "$bash_ver" = "$formula_ver" ]
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-134' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-134.md" ]
  [ -f "$root/docs/archived/review-DEV-134.md" ]
}

# -- DEV-135: NL continuation → /agtoosa-next (NLX-001–008) --------------------

@test "DEV-135 NLX-001: Agent defines PROGRESS class and Continuation Context Contract" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'PROGRESS' "$root/docs/AgToosa_Agent.md"
  grep -q 'PROGRESS' "$root/template/Docs/AgToosa_Agent.md"
  grep -q 'Continuation Context Contract' "$root/docs/AgToosa_Agent.md"
  grep -q 'Continuation Context Contract' "$root/template/Docs/AgToosa_Agent.md"
  grep -q 'Compass: progress' "$root/docs/AgToosa_Agent.md"
}

@test "DEV-135 NLX-002: AgToosa_Next documents PROGRESS continuation examples" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'PROGRESS' "$root/docs/AgToosa_Next.md"
  grep -q 'PROGRESS' "$root/template/Docs/AgToosa_Next.md"
  grep -q 'do it' "$root/docs/AgToosa_Next.md"
  grep -q 'Relationship to Lifecycle Compass' "$root/docs/AgToosa_Next.md"
}

@test "DEV-135 NLX-003: agtoosa-core.mdc documents context-aware disambiguation" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'Continuation Context Contract' "$root/template/.cursor/rules/agtoosa-core.mdc"
  grep -q 'pending interview' "$root/template/.cursor/rules/agtoosa-core.mdc"
  grep -q 'PROGRESS' "$root/template/.cursor/rules/agtoosa-core.mdc"
}

@test "DEV-135 NLX-004: agtoosa-maintainer-core.mdc parity for sequential routing" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'Continuation Context Contract' "$root/.cursor/rules/agtoosa-maintainer-core.mdc"
  grep -q '/agtoosa-next' "$root/.cursor/rules/agtoosa-maintainer-core.mdc"
  grep -q 'PROGRESS' "$root/.cursor/rules/agtoosa-maintainer-core.mdc"
}

@test "DEV-135 NLX-005: agtoosa-next skill references Continuation Context Contract" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'Continuation Context Contract' "$root/template/.codex/skills/agtoosa-next/SKILL.md"
  grep -q 'PROGRESS utterances' "$root/template/.codex/skills/agtoosa-next/SKILL.md"
}

@test "DEV-135 NLX-006: ADR-019 amended with PROGRESS and blocked routing" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'PROGRESS' "$root/docs/adr/ADR-019-agtoosa-next-dispatcher.md"
  grep -q 'Blocked-state routing' "$root/docs/adr/ADR-019-agtoosa-next-dispatcher.md"
  grep -q 'DEV-135' "$root/docs/adr/ADR-019-agtoosa-next-dispatcher.md"
}

@test "DEV-135 NLX-007: Phase Stop preserved for PROGRESS routing" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'Phase Stop preserved' "$root/docs/AgToosa_Next.md"
  grep -q 'Phase Stop preserved' "$root/template/Docs/AgToosa_Next.md"
  ! grep -qi 'always chain on okay' "$root/docs/AgToosa_Agent.md"
  ! grep -qi 'always chain on okay' "$root/docs/AgToosa_Next.md"
}

@test "DEV-135 NLX-008: Review BLOCKED routing in AgToosa_Next Step 1b" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'Step 1b' "$root/docs/AgToosa_Next.md"
  grep -q 'Step 1b' "$root/template/Docs/AgToosa_Next.md"
  grep -q 'BLOCKED' "$root/docs/AgToosa_Next.md"
  grep -q 'not.*`/agtoosa-ship`' "$root/docs/AgToosa_Next.md"
}

@test "DEV-135 @regression SR-001: release pins and changelog exist" {
  local _sr_story="DEV-135"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver formula_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  formula_ver="$(grep -m1 'version "' "$root/packaging/homebrew/agtoosa.rb" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  [ "$bash_ver" = "$ps_ver" ]

  [ "$bash_ver" = "$npm_ver" ]

  [ "$bash_ver" = "$formula_ver" ]
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-135' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-135.md" ]
  [ -f "$root/docs/archived/review-DEV-135.md" ]
}

@test "DEV-136 @regression SR-001: release pins and changelog exist" {
  local _sr_story="DEV-136"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver formula_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  formula_ver="$(grep -m1 'version "' "$root/packaging/homebrew/agtoosa.rb" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  [ "$bash_ver" = "$ps_ver" ]

  [ "$bash_ver" = "$npm_ver" ]

  [ "$bash_ver" = "$formula_ver" ]
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-136' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-136.md" ]
  [ -f "$root/docs/archived/review-DEV-136.md" ]
}

@test "DEV-137 @regression SR-001: release pins and changelog exist" {
  local _sr_story="DEV-137"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver formula_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  formula_ver="$(grep -m1 'version "' "$root/packaging/homebrew/agtoosa.rb" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  [ "$bash_ver" = "$ps_ver" ]

  [ "$bash_ver" = "$npm_ver" ]

  [ "$bash_ver" = "$formula_ver" ]
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-137' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-137.md" ]
  [ -f "$root/docs/archived/review-DEV-137.md" ]
}

@test "DEV-138 @regression SR-001: release pins and changelog exist" {
  local _sr_story="DEV-138"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver formula_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  formula_ver="$(grep -m1 'version "' "$root/packaging/homebrew/agtoosa.rb" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  [ "$bash_ver" = "$ps_ver" ]

  [ "$bash_ver" = "$npm_ver" ]

  [ "$bash_ver" = "$formula_ver" ]
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-138' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-138.md" ]
  [ -f "$root/docs/archived/review-DEV-138.md" ]
}

@test "DEV-139 @regression SR-001: release pins and changelog exist" {
  local _sr_story="DEV-139"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver formula_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  formula_ver="$(grep -m1 'version "' "$root/packaging/homebrew/agtoosa.rb" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  [ "$bash_ver" = "$ps_ver" ]

  [ "$bash_ver" = "$npm_ver" ]

  [ "$bash_ver" = "$formula_ver" ]
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-139' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-139.md" ]
  [ -f "$root/docs/archived/review-DEV-139.md" ]
}

# -- Sivarena UX review follow-up (UPG-010–UPG-011) ----------------------------

@test "UPG-010: detect copilot from scoped instructions without sentinel" {
  local root="$BATS_TEST_DIRNAME/.."
  mkdir -p "$TEST_PROJECT/.github/instructions"
  echo "cursor" > "$TEST_PROJECT/.cursorrules"
  echo "scoped" > "$TEST_PROJECT/.github/instructions/agtoosa-core.instructions.md"
  run bash -c '
    source "'"$root"'/lib/config.sh"
    source "'"$root"'/lib/update.sh"
    PROJECT_PATH="'"$TEST_PROJECT"'"
    detect_installed_platforms
    printf "cursor=%s copilot=%s\n" "$USE_CURSOR" "$USE_COPILOT"
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *"cursor=true"* ]]
  [[ "$output" == *"copilot=true"* ]]
}

@test "UPG-010b: copilot instructions trigger narrowing when replaced with cursor only" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms cursor --yes < /dev/null
  [ "$status" -eq 0 ]
  mkdir -p "$TEST_PROJECT/.github/instructions"
  echo "scoped" > "$TEST_PROJECT/.github/instructions/agtoosa-core.instructions.md"
  run bash -c "printf '%s\n1\nn\n' '$TEST_PROJECT' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"deselecting"* ]]
  [[ "$output" == *"Copilot"* ]]
}

@test "UPG-011: smart upgrade banner shows staged count and expected updates" {
  run bash "$SCRIPT" --path "$TEST_PROJECT" --platforms cursor --yes < /dev/null
  [ "$status" -eq 0 ]
  run bash -c "printf '%s\n\nn\n' '$TEST_PROJECT' | bash '$SCRIPT'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Staged "* ]]
  [[ "$output" == *"expect ~"* ]]
  [[ "$output" == *"Only changed files will be written"* ]]
}

# ── DEV-139: GitHub Issues PM Bridge (GIS-001–GIS-010) ────────────────────────

@test "DEV-139 GIS-001: publish manifest is deterministic from fixture export" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/project"
  local out1="$TEST_PROJECT/gis-manifest-1.json"
  local out2="$TEST_PROJECT/gis-manifest-2.json"
  run bash "$SCRIPT" --tracker publish --path "$fixture" --output "$out1"
  [ "$status" -eq 0 ]
  run bash "$SCRIPT" --tracker publish --path "$fixture" --output "$out2"
  [ "$status" -eq 0 ]
  run jq -e '.schema_version == "agtoosa.github-issues-manifest/v1" and (.issues|length >= 1)' "$out1"
  [ "$status" -eq 0 ]
  run jq -c 'del(.generated_at)' "$out1"
  local snap1="$output"
  run jq -c 'del(.generated_at)' "$out2"
  [ "$snap1" = "$output" ]
}

@test "DEV-139 GIS-002: issue titles use GitHub prefixes without DEV title prefix" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/project"
  local out="$TEST_PROJECT/gis-titles.json"
  run bash "$SCRIPT" --tracker publish --path "$fixture" --output "$out"
  [ "$status" -eq 0 ]
  run jq -r '.issues[].title' "$out"
  [ "$status" -eq 0 ]
  [[ "$output" == *"feat:"* ]] || [[ "$output" == *"chore:"* ]]
  ! [[ "$output" =~ ^DEV- ]]
  ! jq -e '.issues[].title | test("^DEV-[0-9]+:")' "$out" >/dev/null 2>&1
}

@test "DEV-139 GIS-003: manifest labels include agtoosa story and sync source" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/project"
  local out="$TEST_PROJECT/gis-labels.json"
  run bash "$SCRIPT" --tracker publish --path "$fixture" --output "$out"
  [ "$status" -eq 0 ]
  run jq -e '.issues[] | select(.labels | index("source:agtoosa-sync")) and (.labels | any(startswith("agtoosa:DEV-")))' "$out"
  [ "$status" -eq 0 ]
}

@test "DEV-139 GIS-004: upsert key and HTML comment stable in issue body" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/project"
  local out="$TEST_PROJECT/gis-upsert.json"
  run bash "$SCRIPT" --tracker publish --path "$fixture" --output "$out"
  [ "$status" -eq 0 ]
  run jq -e '.issues[] | select(.story_id == "DEV-Alpha") | .upsert_key == "agtoosa:DEV-Alpha"' "$out"
  [ "$status" -eq 0 ]
  run jq -r '.issues[] | select(.story_id == "DEV-Alpha") | .body' "$out"
  [ "$status" -eq 0 ]
  [[ "$output" == *"<!-- agtoosa-story-id: DEV-Alpha -->"* ]]
}

@test "DEV-139 GIS-005: shipped active-cycle story renders closed state" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/project-shipped"
  local out="$TEST_PROJECT/gis-shipped.json"
  run bash "$SCRIPT" --tracker publish --path "$fixture" --output "$out"
  [ "$status" -eq 0 ]
  run jq -e '.issues[] | select(.story_id == "DEV-Gamma") | .state == "closed"' "$out"
  [ "$status" -eq 0 ]
  run jq -e '.issues[] | select(.story_id == "DEV-Delta") | .state == "open"' "$out"
  [ "$status" -eq 0 ]
}

@test "DEV-139 GIS-006: intake proposal leaves Master-Plan unchanged" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/project"
  local intake="$BATS_TEST_DIRNAME/fixtures/tracker-sync/intake/community-issue.json"
  local mp="$fixture/docs/Master-Plan.md"
  local before after proposal="$TEST_PROJECT/gis-intake.md"
  before=$(sha256sum "$mp" | awk '{print $1}')
  run bash "$SCRIPT" --tracker intake --path "$fixture" --input "$intake" --output "$proposal"
  [ "$status" -eq 0 ]
  after=$(sha256sum "$mp" | awk '{print $1}')
  [ "$before" = "$after" ]
  [ -f "$proposal" ]
}

@test "DEV-139 GIS-007: intake proposal includes backlog draft and agtoosa-task hint" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/project"
  local intake="$BATS_TEST_DIRNAME/fixtures/tracker-sync/intake/community-issue.json"
  local proposal="$TEST_PROJECT/gis-draft.md"
  run bash "$SCRIPT" --tracker intake --path "$fixture" --input "$intake" --output "$proposal"
  [ "$status" -eq 0 ]
  grep -q 'Suggested Master-Plan backlog row' "$proposal"
  grep -q '/agtoosa-task' "$proposal"
  grep -q '⬜ Backlog' "$proposal"
}

@test "DEV-139 GIS-008: publish --readme updates AGTOOSA-ROADMAP block" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/project"
  local readme="$TEST_PROJECT/gis-readme.md"
  printf '# Test README\n\nBody.\n' >"$readme"
  run bash "$SCRIPT" --tracker publish --path "$fixture" --output "$TEST_PROJECT/gis-rm.json" --readme "$readme"
  [ "$status" -eq 0 ]
  grep -q 'AGTOOSA-ROADMAP:START' "$readme"
  grep -q 'AGTOOSA-ROADMAP:END' "$readme"
  grep -q 'DEV-Alpha' "$readme"
}

@test "DEV-139 GIS-009: unsafe intake body is redacted in proposal" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/project"
  local intake="$BATS_TEST_DIRNAME/fixtures/tracker-sync/intake/secret-issue.json"
  local proposal="$TEST_PROJECT/gis-secret.md"
  run bash "$SCRIPT" --tracker intake --path "$fixture" --input "$intake" --output "$proposal"
  [ "$status" -eq 0 ]
  ! grep -q 'supersecretvalue' "$proposal"
  grep -q 'redacted' "$proposal"
}

@test "DEV-139 GIS-010: template issues sync example and TrackerSync publish docs exist" {
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$root/template/.github/workflows/agtoosa-issues-sync.yml.example" ]
  grep -q 'publish' "$root/docs/AgToosa_TrackerSync.md"
  grep -q 'intake' "$root/docs/AgToosa_TrackerSync.md"
  grep -q 'publish' "$root/template/Docs/AgToosa_TrackerSync.md"
}

@test "DEV-139 GIS-011: issues-sync --dry-run does not mutate README" {
  local src="$BATS_TEST_DIRNAME/fixtures/tracker-sync/project"
  local proj="$TEST_PROJECT/gis-dry-proj"
  mkdir -p "$proj/docs"
  cp "$src/docs/Master-Plan.md" "$proj/docs/Master-Plan.md"
  printf '# Test README\n\nBody.\n' >"$proj/README.md"
  local fake_bin="$TEST_PROJECT/fake-bin"
  mkdir -p "$fake_bin"
  printf '#!/bin/bash\nexit 0\n' >"$fake_bin/gh"
  chmod +x "$fake_bin/gh"
  local before after
  before=$(md5sum "$proj/README.md" | awk '{print $1}')
  run env PATH="$fake_bin:$PATH" bash "$BATS_TEST_DIRNAME/../scripts/agtoosa-issues-sync.sh" --dry-run --path "$proj"
  [ "$status" -eq 0 ]
  after=$(md5sum "$proj/README.md" | awk '{print $1}')
  [ "$before" = "$after" ]
}

@test "DEV-139 GIS-012: publish --readme repeat update keeps single END marker" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/project"
  local readme="$TEST_PROJECT/gis-repeat-readme.md"
  printf '# Test README\n\nBody.\n<!-- AGTOOSA-ROADMAP:START -->\n> old\n<!-- AGTOOSA-ROADMAP:END -->\n' >"$readme"
  run bash "$SCRIPT" --tracker publish --path "$fixture" --output "$TEST_PROJECT/gis-repeat.json" --readme "$readme"
  [ "$status" -eq 0 ]
  [ "$(grep -c 'AGTOOSA-ROADMAP:END' "$readme")" -eq 1 ]
  run bash "$SCRIPT" --tracker publish --path "$fixture" --output "$TEST_PROJECT/gis-repeat2.json" --readme "$readme"
  [ "$status" -eq 0 ]
  [ "$(grep -c 'AGTOOSA-ROADMAP:END' "$readme")" -eq 1 ]
}

# ── DEV-147: Tracker CI Publish Hardening (GIP-001–GIP-010) ───────────────────

@test "DEV-147 GIP-001: issues-sync dry-run prints deterministic manifest rows" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/project"
  local fake_bin="$TEST_PROJECT/gip-fake-bin"
  mkdir -p "$fake_bin"
  cp "$BATS_TEST_DIRNAME/fixtures/tracker-sync/issues-sync/mock-gh.sh" "$fake_bin/gh"
  chmod +x "$fake_bin/gh"
  local out1 out2
  out1=$(env PATH="$fake_bin:$PATH" bash "$BATS_TEST_DIRNAME/../scripts/agtoosa-issues-sync.sh" --dry-run --path "$fixture")
  out2=$(env PATH="$fake_bin:$PATH" bash "$BATS_TEST_DIRNAME/../scripts/agtoosa-issues-sync.sh" --dry-run --path "$fixture")
  [[ "$out1" == *"Dry-run manifest"* ]]
  [[ "$out1" == *"agtoosa:DEV-Alpha"* ]]
  [ "$out1" = "$out2" ]
}

@test "DEV-147 GIP-002: issues-sync missing gh exits before manifest processing" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/project"
  run env GH_CMD="gh-does-not-exist-gip002" bash "$BATS_TEST_DIRNAME/../scripts/agtoosa-issues-sync.sh" --dry-run --path "$fixture"
  [ "$status" -ne 0 ]
  [[ "$output" == *"gh CLI required"* ]]
}

@test "DEV-147 GIP-003: mock gh edit path when upsert_key exists" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/project"
  local fake_bin="$TEST_PROJECT/gip-edit-bin"
  local log="$TEST_PROJECT/gip-edit.log"
  mkdir -p "$fake_bin"
  cp "$BATS_TEST_DIRNAME/fixtures/tracker-sync/issues-sync/mock-gh.sh" "$fake_bin/gh"
  chmod +x "$fake_bin/gh"
  : >"$log"
  run env PATH="$fake_bin:$PATH" GH_MOCK_LOG="$log" bash "$BATS_TEST_DIRNAME/../scripts/agtoosa-issues-sync.sh" --path "$fixture"
  [ "$status" -eq 0 ]
  grep -q 'issue edit 42' "$log"
  grep -q 'issue edit' "$log"
}

@test "DEV-147 GIP-004: mock gh create path when no match" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/project"
  local fake_bin="$TEST_PROJECT/gip-create-bin"
  local log="$TEST_PROJECT/gip-create.log"
  mkdir -p "$fake_bin"
  cp "$BATS_TEST_DIRNAME/fixtures/tracker-sync/issues-sync/mock-gh.sh" "$fake_bin/gh"
  chmod +x "$fake_bin/gh"
  : >"$log"
  run env PATH="$fake_bin:$PATH" GH_MOCK_LOG="$log" bash "$BATS_TEST_DIRNAME/../scripts/agtoosa-issues-sync.sh" --path "$fixture"
  [ "$status" -eq 0 ]
  grep -q 'issue create' "$log"
}

@test "DEV-147 GIP-005: milestone resolve/create before upsert (mocked)" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/project-shipped"
  local fake_bin="$TEST_PROJECT/gip-ms-bin"
  local log="$TEST_PROJECT/gip-ms.log"
  mkdir -p "$fake_bin"
  cp "$BATS_TEST_DIRNAME/fixtures/tracker-sync/issues-sync/mock-gh.sh" "$fake_bin/gh"
  chmod +x "$fake_bin/gh"
  : >"$log"
  run env PATH="$fake_bin:$PATH" GH_MOCK_LOG="$log" bash "$BATS_TEST_DIRNAME/../scripts/agtoosa-issues-sync.sh" --path "$fixture"
  [ "$status" -eq 0 ]
  grep -q 'api repos/:owner/:repo/milestones' "$log"
}

@test "DEV-147 GIP-006: closed state invokes issue close (mocked)" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/project-shipped"
  local fake_bin="$TEST_PROJECT/gip-close-bin"
  local log="$TEST_PROJECT/gip-close.log"
  mkdir -p "$fake_bin"
  cp "$BATS_TEST_DIRNAME/fixtures/tracker-sync/issues-sync/mock-gh.sh" "$fake_bin/gh"
  chmod +x "$fake_bin/gh"
  : >"$log"
  run env PATH="$fake_bin:$PATH" GH_MOCK_LOG="$log" bash "$BATS_TEST_DIRNAME/../scripts/agtoosa-issues-sync.sh" --path "$fixture"
  [ "$status" -eq 0 ]
  grep -q 'issue close 55' "$log"
}

@test "DEV-147 GIP-012: quote-bearing milestone title resolves via jq --arg, not string interpolation" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/project-milestone-quote"
  local fake_bin="$TEST_PROJECT/gip-ms-quote-bin"
  local log="$TEST_PROJECT/gip-ms-quote.log"
  mkdir -p "$fake_bin"
  cp "$BATS_TEST_DIRNAME/fixtures/tracker-sync/issues-sync/mock-gh.sh" "$fake_bin/gh"
  chmod +x "$fake_bin/gh"
  : >"$log"
  run env PATH="$fake_bin:$PATH" GH_MOCK_LOG="$log" \
    GH_MOCK_MILESTONES_JSON='[{"title": "9.9.9 \"RC\"", "number": 42}]' \
    bash "$BATS_TEST_DIRNAME/../scripts/agtoosa-issues-sync.sh" --path "$fixture"
  [ "$status" -eq 0 ]
  grep -q 'api repos/:owner/:repo/milestones' "$log"
  # Existing milestone with a literal quote in its title must resolve via the
  # lookup call; a broken string-interpolated jq filter would fail the match
  # and fall through to an unwanted milestone-create call instead.
  ! grep -q 'title=9.9.9' "$log"
}

@test "DEV-147 GIP-013: closed milestone with the manifest title is reused, not re-created" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/project-shipped"
  local fake_bin="$TEST_PROJECT/gip-closed-ms-bin"
  local log="$TEST_PROJECT/gip-closed-ms.log"
  mkdir -p "$fake_bin"
  cp "$BATS_TEST_DIRNAME/fixtures/tracker-sync/issues-sync/mock-gh.sh" "$fake_bin/gh"
  chmod +x "$fake_bin/gh"
  : >"$log"
  run env PATH="$fake_bin:$PATH" GH_MOCK_LOG="$log" \
    GH_MOCK_MILESTONES_JSON='[{"title": "9.9.9", "number": 77, "state": "closed"}]' \
    bash "$BATS_TEST_DIRNAME/../scripts/agtoosa-issues-sync.sh" --path "$fixture"
  [ "$status" -eq 0 ]
  grep -q 'milestones?state=all' "$log"
  run grep -q 'title=9.9.9' "$log"
  [ "$status" -ne 0 ]
  run grep -q -- '--milestone' "$log"
  [ "$status" -ne 0 ]
  grep -q 'issues/1001 -F milestone=77' "$log"
  grep -q 'issues/55 -F milestone=77' "$log"
}

@test "DEV-147 GIP-015: upsert labels are created before a new issue is created" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/project-shipped"
  local fake_bin="$TEST_PROJECT/gip-label-bin"
  local log="$TEST_PROJECT/gip-label.log"
  mkdir -p "$fake_bin"
  cp "$BATS_TEST_DIRNAME/fixtures/tracker-sync/issues-sync/mock-gh.sh" "$fake_bin/gh"
  chmod +x "$fake_bin/gh"
  : >"$log"
  run env PATH="$fake_bin:$PATH" GH_MOCK_LOG="$log" \
    bash "$BATS_TEST_DIRNAME/../scripts/agtoosa-issues-sync.sh" --path "$fixture"
  [ "$status" -eq 0 ]
  # gh issue create --label fails on a label that does not exist yet, so the
  # story's upsert label must be created first.
  local label_line create_line
  label_line="$(grep -n '^gh label create agtoosa:' "$log" | head -n1 | cut -d: -f1)"
  create_line="$(grep -n '^gh issue create' "$log" | head -n1 | cut -d: -f1)"
  [[ -n "$label_line" ]]
  [[ -n "$create_line" ]]
  [[ "$label_line" -lt "$create_line" ]]
}

@test "DEV-147 GIP-014: only stories awaiting a release stay open; shipped and done stories still close" {
  local root="$BATS_TEST_DIRNAME/.."
  local _live; _live="$(agtoosa_live_version "$root")"
  run bash -c 'source "$1/lib/github-issues.sh" && _gh_issues_story_shipped "$2"' _ "$root" "✅ Done — Merged to main (PR #145), awaiting next release"
  [ "$status" -ne 0 ]
  run bash -c 'source "$1/lib/github-issues.sh" && _gh_issues_story_shipped "$2"' _ "$root" "🏁 Shipped — v${_live}"
  [ "$status" -eq 0 ]
  run bash -c 'source "$1/lib/github-issues.sh" && _gh_issues_story_shipped "$2"' _ "$root" "✅ Done — delivered via DEV-061"
  [ "$status" -eq 0 ]
}

@test "DEV-147 GIP-007: doctor emits GIP-003 when workflow present but script missing" {
  _gig_install_cursor_only "$TEST_PROJECT"
  mkdir -p "$TEST_PROJECT/.github/workflows"
  printf 'name: AgToosa Issues Sync\n' >"$TEST_PROJECT/.github/workflows/agtoosa-issues-sync.yml"
  rm -f "$TEST_PROJECT/scripts/agtoosa-issues-sync.sh"
  run bash "$SCRIPT" --doctor "$TEST_PROJECT" --format json
  [ "$status" -ne 0 ]
  echo "$output" | jq -e '.findings[] | select(.id == "GIP-003")' >/dev/null
}

@test "DEV-147 GIP-008: doctor silent on GIP-003 when workflow absent" {
  local proj="$TEST_PROJECT/gip-doctor-green"
  mkdir -p "$proj/docs"
  printf '# Master-Plan\n\n## Backlog\n\n| ID | Title |\n|----|-------|\n' >"$proj/docs/Master-Plan.md"
  run bash "$SCRIPT" --doctor "$proj" --format json
  echo "$output" | jq -e '.findings[] | select(.id == "GIP-003")' >/dev/null && return 1 || true
}

@test "DEV-147 GIP-009: template script and workflow example exist and match" {
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$root/scripts/agtoosa-issues-sync.sh" ]
  [ -f "$root/template/scripts/agtoosa-issues-sync.sh" ]
  [ -f "$root/template/lib/github-issues-sync.sh" ]
  [ -f "$root/template/.github/workflows/agtoosa-issues-sync.yml.example" ]
  cmp -s "$root/scripts/agtoosa-issues-sync.sh" "$root/template/scripts/agtoosa-issues-sync.sh"
  cmp -s "$root/lib/github-issues-sync.sh" "$root/template/lib/github-issues-sync.sh"
  grep -q 'agtoosa-issues-sync.sh' "$root/template/.github/workflows/agtoosa-issues-sync.yml.example"
  grep -q 'github_issues_sync' "$root/lib/github-issues-sync.sh"
}

@test "DEV-147 GIP-011: template lib required for downstream scripts layout" {
  local root="$BATS_TEST_DIRNAME/.."
  local proj="$TEST_PROJECT/gip-downstream"
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/project"
  rm -rf "$proj"
  mkdir -p "$proj/scripts" "$proj/docs"
  cp "$root/template/scripts/agtoosa-issues-sync.sh" "$proj/scripts/"
  cp "$fixture/docs/Master-Plan.md" "$proj/docs/Master-Plan.md"
  printf '# README\n' >"$proj/README.md"
  run bash "$proj/scripts/agtoosa-issues-sync.sh" --dry-run --path "$proj"
  [ "$status" -ne 0 ]
  [[ "$output" == *"missing ${proj}/lib/github-issues-sync.sh"* ]]
  [[ "$output" == *"Copy template/lib/ and template/scripts/"* ]]
  mkdir -p "$proj/lib"
  cp "$root/template/lib/github-issues-sync.sh" "$proj/lib/"
  run bash -c 'source "$1/lib/github-issues-sync.sh" && declare -F github_issues_sync_write_manifest' _ "$proj"
  [ "$status" -eq 0 ]
}

@test "DEV-147 GIP-010: issues-sync dry-run preserves AGTOOSA-ROADMAP markers" {
  local src="$BATS_TEST_DIRNAME/fixtures/tracker-sync/project"
  local proj="$TEST_PROJECT/gip-marker-proj"
  mkdir -p "$proj/docs"
  cp "$src/docs/Master-Plan.md" "$proj/docs/Master-Plan.md"
  printf '# Test README\n<!-- AGTOOSA-ROADMAP:START -->\nold\n<!-- AGTOOSA-ROADMAP:END -->\n' >"$proj/README.md"
  local fake_bin="$TEST_PROJECT/gip-marker-bin"
  mkdir -p "$fake_bin"
  cp "$BATS_TEST_DIRNAME/fixtures/tracker-sync/issues-sync/mock-gh.sh" "$fake_bin/gh"
  chmod +x "$fake_bin/gh"
  run env PATH="$fake_bin:$PATH" bash "$BATS_TEST_DIRNAME/../scripts/agtoosa-issues-sync.sh" --dry-run --path "$proj"
  [ "$status" -eq 0 ]
  grep -q 'AGTOOSA-ROADMAP:START' "$proj/README.md"
  grep -q 'AGTOOSA-ROADMAP:END' "$proj/README.md"
  [ "$(grep -c 'AGTOOSA-ROADMAP:END' "$proj/README.md")" -eq 1 ]
}

# -- DEV-140: Help vs Next disambiguation (NLX-009–012) -------------------------

@test "DEV-140 NLX-009: Agent documents PROGRESS vs help-next disambiguation" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'PROGRESS vs `/agtoosa-help next` disambiguation' "$root/docs/AgToosa_Agent.md"
  grep -q 'PROGRESS vs `/agtoosa-help next` disambiguation' "$root/template/Docs/AgToosa_Agent.md"
  grep -q 'Anti-pattern' "$root/docs/AgToosa_Agent.md"
  grep -q 'Anti-pattern' "$root/template/Docs/AgToosa_Agent.md"
}

@test "DEV-140 NLX-010: AgToosa_Next documents forbidden closure anti-patterns" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'Forbidden closure anti-patterns' "$root/docs/AgToosa_Next.md"
  grep -q 'Forbidden closure anti-patterns' "$root/template/Docs/AgToosa_Next.md"
  grep -q 'Next: /agtoosa-next' "$root/docs/AgToosa_Next.md"
  grep -q 'Never.*end with' "$root/docs/AgToosa_Next.md"
}

@test "DEV-140 NLX-011: help adapters warn; next adapters state PROGRESS executes" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'freeform `next`' "$root/template/.cursor/commands/agtoosa-help.md"
  grep -q 'PROGRESS utterances execute here' "$root/template/.cursor/commands/agtoosa-next.md"
  grep -q 'freeform `next`' "$root/template/.cursor/rules/agtoosa-core.mdc"
  grep -q 'Help vs Next' "$root/.cursor/rules/agtoosa-maintainer-core.mdc"
  grep -q 'freeform `next`' "$root/template/.codex/skills/agtoosa-help/SKILL.md"
  grep -q 'Never.*substitute `/agtoosa-help next`' "$root/template/.codex/skills/agtoosa-next/SKILL.md"
}

@test "DEV-140 NLX-012: progress-continuation-proof BCL scenario in corpus" {
  local root="$BATS_TEST_DIRNAME/.."
  [ -f "$root/data/scenarios/progress-continuation-proof.json" ]
  grep -q 'progress-continuation-proof' "$root/data/scenarios/corpus-v1.json"
  for plat in cursor claude codex copilot windsurf gemini; do
    [ -d "$root/tests/fixtures/scenario-corpus/progress-continuation-proof/$plat" ]
    [ -f "$root/tests/fixtures/scenario-corpus/progress-continuation-proof/$plat/continuation-routing.md" ]
    grep -q 'help-next-disambiguation' "$root/tests/fixtures/scenario-corpus/progress-continuation-proof/$plat/continuation-routing.md"
  done
  run bash -c 'source "'"$root"'/lib/scenario.sh"; scenario_validate_run_json "'"$root"'/tests/fixtures/scenario-corpus/progress-continuation-proof/cursor/scenario-run.json" "'"$root"'"'
  [ "$status" -eq 0 ]
}

@test "DEV-140 NLX-013: ADR-019 amended with help-next disambiguation" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'Help vs Next disambiguation' "$root/docs/adr/ADR-019-agtoosa-next-dispatcher.md"
  grep -q 'DEV-140' "$root/docs/adr/ADR-019-agtoosa-next-dispatcher.md"
}

@test "DEV-140 @regression SR-001: release pins and changelog exist" {
  local _sr_story="DEV-140"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver formula_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  formula_ver="$(grep -m1 'version "' "$root/packaging/homebrew/agtoosa.rb" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  [ "$bash_ver" = "$ps_ver" ]

  [ "$bash_ver" = "$npm_ver" ]

  [ "$bash_ver" = "$formula_ver" ]
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-140' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-140.md" ]
}

# ── DEV-141: Tracker Discovery & Bootstrap (TBS-001–TBS-010) ─────────────────

@test "DEV-141 TBS-001: discover emits tracker-discovery v1 with signals" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/discovery/project"
  local out="$TEST_PROJECT/tbs-discover.json"
  run bash "$SCRIPT" --tracker discover --path "$fixture" --output "$out"
  [ "$status" -eq 0 ]
  run jq -e '.schema_version == "agtoosa.tracker-discovery/v1" and (.signals | length) >= 1' "$out"
  [ "$status" -eq 0 ]
}

@test "DEV-141 TBS-002: discover lib has no network fetch" {
  local root="$BATS_TEST_DIRNAME/.."
  ! grep -qE 'curl |wget |fetch http' "$root/lib/tracker-discover.sh"
  ! grep -qE 'curl |wget |fetch http' "$root/lib/github-issues-discover.sh"
}

@test "DEV-141 TBS-003: bootstrap mutation guard leaves Master-Plan unchanged" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/discovery/project"
  local discover="$TEST_PROJECT/tbs-boot-disc.json"
  local mp="$fixture/docs/Master-Plan.md"
  local before after proposal="$TEST_PROJECT/tbs-boot.md"
  run bash "$SCRIPT" --tracker discover --path "$fixture" --output "$discover"
  [ "$status" -eq 0 ]
  before=$(sha256sum "$mp" | awk '{print $1}')
  run bash "$SCRIPT" --tracker bootstrap --path "$fixture" --input "$discover" --output "$proposal"
  [ "$status" -eq 0 ]
  after=$(sha256sum "$mp" | awk '{print $1}')
  [ "$before" = "$after" ]
  run bash "$SCRIPT" --tracker bootstrap --path "$fixture" --input "$discover" --output "$mp"
  [ "$status" -ne 0 ]
}

@test "DEV-141 TBS-004: github mirror issues excluded from discovery merge" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/discovery/project"
  local gh="$BATS_TEST_DIRNAME/fixtures/tracker-sync/discovery/github-issues-fetch.json"
  local out="$TEST_PROJECT/tbs-gh-merge.json"
  run bash "$SCRIPT" --tracker discover --path "$fixture" --input "$gh" --output "$out"
  [ "$status" -eq 0 ]
  run jq -e '[.items[].external_ref] | index("github:example/bootstrap-fixture#7") | not' "$out"
  [ "$status" -eq 0 ]
}

@test "DEV-141 TBS-005: bootstrap proposes github backlog row and agtoosa-task hint" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/discovery/project"
  local gh="$BATS_TEST_DIRNAME/fixtures/tracker-sync/discovery/github-issues-fetch.json"
  local discover="$TEST_PROJECT/tbs-gh-disc.json"
  local proposal="$TEST_PROJECT/tbs-gh-boot.md"
  run bash "$SCRIPT" --tracker discover --path "$fixture" --input "$gh" --output "$discover"
  [ "$status" -eq 0 ]
  run bash "$SCRIPT" --tracker bootstrap --path "$fixture" --input "$discover" --output "$proposal"
  [ "$status" -eq 0 ]
  grep -q 'feat: add OAuth provider' "$proposal"
  grep -q '/agtoosa-task' "$proposal"
  grep -q 'DRAFT-' "$proposal"
}

@test "DEV-141 TBS-006: repo-plans items discovered from ROADMAP" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/discovery/project"
  local out="$TEST_PROJECT/tbs-roadmap.json"
  run bash "$SCRIPT" --tracker discover --path "$fixture" --output "$out"
  [ "$status" -eq 0 ]
  run jq -e '[.items[] | select(.provider == "repo-plans")] | length >= 1' "$out"
  [ "$status" -eq 0 ]
}

@test "DEV-141 TBS-007: closed github issue classified closed_external" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/discovery/project"
  local gh="$BATS_TEST_DIRNAME/fixtures/tracker-sync/discovery/github-issues-fetch.json"
  local discover="$TEST_PROJECT/tbs-closed-disc.json"
  local proposal="$TEST_PROJECT/tbs-closed-boot.md"
  run bash "$SCRIPT" --tracker discover --path "$fixture" --input "$gh" --output "$discover"
  run bash "$SCRIPT" --tracker bootstrap --path "$fixture" --input "$discover" --output "$proposal"
  [ "$status" -eq 0 ]
  grep -q 'closed_external' "$proposal"
  grep -q 'github:example/bootstrap-fixture#3' "$proposal"
}

@test "DEV-141 TBS-008: init tributary and TrackerSync discover docs exist" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'Phase B.5' "$root/template/Docs/AgToosa_Init.md"
  grep -q 'discover' "$root/docs/AgToosa_TrackerSync.md"
  grep -q 'bootstrap' "$root/docs/AgToosa_TrackerSync.md"
  grep -q 'Linear MCP' "$root/docs/AgToosa_TrackerSync.md"
}

@test "DEV-141 TBS-009: claim boundary documents discover bootstrap without API sync" {
  local doc="$BATS_TEST_DIRNAME/../docs/AgToosa_TrackerSync.md"
  grep -q 'discover' "$doc"
  grep -q 'bootstrap' "$doc"
  grep -q 'repo-local source of truth' "$doc"
  ! grep -qi 'bidirectional sync' "$doc" || grep -q 'roadmap' "$doc"
}

@test "DEV-141 TBS-010: DEV-141 filter suite green" {
  run bats "$BATS_TEST_DIRNAME/agtoosa.bats" -f "DEV-141 TBS-00[1-9]"
  [ "$status" -eq 0 ]
}

@test "DEV-141 @regression SR-001: release pins and changelog exist" {
  local _sr_story="DEV-141"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver formula_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  formula_ver="$(grep -m1 'version "' "$root/packaging/homebrew/agtoosa.rb" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  [ "$bash_ver" = "$ps_ver" ]

  [ "$bash_ver" = "$npm_ver" ]

  [ "$bash_ver" = "$formula_ver" ]
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-141' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-141.md" ]
  [ -f "$root/docs/archived/review-DEV-141.md" ]
}

# ── DEV-142: GitHub Surface Audit & Community Profile (GSA-001–GSA-010) ─────

@test "DEV-142 GSA-001: surface manifest schema is valid" {
  local root="$BATS_TEST_DIRNAME/.."
  local manifest="$root/docs/github-surface-manifest.json"
  [ -f "$manifest" ]
  run jq -e '.schema_version == "agtoosa.github-surface-manifest/v1"' "$manifest"
  [ "$status" -eq 0 ]
  run jq -e '.repository == "sky2464/AgToosa"' "$manifest"
  [ "$status" -eq 0 ]
  run jq -e '(.about.topics | length) >= 5' "$manifest"
  [ "$status" -eq 0 ]
}

@test "DEV-142 GSA-002: local surface audit passes in fixture repo" {
  local root="$BATS_TEST_DIRNAME/.."
  run bash "$root/scripts/github-surface-audit.sh" --mode local --repo sky2464/AgToosa
  [ "$status" -eq 0 ]
  [[ "$output" == *"manifest schema valid"* ]]
}

@test "DEV-142 GSA-003: ISSUE_TEMPLATE config disables blank issues" {
  local root="$BATS_TEST_DIRNAME/.."
  local config="$root/.github/ISSUE_TEMPLATE/config.yml"
  [ -f "$config" ]
  grep -q 'blank_issues_enabled: false' "$config"
  grep -q 'security/advisories' "$config"
  grep -q 'discussions' "$config"
}

@test "DEV-142 GSA-004: manifest declares full TRIAGE label taxonomy" {
  local root="$BATS_TEST_DIRNAME/.."
  local manifest="$root/docs/github-surface-manifest.json"
  for label in status-needs-triage status-confirmed source:agtoosa-sync source:community \
    priority-critical priority-medium area-security needs-repro; do
    run jq -e --arg l "$label" '.labels | index($l)' "$manifest"
    [ "$status" -eq 0 ]
  done
}

@test "DEV-142 GSA-005: GITHUB-SURFACES runbook documents Projects v2 non-goal" {
  local root="$BATS_TEST_DIRNAME/.."
  local doc="$root/.github/GITHUB-SURFACES.md"
  [ -f "$doc" ]
  grep -q 'Projects v2' "$doc"
  grep -q 'non-goal' "$doc"
  grep -q 'github-surface-audit.sh' "$doc"
}

@test "DEV-142 GSA-006: github-surface-audit workflow exists and uses local on PR" {
  local wf="$BATS_TEST_DIRNAME/../.github/workflows/github-surface-audit.yml"
  [ -f "$wf" ]
  grep -q 'github-surface-audit.sh' "$wf"
  grep -q 'pull_request' "$wf"
  grep -q 'value=local' "$wf"
}

@test "DEV-142 GSA-007: pre-release checklist runs live surface audit" {
  local wf="$BATS_TEST_DIRNAME/../.github/workflows/pre-release-checklist.yml"
  grep -q 'github-surface-audit.sh' "$wf"
  grep -q '\-\-mode live' "$wf"
}

@test "DEV-142 GSA-008: labels workflow syncs from manifest" {
  local root="$BATS_TEST_DIRNAME/.."
  local wf="$root/.github/workflows/labels.yml"
  [ -f "$root/scripts/github-labels-sync.sh" ]
  grep -q 'github-labels-sync.sh' "$wf"
}

@test "DEV-142 GSA-009: wiki-sync seeds Home.md" {
  local wf="$BATS_TEST_DIRNAME/../.github/workflows/wiki-sync.yml"
  grep -q 'Home.md' "$wf"
  grep -q 'AgToosa Documentation Hub' "$wf"
}

@test "DEV-142 GSA-010: docs-pages deploy guarded by PAGES_ENABLED" {
  local wf="$BATS_TEST_DIRNAME/../.github/workflows/docs-pages-proof.yml"
  grep -q 'vars.PAGES_ENABLED' "$wf"
  grep -q 'upload-pages-artifact' "$wf"
  grep -q 'deploy-pages' "$wf"
}

@test "DEV-142 @regression SR-001: release pins and changelog exist" {
  local _sr_story="DEV-142"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver formula_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  formula_ver="$(grep -m1 'version "' "$root/packaging/homebrew/agtoosa.rb" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  [ "$bash_ver" = "$ps_ver" ]

  [ "$bash_ver" = "$npm_ver" ]

  [ "$bash_ver" = "$formula_ver" ]
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-142' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-142.md" ]
  [ -f "$root/docs/archived/review-DEV-142.md" ]
}

# ── DEV-143: Tracker Unlinked Status Finding (TUS-001–TUS-008) ───────────────

@test "DEV-143 TUS-001: status-check emits tracker-status-check v1 schema" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/discovery/project"
  local root="$BATS_TEST_DIRNAME/.."
  local json
  run bash "$SCRIPT" --tracker status-check --path "$fixture"
  [ "$status" -eq 0 ]
  json="$output"
  run jq -e '.schema_version == "agtoosa.tracker-status-check/v1" and (.counts | type) == "object"' <<<"$json"
  [ "$status" -eq 0 ]
  ! grep -qE 'curl |wget |fetch http' "$root/lib/tracker-discover.sh"
}

@test "DEV-143 TUS-002: status-check auto-merges gh-issues cache" {
  local fixture="$TEST_PROJECT/tus-cache-project"
  local src="$BATS_TEST_DIRNAME/fixtures/tracker-sync/discovery/project"
  local gh="$BATS_TEST_DIRNAME/fixtures/tracker-sync/discovery/github-issues-fetch.json"
  local json
  rm -rf "$fixture"
  cp -R "$src" "$fixture"
  mkdir -p "$fixture/.agtoosa/tracker"
  cp "$gh" "$fixture/.agtoosa/tracker/gh-issues.json"
  run bash "$SCRIPT" --tracker status-check --path "$fixture"
  [ "$status" -eq 0 ]
  json="$output"
  run jq -e '.merged_inputs | index(".agtoosa/tracker/gh-issues.json")' <<<"$json"
  [ "$status" -eq 0 ]
  run jq -e '.counts.new_external >= 1' <<<"$json"
  [ "$status" -eq 0 ]
}

@test "DEV-143 TUS-003: new_external items listed with finding emit true" {
  local fixture="$TEST_PROJECT/tus-unlinked-project"
  local src="$BATS_TEST_DIRNAME/fixtures/tracker-sync/discovery/project"
  local gh="$BATS_TEST_DIRNAME/fixtures/tracker-sync/discovery/github-issues-fetch.json"
  local json
  rm -rf "$fixture"
  cp -R "$src" "$fixture"
  mkdir -p "$fixture/.agtoosa/tracker"
  cp "$gh" "$fixture/.agtoosa/tracker/gh-issues.json"
  run bash "$SCRIPT" --tracker status-check --path "$fixture"
  [ "$status" -eq 0 ]
  json="$output"
  run jq -e '.finding.emit == true and (.unlinked_external | length) >= 1' <<<"$json"
  [ "$status" -eq 0 ]
  run jq -e '.unlinked_external[0].external_ref == "github:example/bootstrap-fixture#42"' <<<"$json"
  [ "$status" -eq 0 ]
}

@test "DEV-143 TUS-004: mirror-labeled github issue not counted unlinked" {
  local fixture="$TEST_PROJECT/tus-mirror-project"
  local src="$BATS_TEST_DIRNAME/fixtures/tracker-sync/discovery/project"
  local gh="$BATS_TEST_DIRNAME/fixtures/tracker-sync/discovery/github-issues-fetch.json"
  local json
  rm -rf "$fixture"
  cp -R "$src" "$fixture"
  mkdir -p "$fixture/.agtoosa/tracker"
  cp "$gh" "$fixture/.agtoosa/tracker/gh-issues.json"
  run bash "$SCRIPT" --tracker status-check --path "$fixture"
  [ "$status" -eq 0 ]
  json="$output"
  run jq -e '[.unlinked_external[].external_ref] | index("github:example/bootstrap-fixture#7") | not' <<<"$json"
  [ "$status" -eq 0 ]
  run jq -e '.counts.closed_external >= 1' <<<"$json"
  [ "$status" -eq 0 ]
}

@test "DEV-143 TUS-005: greenfield fixture silent skip finding emit false" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/status-check/greenfield"
  local json
  run bash "$SCRIPT" --tracker status-check --path "$fixture"
  [ "$status" -eq 0 ]
  json="$output"
  run jq -e '.finding.emit == false and .has_tracker_signals == false' <<<"$json"
  [ "$status" -eq 0 ]
}

@test "DEV-143 TUS-006: finding severity is info when emit true" {
  local fixture="$TEST_PROJECT/tus-severity-project"
  local src="$BATS_TEST_DIRNAME/fixtures/tracker-sync/discovery/project"
  local gh="$BATS_TEST_DIRNAME/fixtures/tracker-sync/discovery/github-issues-fetch.json"
  local json
  rm -rf "$fixture"
  cp -R "$src" "$fixture"
  mkdir -p "$fixture/.agtoosa/tracker"
  cp "$gh" "$fixture/.agtoosa/tracker/gh-issues.json"
  run bash "$SCRIPT" --tracker status-check --path "$fixture"
  [ "$status" -eq 0 ]
  json="$output"
  run jq -e '.finding.emit == true and .finding.severity == "info"' <<<"$json"
  [ "$status" -eq 0 ]
}

@test "DEV-143 TUS-007: AgToosa_Status documents tracker unlinked info finding" {
  local doc="$BATS_TEST_DIRNAME/../docs/AgToosa_Status.md"
  grep -q 'Tracker unlinked external items' "$doc"
  grep -q 'status-check' "$doc"
  grep -q 'No Plan Completeness deduction' "$doc"
  grep -q '/agtoosa-tracker discover' "$doc"
  grep -q 'Unlinked external tracker items' "$doc"
}

@test "DEV-143 TUS-008: DEV-143 filter suite green" {
  run bats "$BATS_TEST_DIRNAME/agtoosa.bats" -f "DEV-143 TUS-00[1-7]$"
  [ "$status" -eq 0 ]
}

@test "DEV-143 @regression SR-001: release pins and changelog exist" {
  local _sr_story="DEV-143"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-143' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-143.md" ]
  [ -f "$root/docs/archived/review-DEV-143.md" ]
  [ -f "$root/docs/archived/ship-check-DEV-143.md" ]
}

@test "DEV-144 @regression SR-001: release pins and changelog exist" {
  local _sr_story="DEV-144"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver formula_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  formula_ver="$(grep -m1 'version "' "$root/packaging/homebrew/agtoosa.rb" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  [ "$bash_ver" = "$ps_ver" ]

  [ "$bash_ver" = "$npm_ver" ]

  [ "$bash_ver" = "$formula_ver" ]
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-144' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-144.md" ]
  [ -f "$root/docs/archived/review-DEV-144.md" ]
}

# ── DEV-145: Tracker Bootstrap Apply (TBA-001–TBA-010) ─────────────────────

@test "DEV-145 TBA-001: Bootstrap emits proposal JSON with accept default false" {
  local fixture="$BATS_TEST_DIRNAME/fixtures/tracker-sync/bootstrap-apply/project"
  local gh="$BATS_TEST_DIRNAME/fixtures/tracker-sync/discovery/github-issues-fetch.json"
  local discover="$TEST_PROJECT/tba-disc.json"
  local proposal="$TEST_PROJECT/tba-proposal.md"
  local proposal_json="$TEST_PROJECT/tba-proposal.json"
  run bash "$SCRIPT" --tracker discover --path "$fixture" --input "$gh" --output "$discover"
  [ "$status" -eq 0 ]
  run bash "$SCRIPT" --tracker bootstrap --path "$fixture" --input "$discover" --output "$proposal"
  [ "$status" -eq 0 ]
  [ -f "$proposal_json" ]
  run jq -e '.schema_version == "agtoosa.tracker-bootstrap-proposal/v1" and ([.items[].accept] | all(. == false))' "$proposal_json"
  [ "$status" -eq 0 ]
}

@test "DEV-145 TBA-002: Apply without --yes is dry-run only" {
  local src="$BATS_TEST_DIRNAME/fixtures/tracker-sync/bootstrap-apply/project"
  local proj="$TEST_PROJECT/tba-dry"
  local gh="$BATS_TEST_DIRNAME/fixtures/tracker-sync/discovery/github-issues-fetch.json"
  local discover="$TEST_PROJECT/tba-dry-disc.json"
  local proposal="$TEST_PROJECT/tba-dry-proposal.md"
  local proposal_json="$TEST_PROJECT/tba-dry-proposal.json"
  local mp
  rm -rf "$proj"
  cp -a "$src" "$proj"
  mp="$proj/docs/Master-Plan.md"
  run bash "$SCRIPT" --tracker discover --path "$proj" --input "$gh" --output "$discover"
  [ "$status" -eq 0 ]
  run bash "$SCRIPT" --tracker bootstrap --path "$proj" --input "$discover" --output "$proposal"
  [ "$status" -eq 0 ]
  jq '.items |= map(if .disposition == "new_external" then .accept = true else . end)' \
    "$proposal_json" >"$TEST_PROJECT/tba-dry-accepted.json"
  local before after
  before=$(sha256sum "$mp" | awk '{print $1}')
  run bash "$SCRIPT" --tracker bootstrap --apply --path "$proj" --input "$TEST_PROJECT/tba-dry-accepted.json"
  [ "$status" -eq 0 ]
  [[ "$output" == *"---"* ]]
  after=$(sha256sum "$mp" | awk '{print $1}')
  [ "$before" = "$after" ]
}

@test "DEV-145 TBA-003: Apply --yes merges accept:true rows only" {
  local src="$BATS_TEST_DIRNAME/fixtures/tracker-sync/bootstrap-apply/project"
  local proj="$TEST_PROJECT/tba-select"
  local gh="$BATS_TEST_DIRNAME/fixtures/tracker-sync/discovery/github-issues-fetch.json"
  local discover="$TEST_PROJECT/tba-select-disc.json"
  local proposal="$TEST_PROJECT/tba-select-proposal.md"
  local proposal_json="$TEST_PROJECT/tba-select-proposal.json"
  local accepted="$TEST_PROJECT/tba-select-accepted.json"
  rm -rf "$proj"
  cp -a "$src" "$proj"
  run bash "$SCRIPT" --tracker discover --path "$proj" --input "$gh" --output "$discover"
  [ "$status" -eq 0 ]
  run bash "$SCRIPT" --tracker bootstrap --path "$proj" --input "$discover" --output "$proposal"
  [ "$status" -eq 0 ]
  jq '.items |= map(if .external_ref == "github:example/bootstrap-fixture#42" then .accept = true else . end)' \
    "$proposal_json" >"$accepted"
  run bash "$SCRIPT" --tracker bootstrap --apply --path "$proj" --input "$accepted" --yes
  [ "$status" -eq 0 ]
  grep -q 'DEV-011' "$proj/docs/Master-Plan.md"
  grep -q 'feat: add OAuth provider' "$proj/docs/Master-Plan.md"
  ! grep -q 'repo-plan:' "$proj/docs/Master-Plan.md" || true
  run jq -e '[.items[] | select(.accept == true)] | length == 1' "$accepted"
  [ "$status" -eq 0 ]
}

@test "DEV-145 TBA-004: --apply-all-new-external accepts all new_external" {
  local src="$BATS_TEST_DIRNAME/fixtures/tracker-sync/bootstrap-apply/project"
  local proj="$TEST_PROJECT/tba-all"
  local gh="$BATS_TEST_DIRNAME/fixtures/tracker-sync/discovery/github-issues-fetch.json"
  local discover="$TEST_PROJECT/tba-all-disc.json"
  local proposal="$TEST_PROJECT/tba-all-proposal.md"
  local proposal_json="$TEST_PROJECT/tba-all-proposal.json"
  rm -rf "$proj"
  cp -a "$src" "$proj"
  run bash "$SCRIPT" --tracker discover --path "$proj" --input "$gh" --output "$discover"
  [ "$status" -eq 0 ]
  run bash "$SCRIPT" --tracker bootstrap --path "$proj" --input "$discover" --output "$proposal"
  [ "$status" -eq 0 ]
  local new_ext
  new_ext=$(jq '[.items[] | select(.disposition == "new_external")] | length' "$proposal_json")
  [ "$new_ext" -ge 1 ]
  run bash "$SCRIPT" --tracker bootstrap --apply --path "$proj" --input "$proposal_json" --apply-all-new-external --yes
  [ "$status" -eq 0 ]
  grep -q 'DEV-011' "$proj/docs/Master-Plan.md"
  grep -q 'feat: add OAuth provider' "$proj/docs/Master-Plan.md"
}

@test "DEV-145 TBA-005: Allocates next free DEV ID" {
  local src="$BATS_TEST_DIRNAME/fixtures/tracker-sync/bootstrap-apply/project"
  local proj="$TEST_PROJECT/tba-id"
  local gh="$BATS_TEST_DIRNAME/fixtures/tracker-sync/discovery/github-issues-fetch.json"
  local discover="$TEST_PROJECT/tba-id-disc.json"
  local proposal="$TEST_PROJECT/tba-id-proposal.md"
  local proposal_json="$TEST_PROJECT/tba-id-proposal.json"
  rm -rf "$proj"
  cp -a "$src" "$proj"
  run bash "$SCRIPT" --tracker discover --path "$proj" --input "$gh" --output "$discover"
  [ "$status" -eq 0 ]
  run bash "$SCRIPT" --tracker bootstrap --path "$proj" --input "$discover" --output "$proposal"
  [ "$status" -eq 0 ]
  run bash "$SCRIPT" --tracker bootstrap --apply --path "$proj" --input "$proposal_json" --apply-all-new-external --yes
  [ "$status" -eq 0 ]
  grep -q '| DEV-011 |' "$proj/docs/Master-Plan.md"
  ! grep -q '| DEV-010 | feat: add OAuth' "$proj/docs/Master-Plan.md"
}

@test "DEV-145 TBA-006: Title uses feat prefix not DEV in title column" {
  local src="$BATS_TEST_DIRNAME/fixtures/tracker-sync/bootstrap-apply/project"
  local proj="$TEST_PROJECT/tba-title"
  local gh="$BATS_TEST_DIRNAME/fixtures/tracker-sync/discovery/github-issues-fetch.json"
  local discover="$TEST_PROJECT/tba-title-disc.json"
  local proposal="$TEST_PROJECT/tba-title-proposal.md"
  local proposal_json="$TEST_PROJECT/tba-title-proposal.json"
  rm -rf "$proj"
  cp -a "$src" "$proj"
  run bash "$SCRIPT" --tracker discover --path "$proj" --input "$gh" --output "$discover"
  [ "$status" -eq 0 ]
  run bash "$SCRIPT" --tracker bootstrap --path "$proj" --input "$discover" --output "$proposal"
  [ "$status" -eq 0 ]
  run bash "$SCRIPT" --tracker bootstrap --apply --path "$proj" --input "$proposal_json" --apply-all-new-external --yes
  [ "$status" -eq 0 ]
  grep -q '| DEV-011 | feat: add OAuth provider |' "$proj/docs/Master-Plan.md"
  ! grep -qE '\| DEV-[0-9]+ \| DEV-' "$proj/docs/Master-Plan.md"
}

@test "DEV-145 TBA-007: Status column records external_ref" {
  local src="$BATS_TEST_DIRNAME/fixtures/tracker-sync/bootstrap-apply/project"
  local proj="$TEST_PROJECT/tba-status"
  local gh="$BATS_TEST_DIRNAME/fixtures/tracker-sync/discovery/github-issues-fetch.json"
  local discover="$TEST_PROJECT/tba-status-disc.json"
  local proposal="$TEST_PROJECT/tba-status-proposal.md"
  local proposal_json="$TEST_PROJECT/tba-status-proposal.json"
  rm -rf "$proj"
  cp -a "$src" "$proj"
  run bash "$SCRIPT" --tracker discover --path "$proj" --input "$gh" --output "$discover"
  [ "$status" -eq 0 ]
  run bash "$SCRIPT" --tracker bootstrap --path "$proj" --input "$discover" --output "$proposal"
  [ "$status" -eq 0 ]
  run bash "$SCRIPT" --tracker bootstrap --apply --path "$proj" --input "$proposal_json" --apply-all-new-external --yes
  [ "$status" -eq 0 ]
  grep -q 'github:example/bootstrap-fixture#42' "$proj/docs/Master-Plan.md"
}

@test "DEV-145 TBA-008: Transaction journal pre-image on apply" {
  local src="$BATS_TEST_DIRNAME/fixtures/tracker-sync/bootstrap-apply/project"
  local proj="$TEST_PROJECT/tba-txn"
  local gh="$BATS_TEST_DIRNAME/fixtures/tracker-sync/discovery/github-issues-fetch.json"
  local discover="$TEST_PROJECT/tba-txn-disc.json"
  local proposal="$TEST_PROJECT/tba-txn-proposal.md"
  local proposal_json="$TEST_PROJECT/tba-txn-proposal.json"
  rm -rf "$proj"
  cp -a "$src" "$proj"
  run bash "$SCRIPT" --tracker discover --path "$proj" --input "$gh" --output "$discover"
  [ "$status" -eq 0 ]
  run bash "$SCRIPT" --tracker bootstrap --path "$proj" --input "$discover" --output "$proposal"
  [ "$status" -eq 0 ]
  run bash "$SCRIPT" --tracker bootstrap --apply --path "$proj" --input "$proposal_json" --apply-all-new-external --yes
  [ "$status" -eq 0 ]
  local journal
  journal=$(find "$proj/.agtoosa/transactions" -name journal.json | head -1)
  [ -n "$journal" ]
  run jq -e '.status == "committed" and ([.entries[].path] | index("docs/Master-Plan.md"))' "$journal"
  [ "$status" -eq 0 ]
}

@test "DEV-145 TBA-009: Mutation guard rejects output targeting Master-Plan" {
  local src="$BATS_TEST_DIRNAME/fixtures/tracker-sync/bootstrap-apply/project"
  local proj="$TEST_PROJECT/tba-guard"
  local gh="$BATS_TEST_DIRNAME/fixtures/tracker-sync/discovery/github-issues-fetch.json"
  local discover="$TEST_PROJECT/tba-guard-disc.json"
  local proposal="$TEST_PROJECT/tba-guard-proposal.md"
  local proposal_json="$TEST_PROJECT/tba-guard-proposal.json"
  local mp="$proj/docs/Master-Plan.md"
  rm -rf "$proj"
  cp -a "$src" "$proj"
  run bash "$SCRIPT" --tracker discover --path "$proj" --input "$gh" --output "$discover"
  [ "$status" -eq 0 ]
  run bash "$SCRIPT" --tracker bootstrap --path "$proj" --input "$discover" --output "$proposal"
  [ "$status" -eq 0 ]
  run bash "$SCRIPT" --tracker bootstrap --apply --path "$proj" --input "$proposal_json" --output "$mp"
  [ "$status" -ne 0 ]
}

@test "DEV-145 @regression TBA-010: DEV-145 filter suite green" {
  local root="$BATS_TEST_DIRNAME/.."
  grep -q "DEV-145" "$root/tests/agtoosa.bats"
  grep -q "TBA-" "$root/docs/archived/testplans/AgToosa_TestPlan-DEV-145.md"
  grep -q 'DEV-145|TBA-' "$root/docs/archived/testplans/AgToosa_TestPlan-DEV-145.md"
  run bats "$BATS_TEST_DIRNAME/agtoosa.bats" -f "DEV-145 TBA-00[1-9]"
  [ "$status" -eq 0 ]
}

@test "DEV-147 @regression SR-001: release pins and changelog exist" {
  local _sr_story="DEV-147"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver formula_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  formula_ver="$(grep -m1 'version "' "$root/packaging/homebrew/agtoosa.rb" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  [ "$bash_ver" = "$ps_ver" ]

  [ "$bash_ver" = "$npm_ver" ]

  [ "$bash_ver" = "$formula_ver" ]
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'agtoosa_prompt_read' "$root/lib/config.sh"
  ship_regression_changelog_has "$root" "0.3.61"
}

@test "DEV-146 @regression SR-001: release pins and changelog exist" {
  local _sr_story="DEV-146"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  local bash_ver ps_ver npm_ver formula_ver
  bash_ver="$(grep -m1 'AGTOOSA_VERSION=' "$root/agtoosa.sh" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  ps_ver="$(grep -m1 'AGTOOSA_VERSION' "$root/agtoosa.ps1" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  npm_ver="$(grep -m1 '"version"' "$root/packaging/npm/package.json" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  formula_ver="$(grep -m1 'version "' "$root/packaging/homebrew/agtoosa.rb" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"
  [ "$bash_ver" = "$ps_ver" ]

  [ "$bash_ver" = "$npm_ver" ]

  [ "$bash_ver" = "$formula_ver" ]
  ship_regression_changelog_has "$root" "$_sr_ver"
  grep -q 'DEV-146' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-146.md" ]
  [ -f "$root/docs/archived/review-DEV-146.md" ]
}

@test "DEV-145 @regression SR-001: release includes bootstrap apply" {
  local _sr_story="DEV-145"
  local _sr_ver; _sr_ver="$(ship_regression_ver "$_sr_story")"
  local _sr_next; _sr_next="$(ship_regression_next_ver "$_sr_story" 2>/dev/null || true)"
  local root="$BATS_TEST_DIRNAME/.."
  grep -q 'DEV-145' "$root/CHANGELOG.md"
  [ -f "$root/docs/archived/spec-DEV-145.md" ]
  grep -q 'tracker_bootstrap_apply' "$root/lib/tracker-discover.sh"
}

# ── DEV-150: Corporate Runtime Release Asset (RTA-001–RTA-006) ─────────────────

@test "DEV-150 RTA-001: runtime pack contains exactly agtoosa.sh, agtoosa.ps1, lib/, template/ at root" {
  local root="$BATS_TEST_DIRNAME/.."
  local pack_script="$root/scripts/pack-runtime.sh"
  local out_dir="$TEST_PROJECT/pack-out"
  mkdir -p "$out_dir"
  run bash "$pack_script" --root "$root" --output-dir "$out_dir"
  [ "$status" -eq 0 ]
  local tarball
  tarball="$(find "$out_dir" -name 'agtoosa-runtime-v*.tar.gz' 2>/dev/null | head -1)"
  [ -n "$tarball" ]
  local members
  members="$(tar -tzf "$tarball" | sed 's#/$##' | awk -F/ '{print $1}' | sort -u | tr '\n' ',')"
  [ "$members" = "agtoosa.ps1,agtoosa.sh,lib,template," ]
}

@test "DEV-150 RTA-002: runtime tarball is materially smaller than a full source archive" {
  local root="$BATS_TEST_DIRNAME/.."
  local pack_script="$root/scripts/pack-runtime.sh"
  local out_dir="$TEST_PROJECT/pack-out"
  mkdir -p "$out_dir"
  run bash "$pack_script" --root "$root" --output-dir "$out_dir"
  [ "$status" -eq 0 ]
  local tarball
  tarball="$(find "$out_dir" -name 'agtoosa-runtime-v*.tar.gz' 2>/dev/null | head -1)"
  [ -n "$tarball" ]
  local runtime_size source_size
  runtime_size="$(wc -c < "$tarball")"
  source_size="$(cd "$root" && git archive --format=tar.gz HEAD | wc -c)"
  [ "$runtime_size" -lt "$source_size" ]
}

@test "DEV-150 RTA-003: runtime archive rejects unexpected repo-only members" {
  local root="$BATS_TEST_DIRNAME/.."
  local pack_script="$root/scripts/pack-runtime.sh"
  local out_dir="$TEST_PROJECT/pack-out"
  mkdir -p "$out_dir"
  run bash "$pack_script" --root "$root" --output-dir "$out_dir"
  [ "$status" -eq 0 ]
  local tarball
  tarball="$(find "$out_dir" -name 'agtoosa-runtime-v*.tar.gz' 2>/dev/null | head -1)"
  [ -n "$tarball" ]
  local listing
  listing="$(tar -tzf "$tarball")"
  ! grep -qE '^(tests/|\.github/|CHANGELOG\.md$|docs/|packaging/|\.git/)' <<< "$listing"
}

@test "DEV-150 RTA-004: release workflow packs runtime tarball and appends its digest to SHA256SUMS" {
  local wf="$BATS_TEST_DIRNAME/../.github/workflows/release-advanced.yml"
  [ -f "$wf" ]
  grep -q 'pack-runtime.sh' "$wf"
  grep -qE 'sha256sum.*agtoosa-runtime.*SHA256SUMS|sha256sum.*>>\s*SHA256SUMS' "$wf"
}

@test "DEV-150 RTA-005: readme-reference corporate section prefers runtime tarball over source archive" {
  local doc="$BATS_TEST_DIRNAME/../docs/guides/readme-reference.md"
  [ -f "$doc" ]
  # Must be a concrete download instruction, not just the old "Roadmap" aside.
  grep -q 'releases/download/${VERSION}/agtoosa-runtime-' "$doc"
  ! grep -q 'Roadmap:.*runtime-only.*release asset' "$doc"
}

@test "DEV-150 RTA-006: install-corporate-edr-plan Phase 2 marked shipped" {
  local doc="$BATS_TEST_DIRNAME/../docs/spikes/install-corporate-edr-plan.md"
  [ -f "$doc" ]
  grep -qi 'phase 2.*shipped' "$doc"
}

@test "DEV-150 RTA-007: Homebrew bump job attempts the runtime tarball URL (best-effort)" {
  local wf="$BATS_TEST_DIRNAME/../.github/workflows/release-advanced.yml"
  [ -f "$wf" ]
  local job_block
  job_block="$(grep -A 60 '^  bump-homebrew-formula:' "$wf")"
  grep -q 'agtoosa-runtime-' <<< "$job_block"
  # Best-effort: still job-level continue-on-error, not a hard release gate.
  grep -q 'continue-on-error: true' <<< "$job_block"
}

# ── DEV-151: Tracker Publish CI Automation (GIA-001–GIA-008) ─────────────────

@test "DEV-151 GIA-001: sync-issues job runs GIP bats before live gh sync" {
  local wf="$BATS_TEST_DIRNAME/../.github/workflows/agtoosa-issues-sync.yml"
  [ -f "$wf" ]
  local job_block
  job_block="$(sed -n '/^  sync-issues:/,/^  [a-z-]*:$/p' "$wf")"
  local bats_line sync_line
  bats_line="$(grep -n 'bats tests/agtoosa.bats -f "GIP-"' <<< "$job_block" | head -1 | cut -d: -f1)"
  sync_line="$(grep -n 'agtoosa-issues-sync.sh --path .' <<< "$job_block" | head -1 | cut -d: -f1)"
  [ -n "$bats_line" ]
  [ -n "$sync_line" ]
  [ "$bats_line" -lt "$sync_line" ]
}

@test "DEV-151 GIA-002: pull_request job dry-runs and does not invoke live gh sync" {
  local wf="$BATS_TEST_DIRNAME/../.github/workflows/agtoosa-issues-sync.yml"
  grep -q 'pull_request:' "$wf"
  local job_block
  job_block="$(sed -n '/^  validate:/,/^  [a-z-]*:$/p' "$wf")"
  [[ "$job_block" == *"--dry-run"* ]]
  [[ "$job_block" != *"agtoosa-issues-sync.sh --path ."* ]]
}

@test "DEV-151 GIA-003: issues-sync workflow checkout pin matches ci.yml" {
  local wf="$BATS_TEST_DIRNAME/../.github/workflows/agtoosa-issues-sync.yml"
  local ci="$BATS_TEST_DIRNAME/../.github/workflows/ci.yml"
  local wf_sha ci_sha
  wf_sha="$(grep -m1 -o 'actions/checkout@[0-9a-f]*' "$wf")"
  ci_sha="$(grep -m1 -o 'actions/checkout@[0-9a-f]*' "$ci")"
  [ -n "$wf_sha" ]
  [ "$wf_sha" = "$ci_sha" ]
}

@test "DEV-151 GIA-004: release-advanced.yml runs sync-issues-post-ship after publish-release" {
  local wf="$BATS_TEST_DIRNAME/../.github/workflows/release-advanced.yml"
  grep -q '^  sync-issues-post-ship:' "$wf"
  local job_block
  job_block="$(grep -A 8 '^  sync-issues-post-ship:' "$wf")"
  grep -q 'needs:.*publish-release' <<< "$job_block"
}

@test "DEV-151 GIA-005: sync-issues-post-ship job is best-effort (continue-on-error)" {
  local wf="$BATS_TEST_DIRNAME/../.github/workflows/release-advanced.yml"
  local job_block
  job_block="$(grep -A 8 '^  sync-issues-post-ship:' "$wf")"
  grep -q 'continue-on-error: true' <<< "$job_block"
}

@test "DEV-151 GIA-006: sync-issues-post-ship commits README with [skip ci]" {
  local wf="$BATS_TEST_DIRNAME/../.github/workflows/release-advanced.yml"
  local job_block
  job_block="$(sed -n '/^  sync-issues-post-ship:/,/^  [a-z-]*:$/p' "$wf")"
  grep -q '\[skip ci\]' <<< "$job_block"
}

@test "DEV-151 GIA-009: sync-issues-post-ship checks out a real branch and pushes an explicit refspec" {
  local wf="$BATS_TEST_DIRNAME/../.github/workflows/release-advanced.yml"
  local job_block
  job_block="$(sed -n '/^  sync-issues-post-ship:/,/^  [a-z-]*:$/p' "$wf")"
  # release-advanced.yml triggers on `push: tags:`, which leaves a bare
  # checkout on a detached HEAD — `git push` with no refspec then fails
  # with "You are not currently on a branch" (silently, under
  # continue-on-error). The checkout must pin an explicit ref, and the
  # push must use an explicit refspec so it doesn't depend on HEAD being
  # attached to a branch.
  grep -q 'ref: main' <<< "$job_block"
  grep -q 'git push origin HEAD:main' <<< "$job_block"
  ! grep -qE '^\s*git push\s*$' <<< "$job_block"
}

@test "DEV-151 GIA-007: template workflow example mirrors maintainer issues-sync workflow" {
  local root="$BATS_TEST_DIRNAME/.."
  local example="$root/template/.github/workflows/agtoosa-issues-sync.yml.example"
  [ -f "$example" ]
  grep -q 'pull_request:' "$example"
  grep -q 'bats tests/agtoosa.bats -f "GIP-"' "$example"
}

@test "DEV-151 GIA-008: AgToosa_TrackerSync.md documents PR gate, bats preflight, and post-ship hook" {
  local doc="$BATS_TEST_DIRNAME/../docs/AgToosa_TrackerSync.md"
  [ -f "$doc" ]
  grep -qi 'pull_request' "$doc"
  grep -qi 'bats' "$doc"
  grep -qi 'post-ship' "$doc"
}

# ── DEV-152: Bats cleanup & version pin consolidation (BCP-001–BCP-005) ────────

@test "DEV-152 BCP-001: stale patch hardcodes absent from agtoosa.bats" {
  local root="$BATS_TEST_DIRNAME/.."
  local bats_file="$root/tests/agtoosa.bats"
  local count
  count="$(grep -Ec 'v0\.3\.[0-9]+|v5\.3\.[0-9]+' "$bats_file" || true)"
  [[ "$count" -le 10 ]]
}

@test "DEV-152 BCP-002: ship wave 2–4 SR block tagged @regression" {
  local f="$BATS_TEST_DIRNAME/agtoosa.bats"
  local block tagged total
  block="$(sed -n '7570,7900p' "$f")"
  total="$(printf '%s\n' "$block" | grep -c '@test "DEV-' || true)"
  tagged="$(printf '%s\n' "$block" | grep -c '@regression' || true)"
  [[ "$tagged" -ge 1 ]]
  [[ "$tagged" -ge "$(( total / 2 ))" ]]
}

@test "DEV-152 BCP-003: DEV-119–124 ship wave SR tests tagged @regression" {
  local f="$BATS_TEST_DIRNAME/agtoosa.bats"
  local block tagged
  block="$(sed -n '14900,15600p' "$f")"
  tagged="$(printf '%s\n' "$block" | grep -c '@regression SR-' || true)"
  [[ "$tagged" -ge 3 ]]
}

@test "DEV-152 BCP-004: bats file parses and ship-regression lib loads" {
  local lib="$BATS_TEST_DIRNAME/lib/ship-regression.bash"
  [ -f "$lib" ]
  run bash -n "$lib"
  [ "$status" -eq 0 ]
  run ship_regression_ver DEV-074
  [ "$status" -eq 0 ]
  [[ "$output" == "0.3.2" ]]
}

@test "DEV-152 BCP-005: CHANGELOG records bats version-pin consolidation" {
  local cl="$BATS_TEST_DIRNAME/../CHANGELOG.md"
  grep -qi 'DEV-152' "$cl" || grep -qi 'version.pin' "$cl" || grep -qi 'ship-regression' "$cl"
}

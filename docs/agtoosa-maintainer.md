# AgToosa Maintainer Guide

Use this guide when working on the AgToosa repository itself.

## When To Use This Mode

Use AgToosa maintainer mode for work that changes any of these surfaces:

- `agtoosa.sh` or `lib/*.sh`
- `template/` workflow files, prompts, agents, commands, or platform entry points
- release/version wiring tied to `AGTOOSA_VERSION`
- generator copy/update behavior
- bats coverage in `tests/agtoosa.bats`

Do not use this mode for ordinary feature work inside a generated project that merely happens to use AgToosa.

## Operating Contexts

AgToosa has two operating contexts. Use the one that matches where you are working.

### Maintainer Dogfood Mode

| Topic | This repository |
|-------|-----------------|
| **Where** | The AgToosa generator repo (`AgToosa` on GitHub) |
| **What you build** | AgToosa itself — the generator, `template/` pack, and maintainer tooling |
| **Entry guide** | This file (`docs/agtoosa-maintainer.md`) |
| **PM source of truth** | `docs/Master-Plan.md` for AgToosa development |
| **In scope** | `agtoosa.sh`, `lib/`, `template/`, `tests/agtoosa.bats`, release/version wiring |

You are in **Maintainer Dogfood Mode** when editing this repository. AgToosa workflows here improve AgToosa; do not confuse the generator with a generic downstream app install.

#### Path conventions

Workflow paths differ by operating context. Use the prefix that matches the repository you are in:

| Context | PM / workflow prefix | Example |
|---------|----------------------|---------|
| **Maintainer Dogfood Mode** (this repo) | `docs/` (lowercase, on-disk) | `docs/Master-Plan.md`, `docs/archived/spec-DEV-025.md` |
| **Generated Project Mode** (downstream install) | `Docs/` (capital D, installed by generator) | `Docs/Master-Plan.md`, `Docs/archived/spec-DEV-42.md` |
| **Template pack** (source, not host layout) | `template/Docs/` | `template/Docs/AgToosa_Status.md` |

When syncing maintainer mirrors from `template/Docs/`, rewrite repo-local path references to `docs/`. Leave `template/Docs/` citations unchanged. Do not create a top-level `Docs/` directory in this repository.

### Generated Project Mode

| Topic | Downstream install |
|-------|-------------------|
| **Where** | Any other repository after `agtoosa.sh` install |
| **What you build** | **The project** or **the product** named in `Docs/Master-Plan.md` → `## Project Charter` |
| **Entry guide** | `Docs/AgToosa_Agent.md` in the host repo (not this maintainer guide) |
| **PM source of truth** | `Docs/Master-Plan.md` in the user's repository |
| **Out of scope here** | Generator shell changes, `lib/config.sh`, AgToosa release hygiene |

Generated projects must not inherit maintainer-only assumptions (treating every repo as "AgToosa the product", or editing generator surfaces). Template docs under `template/Docs/` are written for **Generated Project Mode** and ship into host repos.

## Story and Test ID Conventions

AgToosa uses two ID namespaces. Do not mix them when adding new work.

| Namespace | Where | Meaning |
|-----------|-------|---------|
| `DEV-0XX` | `docs/Master-Plan.md` | Product stories (spec → build → review → ship). Increment by one for each new story. |
| `DEV-1XX` | Historical `CHANGELOG.md` / bats from v2.x–v3.x | Deprecated internal labels from the pre–Master-Plan era. **Do not allocate new DEV-1XX IDs.** |

When adding bats coverage:

- Tied to a Master-Plan story: use a story section header such as `# ── DEV-022: Registry publish PS1 + offline cache (RC1–RC3) ───`.
- Not tied to a story: use a descriptive section name (optionally with smoke codes like `RG1–RG8`). Never introduce new `# ── DEV-1XX:` section headers.

Inline comments in `lib/*.sh` and `agtoosa.sh` should describe behavior in plain English, not legacy DEV-1XX tags.

### Ship regression version matrix (DEV-152)

Ship-wave bats (`SR-001`…`SR-00N`) assert that a story’s release left CHANGELOG, `docs/Master-Plan.md`, and review artifacts in the expected state. **Historical version numbers must not be hardcoded in `tests/agtoosa.bats`** — they live in `tests/fixtures/ship-regression-versions.tsv` and are read through `tests/lib/ship-regression.bash` (loaded at the top of the bats file).

| TSV column | Meaning |
|------------|---------|
| `story_id` | Master-Plan story (e.g. `DEV-074`) or a pseudo id (`README-HERO`, `README-REF`, `RELEASE-031`, `DEV-074-PREV`) |
| `ship_version` | Semver **without** a `v` prefix — the release that story shipped on |
| `next_patch` | Optional expected “next patch” milestone recorded in Master-Plan after ship |

Common helpers (see the library for the full set):

| Helper | Role |
|--------|------|
| `ship_regression_ver STORY` | Read `ship_version` for a row |
| `ship_regression_next_ver STORY` | Read `next_patch` when present |
| `agtoosa_live_version [root]` | Current `AGTOOSA_VERSION` from `agtoosa.sh` (preferred for “live” pins) |
| `ship_regression_readme_hero_release` / `ship_regression_readme_install_ref` | README badge vs `--ref` install pin rows |

**Tags:** Ship-wave test titles include `@regression` (e.g. `DEV-074 @regression SR-001: …`). Those tests are **outside** the PR smoke filter in `scripts/test-fast.sh` and CI `validate`. Run them before release or when touching ship regression:

```bash
bats tests/agtoosa.bats -f '@regression'              # full ship-regression wave
bats tests/agtoosa.bats -f 'DEV-152|BCP-'             # consolidation contract (BCP-001–BCP-005)
bats tests/agtoosa.bats -f 'DEV-074 @regression'      # one story’s SR block
```

**BCP-001 constraint:** `tests/agtoosa.bats` may contain at most **10** literal `v0.3.N` / `v5.3.N` strings; prefer `ship_regression_ver` or `agtoosa_live_version` in new tests.

**When shipping or adding SR coverage:**

1. Add or update the story row in `tests/fixtures/ship-regression-versions.tsv` (tab-separated).
2. Implement SR tests with the helpers above; name tests with `@regression`.
3. If README hero badge or pinned `--ref vX.Y.Z` install snippets change, update `README-HERO` / `README-REF` in the TSV (bats still grep README via those rows — they are not always equal to `AGTOOSA_VERSION` on every patch).

Archived design: `docs/archived/spec-DEV-152.md`, `docs/archived/testplans/AgToosa_TestPlan-DEV-152.md`.

## Repository Facts

- AgToosa is a framework generator, not an SDK runtime.
- `agtoosa.sh` is the primary Bash entrypoint; `agtoosa.ps1` is the native Windows port.
- `install.sh` is deprecated and should not be modified.
- `ship/` is temporary staging output and must never be treated as durable project state.
- `.agtoosa/pack-queue/` is the durable staging area for `--registry install` packs until the next project install merges them.
- Downstream installs merge an operational `.gitignore` marker block via `lib/gitignore.sh` (DEV-144) — `.agtoosa/`, `*.bak.*`, `.worktrees/` only; workflow docs and provenance markers stay committed.
- The canonical version lives in `AGTOOSA_VERSION` at the top of `agtoosa.sh` and must match `agtoosa.ps1` and `packaging/npm/package.json`.
- `lib/maintain.sh` owns `--verify`, `--doctor`, and `--uninstall` (sourced by `agtoosa.sh`).
- `lib/cleanup.sh` owns `--cleanup` (merge backups, orphan docs, deselected platform files).
- Proof-engine artifacts ship from `template/Docs/` into every install: `agtoosa-verify.sh`, `agtoosa-gate.yml.example`, and `agtoosa-events.jsonl` (seed file). The maintainer mirror is `docs/agtoosa-verify.sh` — keep both copies aligned when changing gate logic.
- `docs/agtoosa-gate.yml.example` (and `template/Docs/agtoosa-gate.yml.example`) is the CI gate template — AgToosa never writes `.github/workflows/` automatically.

## Generator CLI Surfaces

Beyond the interactive install wizard, `agtoosa.sh` exposes these maintainer-relevant flags (implemented in `lib/maintain.sh`, `lib/registry.sh`, and `agtoosa.sh`). Wire new maintenance flags through `agtoosa.sh` argument parsing, not ad-hoc scripts.

| Flag | Owning code | Purpose | Exit / notes |
|------|-------------|---------|--------------|
| `--verify [path]` | `lib/maintain.sh:run_verify` | Run the deterministic lifecycle verifier (prefers the target's installed `Docs/agtoosa-verify.sh` or `docs/agtoosa-verify.sh`, falls back to template copy) | Verifier exit code (0 pass, 1 findings, 2 usage) |
| `--doctor [path]` | `lib/maintain.sh:run_doctor` | Report version skew (`Docs/.agtoosa-version` vs generator), missing workflow docs, platform wiring gaps, context placeholders, operational gitignore (GIG-003/004), queued packs, stale unnecessary files | 0 healthy, 1 issues found, 2 bad path |
| `--status-line [path]` | `lib/maintain.sh:run_status_line` | Print one executive `SYNC:` pulse from Master-Plan (read-only) | 0 ok, 2 missing path or Master-Plan |
| `--uninstall [path]` | `lib/maintain.sh:run_uninstall` | Remove AgToosa-owned files; preserves Master-Plan, Context/, archived/, and merged entry points | Blocks uninstall on the generator source tree; prompts unless `--yes` |
| `--cleanup [path]` | `lib/cleanup.sh:run_cleanup` | Remove merge backups (`*.bak.*`), removed workflow docs, and deselected platform outputs; `--only backups` limits to merge backups | Plan with `--dry-run` or `--format json`; apply requires confirmation (`--yes` non-interactive) |
| `--reinstall --clean [path]` | `lib/reinstall.sh:run_reinstall_clean` | ADR-004 Option C: archive generated files, regenerate fresh for platforms, rewrite `Docs/agtoosa-lock.json` | Destructive; requires confirmation (`--yes` non-interactive); default upgrade remains `bash agtoosa.sh` or `--update` |
| `--force` | `agtoosa.sh` / `lib/copy.sh` | Advanced/CI: full replace on Context and platform entry points when version guard allows | Hidden from interactive UX; never overwrites Master-Plan, Changelog, or Master-Architecture |
| `--path <dir>` | `agtoosa.sh` | Skip the interactive path prompt | Requires valid path |
| `--platforms <list>` | `agtoosa.sh` | Comma-separated platform list (e.g. `cursor,claude`) | Used with `--yes` for non-interactive installs |
| `--yes`, `-y` | `agtoosa.sh` | Non-interactive consent (CI, devcontainers, npm wrapper) | Bootstrap pass-through uses `--` before generator flags |
| `-Path <dir>` | `agtoosa.ps1` | Skip the interactive path prompt | Requires valid directory |
| `-Platforms <list>` | `agtoosa.ps1` | Comma-separated platform list (e.g. `cursor,claude`) | Used with `-Yes` for non-interactive installs |
| `-Yes` | `agtoosa.ps1` | Non-interactive consent (CI, devcontainers) | Requires `-Path` |
| `--allow-unverified` | `lib/registry.sh` | Opt in to installing registry packs where `verified: false` | See Supply Chain section below |

**npm wrapper:** `packaging/npm/` publishes a thin `npx agtoosa` shim that downloads the release tarball pinned to `packaging/npm/package.json` version, screens archive members, and forwards args to `agtoosa.sh`. Bump `packaging/npm/package.json` version in lockstep with `AGTOOSA_VERSION` on every release.

**Verifier modes** (on either copy of `agtoosa-verify.sh`):

```bash
bash docs/agtoosa-verify.sh              # default gates
bash docs/agtoosa-verify.sh --strict     # WARN → FAIL
bash docs/agtoosa-verify.sh stats        # cycle analytics from Update Log + agtoosa-events.jsonl
bash agtoosa.sh --verify .               # generator dispatch (maintainer dogfood)
```

## Interactive prompts (piped bootstrap)

Pipe-based installs (`curl … | bash`) and some Windows Git Bash launches leave **stdin on the script**, not the terminal. Plain `read -p` then exits immediately or reads EOF instead of waiting for user input.

**Canonical helpers** (`lib/config.sh`):

| Helper | Role |
|--------|------|
| `_agtoosa_tty_usable` | Returns 0 when `/dev/tty` is readable (pipe-bootstrap case) |
| `agtoosa_prompt_read` | Reads a line from stdin when `-t 0`, otherwise from `/dev/tty`; fails with a `--path … --yes` hint when no TTY exists |

**Rules for new interactive code:**

1. **Path and menu prompts** — use `agtoosa_prompt_read "…" varname` instead of `read -rp`. Covered surfaces: `agtoosa.sh` install wizard, `--update`, `lib/maintain.sh` (`--uninstall`), `lib/cleanup.sh`, `lib/reinstall.sh`, `lib/migrate.sh`, `lib/apply.sh` (platform deselect confirm).
2. **Destructive confirmations** (`--cleanup`, `--reinstall --clean`) — gate on `[[ -t 0 ]] || _agtoosa_tty_usable` before calling `agtoosa_prompt_read`; without a TTY, exit non-zero and tell the user to pass `--yes`.
3. **Non-interactive bypass** — `--path`, `--platforms`, and `--yes` (PowerShell: `-Path`, `-Platforms`, `-Yes`) must skip all prompts.

User-facing troubleshooting for pipe bootstrap lives in `docs/guides/readme-reference.md` (v0.3.62+). Bats: `DEV-149 B33-001`–`B33-005` in `tests/agtoosa.bats`.

**Maintainer pitfall:** do not add raw `read -rp` in generator libs — route through `agtoosa_prompt_read` so piped bootstrap and Git Bash launches keep working.

## GitHub branch hygiene (Cursor agent sprawl)

Cursor Cloud agents can leave many `cursor/*` remote branches and duplicate open PRs. Stale PR automation (`.github/workflows/stale.yml`) waits 30 days — too slow for same-day sprawl. Use the maintainer cleanup tool instead.

**Safe defaults:**

- Script default is **dry-run** (lists only; no GitHub mutation).
- Never deletes `main`, `master`, or tags.
- Only considers branches under prefix `cursor/` (configurable with `--prefix`).
- Scheduled workflow (`.github/workflows/branch-hygiene.yml`) deletes `cursor/*` branches that have **no open PR**; it does not auto-close open PRs unless you opt in on `workflow_dispatch`.

**Manual commands:**

```bash
# List eligible cursor/* branches (no mutation)
bash scripts/cleanup-github-branches.sh --dry-run

# Delete eligible branches (no open PR, or after you closed PRs)
bash scripts/cleanup-github-branches.sh --apply

# Close open PRs on matching branches, then delete (recovery path)
bash scripts/cleanup-github-branches.sh --apply --close-prs
```

**CI:** Actions → **Branch Hygiene (cursor/\*)** → Run workflow. Optional inputs: `dry_run=true` (list only), `close_prs=true` (close then delete).

**Common pitfalls:**

- Maintainer repo uses lowercase `docs/`; generated projects use `Docs/`. The verifier auto-detects via `Master-Plan.md` location. `--doctor` only recognizes `Docs/` installs — it reports "not installed" on the generator source tree.
- `--doctor` on a pre-3.x or partial install reports a missing `Docs/.agtoosa-version` marker — run `--update`.
- `--uninstall` leaves AGTOOSA START/END blocks inside merged entry points; users delete those manually.

**When changing these surfaces:**

1. Update `lib/config.sh` help text and `lib/maintain.sh` behavior together.
2. Add or extend bats coverage in `tests/agtoosa.bats` (VF/DR/UN sections).
3. Keep `packaging/npm/package.json` version identical to `AGTOOSA_VERSION` — the npm wrapper pins downloads to that version.

## Proof Engine Artifacts

These files are part of the user-facing contract and must stay aligned across `template/Docs/`, maintainer mirrors under `docs/`, and `lib/config.sh` file lists:

| Artifact | Role | Maintainer notes |
|----------|------|------------------|
| `Docs/agtoosa-verify.sh` | Deterministic, no-AI lifecycle gate | Checks context, Master-Plan integrity, spec approval, EARS ACs, AC→test mapping, threat model, wave plan, TDD evidence. Exit `0` pass, `1` findings, `2` usage error. `--strict` promotes warnings. `stats` mode prints cycle analytics. |
| `Docs/agtoosa-gate.yml.example` | CI gate template | Users copy to `.github/workflows/` themselves — AgToosa never writes CI workflows. Supports both `Docs/` and `docs/` paths. |
| `Docs/agtoosa-events.jsonl` | Phase-event log | Workflows append one JSON line per phase transition; ship rotates Update Log rows beyond 150 into `Docs/archived/updatelog-<year>.md`. |
| `Docs/AgToosa_Quickref.md` | Token-diet entry point | One-page command contract; Cursor core rule scopes to Docs/ and `/agtoosa-*` runs. |

When changing verifier checks, update `template/Docs/agtoosa-verify.sh` first, mirror to `docs/agtoosa-verify.sh`, and add bats coverage under a `DEV-061` or descriptive section.

## Supply Chain and Registry Hardening

Registry and bootstrap behavior changed in the v0.3.0 supply-chain wave. Touch these surfaces together:

| Concern | Owning code | Behavior |
|---------|-------------|----------|
| Tar-slip pre-scan | `lib/registry.sh:assert_safe_tarball`, `bootstrap.sh`, `bootstrap.ps1` | Reject absolute paths and `..` members **before** extraction |
| Pack file allowlist | `lib/registry.sh:validate_pack_files` | Only `.md`, `.json`, `.toml`, `.mdc` allowed |
| Sensitive destination denylist | `lib/install.sh:PACK_DENYLIST_PATTERNS` | Packs cannot merge into `.claude/settings.json`, `.claude/hooks/`, `.github/workflows/`, or `Docs/Master-Plan.md` / `docs/Master-Plan.md` (project-owned PM state). Merge-time skip stderr abbreviates to *hook or CI surfaces*; Master-Plan paths use the same denylist — preview output lists all blocked paths |
| Verified flag | `lib/registry.sh` | `verified: false` packs require `--allow-unverified` or `AGTOOSA_ALLOW_UNVERIFIED=1` |
| Content preview | `lib/registry.sh:_print_pack_preview` | Lists staged files, flags AI-instruction surfaces, shows blocked destinations before consent |
| Pinned bootstrap | `bootstrap.sh`, `packaging/homebrew/agtoosa.rb` | `--ref vX.Y.Z` fails closed (no branch fallback); optional `--sha256`; releases publish `SHA256SUMS` |

User-facing registry docs live in `template/Docs/AgToosa_Registry.md` (mirror: `docs/AgToosa_Registry.md`). Threat-model detail: `docs/security/template-injection-threat-model.md`.

## Operating Rules

1. Start from the concrete owning surface: the shell file, template file, or test that directly controls the behavior.
2. Keep diffs small and preserve the existing shell style: defensive quoting, `set -euo pipefail`, and ANSI color variables with `NC` resets.
3. If you change generator behavior, update or add targeted bats coverage in `tests/agtoosa.bats`.
4. If you change template file inventory or native AI wiring, keep file lists in `lib/config.sh` aligned.
5. If you change platform entry points under `template/`, keep them functionally equivalent across platforms unless the platform truly requires a different native format.
6. Never silently rely on version drift. If release behavior changes, inspect `CHANGELOG.md` and version wiring together.

## Per-Platform Parity

Slash-command behavior has two layers: context rules and discoverable native entry points. Keep both aligned when changing workflow behavior:

- Claude Code: `.claude/commands/` plus `.claude/skills/` where applicable.
- Cursor: `.cursor/rules/` for context and `.cursor/commands/` for native command picker discoverability.
- Gemini CLI: `.gemini/commands/`.
- GitHub Copilot: `.github/prompts/` plus `.github/agents/` where applicable.
- Windsurf: `.windsurf/rules/` for context and `.windsurf/workflows/` for native workflow picker discoverability.
- Codex/OpenCode/Other: `OPENCODE.md` plus `.codex/skills/` for Codex skill discoverability.

If a platform truly lacks a per-command native format, document the fallback in its entry-point file rather than claiming native `/agtoosa-*` picker support. First implemented example: the `## If a Command Isn't Recognized` section (see table below) — covers a native-format platform whose command picker isn't loaded in every session surface (e.g. a web or non-interactive Claude session vs. the CLI), not just platforms that lack a picker entirely.

## User-Facing Strings That Must Match Across Variants

These strings are part of the user-facing contract and must appear verbatim in every relevant canonical doc and platform variant. Bats parity tests grep for the canonical doc; verify variant copies on every release.

| String | Canonical source | Variants |
|---|---|---|
| `Next: /agtoosa-<command> — <rationale>` plus `SYNC:` pulse (see Lifecycle Next-Step Contract) (closure line) | `template/Docs/AgToosa_{Build,Task,Spec,Ship,Init}.md` Output section | All relevant command, rule, prompt, workflow, and skill adapters |
| `Note: '<token>' is not a defined sub-command. Did you mean: plan, readiness, git, orphans? Falling back to full dashboard.` (status typo helper) | `template/Docs/AgToosa_Status.md` Part 5.6 | 5 status platform variants |
| `Recommended Next Actions generation` heading + the Part 5.5 algorithm | `template/Docs/AgToosa_Status.md` Part 5.5 | Referenced (not duplicated) from each status variant |
| `## If a Command Isn't Recognized` heading + "Native slash commands depend on this platform's command-picker being loaded..." (fallback-to-plain-language guidance) | `template/CLAUDE.md` | `template/.cursorrules`, `template/.windsurfrules`, `template/AGENTS.md`, `template/OPENCODE.md`, `template/.github/copilot-instructions.md`; semantic counterpart in `template/Docs/AgToosa_Agent.md` → Project Intake Protocol ("Native command unavailable" bullet) |

Adding a new fix-command? It must emit the closure line on successful completion and be added to the table above.

**Regression (DEV-155):** `bats tests/agtoosa.bats -f 'fallback tip for unrecognized|command not recognized'` — install next-steps tip plus parity across platform entry points and `template/Docs/AgToosa_Agent.md` → Project Intake Protocol.

## Release Checklist

**Bump decision tree (patch-first — see `docs/adr/ADR-005-release-cadence.md`):**

| Story profile | Bump | Example (from 0.3.63) |
|---------------|------|----------------------|
| Fix, Chore, docs-only, estimate **S** | **PATCH** (default) | 0.3.64 |
| Feature **S**, same MINOR train, non-breaking | **PATCH** | 0.3.64 |
| New MINOR train, multi-story batched release | **MINOR** (Z=0) | 0.4.0 |
| Breaking per ADR-004 | **MAJOR** | 1.0.0 |

Do **not** advance MINOR for every small story. Update Project Charter **Milestone** to the **next PATCH** on the active MINOR (e.g. `v0.3.64 (next)` while shipped is `0.3.63`). Historical `5.x` examples in archived cycle docs predate the 0.x renumber (see **Historical version scheme** below).

- Bump `AGTOOSA_VERSION` in `agtoosa.sh`, `agtoosa.ps1`, and `packaging/npm/package.json` to identical values (bats checks parity).
- Update `README.md` version badge AND any pinned `--ref vX.Y.Z` install snippets — they drift silently across releases. When those pins change, update `README-HERO` / `README-REF` in `tests/fixtures/ship-regression-versions.tsv` (see **Ship regression version matrix**).
- If the release adds or changes ship-wave SR tests, extend the TSV and run `bats tests/agtoosa.bats -f 'DEV-152|BCP-'` plus the affected `@regression` filter.
- Publish `SHA256SUMS` for bootstrap tarballs; pin `packaging/homebrew/agtoosa.rb` to the tagged tarball + sha256.
- **Publish the GitHub release** per [`.github/RELEASE.md`](../.github/RELEASE.md): after version bump commits land on `main`, run `git tag vX.Y.Z && git push origin vX.Y.Z`, then confirm `release-advanced.yml` is green and `gh release view vX.Y.Z` shows notes + assets. Do **not** log `Release X shipped` in Master-Plan until the tag is pushed and CI succeeds.
- Run `bash agtoosa.sh --verify .` on this repo before shipping generator or template changes that touch lifecycle state.
- Run `bash scripts/check-launch-readiness.sh --mode private` to confirm the release tag is published on `origin` (fails when local version exceeds the newest remote tag).
- Prepend a dated `## [X.Y.Z]` block to `CHANGELOG.md`. Move anything from `## [Unreleased]` into the new block.
- Re-grep every "user-facing string" from the parity table; ensure variants didn't drift.
- Run `bats tests/agtoosa.bats`. Confirm the version-parity test passes.

## Working Loop

1. Identify the smallest behavior-owning file.
2. Form one falsifiable hypothesis about the requested behavior.
3. Make the smallest change that tests or implements that hypothesis.
4. Run the narrowest validation available.
5. Report what changed, how it was verified, and any remaining risk.

## Fast validation and CI smoke scope

PR CI (`.github/workflows/ci.yml` → job `validate`) and local maintainer loops share the same generator smoke filter, `@smoke` (DEV-153: 70 fast tests, ~20s sequential). Slow and ship-wave tests live in the `@regression` tier.

| Command | What it runs |
|---------|----------------|
| `bash scripts/test-fast.sh` | Version parity (`agtoosa.sh`, `agtoosa.ps1`, `packaging/npm/package.json`), template completeness (`agtoosa.sh --list-template-files`), Product Truth (`scripts/product-truth.py` + `tests/product-truth.bats` when Python is available), then the curated smoke filter below. **Local BCL smokes need** `pip install -r .github/requirements-dev.txt` **(jsonschema)** — CI installs this before bats; without it, BCL-002+ fail with `jsonschema required` |
| `bats tests/agtoosa.bats -f '@smoke (BCL\|PN\|WP2\|ACC\|NET\|PSP\|CORE)'` | ~20 tests covering BCL scenario corpus, Product Truth (PN), WP2, ACC, NET, PSP, and CORE invariants — same filter as CI step **Run generator smoke tests** |
| `bats tests/agtoosa.bats -f '@smoke'` | The fast smoke tier (~70 tests, ~20s) — the same filter CI and `test-fast.sh` run |
| `bats tests/agtoosa.bats -f 'DEV-XXX'` | Story- or prefix-scoped regression |
| `bats tests/agtoosa.bats -f '@regression'` | Ship-wave SR tests (version matrix via TSV; not in curated CI smoke) |
| `bats tests/agtoosa.bats -f 'DEV-152\|BCP-'` | DEV-152 consolidation contract (pin count, `@regression` tagging, TSV lib) |

**Tiers (DEV-153):** `@smoke` = fast PR gate (≤75 tests, <300ms each, one per lane group); `@regression` = ship-wave SR tests and slow integration tests (>2s), run on pushes to `main` and before release; untagged = full-suite only (`bats tests/agtoosa.bats`). When adding a test, tag it `@smoke` only if it is fast and guards a core lane; keep the `@smoke` count ≤75. See `docs/AgToosa_TestPlan.md`.

**CI `validate` vs `test-fast.sh`:** Both run template completeness and the `@smoke` filter. PR CI (`.github/workflows/ci.yml` → job `validate`) also runs ShellCheck on `agtoosa.sh`, `bootstrap.sh`, and `lib/*.sh`; blocks legacy one-file README install snippets; validates **optional** template paths from `OPTIONAL_TEMPLATE_FILES` in `lib/config.sh`; and checks bash ↔ PowerShell version parity only (not `packaging/npm/package.json`). `test-fast.sh` adds npm version parity and skips ShellCheck, README guard, and optional-template steps. A green local `test-fast.sh` does not imply a green `validate` job — push or run ShellCheck locally before generator shell changes.

| Check | CI `validate` | `scripts/test-fast.sh` |
|-------|---------------|------------------------|
| ShellCheck | Yes | No |
| README install command guard | Yes | No |
| Version parity bash / ps1 / npm | bash + ps1 only | bash + ps1 + npm |
| Required template files | Yes | Yes |
| Optional template files (`OPTIONAL_TEMPLATE_FILES`) | Yes | No |
| Product Truth + `product-truth.bats` | Always | When `python3` and contract exist |
| Curated `@smoke` filter | Yes | Yes |

Windows coverage is separate: CI job `windows-smoke` exercises `agtoosa.ps1` registry and PSScriptAnalyzer gates.

## PR hygiene checks (maintainer)

Pull requests to `main` run **PR Hygiene Checks** (`.github/workflows/branch-protection.yml`). The workflow uses a single `pr-hygiene` job with three sequential steps (consolidated from four separate jobs to reduce check noise):

| Step | Hard fail? | Rule |
|------|------------|------|
| Check PR has at least one label | Yes | At least one label (e.g. `bug`, `enhancement`, `documentation`, `chore`) |
| Check PR has description | Yes | Non-empty PR body |
| Check PR links to issue | No | Warns when body lacks `Closes #`, `Fixes #`, or `Resolves #` |

**Auto-label interaction:** `.github/workflows/auto-label.yml` applies heuristic labels on `pull_request` `opened`/`edited`. Those labels land **after** the hygiene job starts, so the label step must not read `github.event.pull_request.labels` from the triggering payload (DEV-154). It polls live state with `gh pr view … --json labels` up to six times (5s apart) so a slower auto-label run still satisfies the gate.

**Triggers:** `pull_request` to `main` only — no `push` trigger (saves Actions minutes; avoids empty failed runs from the pre–DEV-029 era). This repo does not configure GitHub branch rulesets on the private plan; hygiene checks are advisory gates, not enforced branch protection.

**Validation:** `bats tests/agtoosa.bats -f 'DEV-029|DEV-154'`. Historical push-safe layout (`push-main-ok`, separate `require-*` jobs) lives in archived `docs/archived/spec-DEV-029.md` only.

## GitHub Issues sync (maintainer)

Master-Plan edits on `main` trigger `.github/workflows/agtoosa-issues-sync.yml` (GIP bats preflight, then live `gh` upsert). Canonical workflow doc: `docs/AgToosa_TrackerSync.md` → **publish**, **Milestone assignment**, and **CI automation**.

| Check | Command |
|-------|---------|
| Issues-sync regression | `bats tests/agtoosa.bats -f 'GIP-'` (same preflight as CI) |
| Closed milestone + awaiting-release semantics | `bats tests/agtoosa.bats -f 'GIP-013|GIP-014'` |
| Dry-run manifest only | `bash scripts/agtoosa-issues-sync.sh --path . --dry-run` |

**Pitfall:** Archived **closed** milestones remain the manifest title after ship. Apply must reuse them by number (`state=all` lookup); otherwise the job can 422 and skip all issue updates. Done-but-unreleased stories must include **`awaiting next release`** in the Status column or Issues close early.

### Historical version scheme (5.x → 0.x renumber)

AgToosa shipped on a `5.3.x` line, then renumbered to `0.3.x` (see `CHANGELOG.md` [0.3.63]). Numeric semver would treat `0.3.62` as a downgrade from `5.3.61`.

`lib/version.sh` (`version_lt`, downgrade guard) and `lib/migrate.sh` (`is_major_migration`) share a one-time exception: installed **1.x–5.x** is treated as older than target **0.x**, and the reverse crossing is not a MAJOR migration. A **0.x** install updating to a future **1+** generator is treated as an upgrade (not blocked by the downgrade guard); cross-major wizard rules apply when `is_major_migration` is true. Genuine downgrades within `0.x` and bogus future markers are still blocked. Bats: `UPG-012`, `UPG-013`, migration wizard (`MWZ-*`, DEV-091).

## Validation

- During development and PR iterations, run `bash scripts/test-fast.sh` or the smoke filter (`bats tests/agtoosa.bats -f '@smoke'`), or targeted story coverage (`bats tests/agtoosa.bats -f 'DEV-XXX'`). Reserve unscoped `-f '@smoke'` and full `bats tests/agtoosa.bats` (1,290+ tests) for pre-release validation.
- Use narrow `bash agtoosa.sh --help`, `--version`, `--list-template-files`, or `--update` checks when they directly cover the touched surface.
- After touching verifier or maintain helpers: `bash agtoosa.sh --verify .` and `bash docs/agtoosa-verify.sh --strict` on this repo. Use `--doctor` against a generated fixture (doctor checks `Docs/`, not maintainer `docs/`).
- After changing `lib/maintain.sh` uninstall paths: run focused bats (`-f "DEV-073"` or `-f "UN"`) before the full suite.
- For registry or bootstrap changes: exercise `--registry install` with a test pack and confirm tar-slip rejection, denylist blocking, and preview output.
- For documentation-only or agent-config-only changes, verify that each native entry file points to this guide and that no frontmatter errors were introduced.
- For Cursor Project Intake / NL intent verification on a downstream install: `bash scripts/cursor-intake-fixture.sh` then open the printed path in Cursor (do not install into this repo). CI exercises the same path via bats **FIX-001** (`bats -f FIX-001`).

## Cursor dogfood (generator repo)

This repository commits maintainer Cursor wiring at the repo root using `docs/` paths (not `Docs/`):

| Path | Role |
|------|------|
| `.cursor/rules/agtoosa-maintainer-core.mdc` | Always-on Project Intake + Lifecycle Compass for maintainer work |
| `.cursor/commands/agtoosa-spec.md` | Slash command → `docs/AgToosa_Spec.md` |
| `.cursor/commands/agtoosa-build.md` | Slash command → `docs/AgToosa_Build.md` |
| `.cursor/commands/agtoosa-next.md` | Slash command → `docs/AgToosa_Next.md` |
| `.cursorrules` | Short maintainer entry + intake pointer |

Downstream installs receive the full pack from `template/.cursor/` via `agtoosa.sh`. Use `bash scripts/cursor-intake-fixture.sh` to create a disposable test project — never target the generator source tree.

## Skill Routing

When the user's request matches an available skill, invoke it via the Skill tool. When in doubt, invoke the skill.

Key routing rules:
- Product ideas/brainstorming → invoke /office-hours
- Strategy/scope → invoke /plan-ceo-review
- Architecture → invoke /plan-eng-review
- Design system/plan review → invoke /design-consultation or /plan-design-review
- Full review pipeline → invoke /autoplan
- Bugs/errors → invoke /investigate
- QA/testing site behavior → invoke /qa or /qa-only
- Code review/diff check → invoke /review
- Visual polish → invoke /design-review
- Ship/deploy/PR → invoke /ship or /land-and-deploy
- Save progress → invoke /context-save
- Resume context → invoke /context-restore

## Expected Output

- Brief findings or plan.
- Minimal set of changes.
- Exact validation performed.
- Open questions only if they block correctness.

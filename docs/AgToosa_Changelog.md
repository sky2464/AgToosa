# AgToosa Changelog

All notable changes to this project will be documented in this file.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), versioned per [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [0.3.64] — 2026-12-06

Patch release: bats tiering and version-pin consolidation (DEV-152, DEV-153), PR hygiene label fix (DEV-154), unrecognized-command fallback guidance (DEV-155), and Issues sync fixes.

### Changed

- **DEV-153 — Bats tiering & smoke-set extraction.** `@smoke` trimmed from 230 to 70 fast tests (~20s sequential); slow integration tests moved to the `@regression` tier. PR CI and `scripts/test-fast.sh` now run `bats tests/agtoosa.bats -f '@smoke'`; pushes to `main` also run `-f '@regression'`. See `docs/AgToosa_TestPlan.md`.
- **DEV-152 — Bats version-pin consolidation.** Ship-regression release versions moved to `tests/fixtures/ship-regression-versions.tsv` with helpers in `tests/lib/ship-regression.bash`; ship-wave SR tests tagged `@regression`; BCP-001–BCP-005 contract tests added. Maintainer loop: `bats tests/agtoosa.bats -f 'DEV-152|BCP-'`.
- **CI validate job and maintainer fast path share a curated smoke filter (#146).** `.github/workflows/ci.yml` and `scripts/test-fast.sh` run `bats tests/agtoosa.bats -f '@smoke (BCL|PN|WP2|ACC|NET|PSP|CORE)'` instead of the full `@smoke` tag set (~230 tests). Maintainer guide documents the split, `pip install -r .github/requirements-dev.txt` for local BCL/jsonschema parity, Windows `windows-smoke` job, and the 5.x→0.x version-scheme exception in `lib/version.sh` / `lib/migrate.sh`.

### Fixed

- **Issues sync failed on every Master-Plan push (HTTP 422).** The milestone lookup in `lib/github-issues-sync.sh` listed only open milestones, so a closed milestone with the manifest title was re-created, rejected, and the job stopped before updating any issue. The lookup now includes closed milestones, and issues are assigned to the milestone by number, because `gh issue --milestone` resolves only open milestones. A story whose status says it is awaiting its next release (for example DEV-155 after #179) stays open instead of closing as shipped. Bats: DEV-147 GIP-013, GIP-014.
- **Dependabot high-severity vulnerabilities in `docs/media/agtoosa-hero` (#141).** Resolved 5 high-severity Dependabot security advisories (`security/dependabot/4`–`8`) in the Remotion media project by bumping `nanoid` (3.3.16 → 3.3.18, fixing GHSA-2v37-7h3g-55p8 / alert 4), `fast-uri` (3.1.5 → 3.1.7, fixing GHSA-5jgf-p345-68v8, GHSA-f65p-4m7j-42xc, GHSA-fph4-wmhf-6fwf, GHSA-jqff-g426-hqxp / alerts 5–8), and `js-yaml` (4.3.1 → 4.3.2, fixing GHSA-2883-xcg3-v3hh). Added `npm` ecosystem updates for `docs/media/agtoosa-hero` to `.github/dependabot.yml` to prevent automated update failures.
- **PR hygiene label check raced `auto-label.yml` (DEV-154).** `require-labels` now re-fetches the PR's current labels from the GitHub API with a bounded retry instead of trusting the `pull_request` event's label snapshot, which was almost always empty at check time since `auto-label.yml` applies labels moments later on the same event. Bats: DEV-154 T-001–T-003. Closes #156.
- **ShellCheck Security Scan false positives in `lib/tracker-discover.sh` (#160).** `_resolve_discovery_input`, `tracker_discover`, and `tracker_status_check` each declared a `local items` holding a jq JSON string, colliding by name with the real bash array `items` in `_discover_repo_plan_items` and tripping SC2178/SC2128 across the whole file. Renamed the JSON-string locals to `items_json` to remove the collision; the required weekly `ShellCheck Security Scan` job now passes. Bats: DEV-141 TBS-001–TBS-010, DEV-143 TUS-001–TUS-008 (all green, unchanged behavior).
- **No fallback guidance when a native `/agtoosa-*` command isn't recognized (DEV-155).** A user hitting `/agtoosa-init` in a Claude surface that doesn't load the CLI's `.claude/commands/` picker (e.g. a web or non-interactive session) had no path forward, even though the underlying `Docs/AgToosa_Init.md` workflow is plain-language and has no CLI dependency. Every platform entry point (`CLAUDE.md`, `.cursorrules`, `.windsurfrules`, `AGENTS.md`, `OPENCODE.md`, `.github/copilot-instructions.md`) now documents a plain-language fallback, the generator's post-install "Next steps" output prints the same tip, and `Docs/AgToosa_Agent.md` → Project Intake Protocol codifies it centrally.
- **Historical 5.x installs blocked by MAJOR migration wizard on `--update` (dc5d81a regression).** Treating the 5.x→0.x renumbering as a DEV-091 MAJOR delta forced `--accept-breaking` and an interactive confirm for installs still recording `5.x` in `Docs/.agtoosa-version`, even though the downgrade guard already allows that crossing as a normal update. `is_major_migration` now skips the wizard for that path; MWZ bats use a synthetic 0.2.0→1.0.0 major scenario. Bats: UPG-012, UPG-013, MWZ-001–MWZ-010.
- **Issues sync crashed on every new story (`gh issue create --json`).** `gh issue create` has no `--json` flag, so the sync job printed usage and exited 1 whenever a Master-Plan row needed a new issue. `lib/github-issues-sync.sh` (and the template mirror) now reads the new issue number from the URL that `gh issue create` prints; the mock `gh` used by bats mirrors that output (#193).
- **Remaining high-severity advisories in `docs/media/agtoosa-hero`.** Two Dependabot update PRs failed because `ws` is pinned to a vulnerable 8.21.0 by `@remotion/renderer`. The media project now overrides `ws` to `^8.23.1` and the lockfile was refreshed (`cross-spawn`, `fast-uri`, `postcss-selector-parser`, `source-map-js`, `terser`, `zod`); `npm audit` reports 0 vulnerabilities and `tsc --noEmit` passes.
- **README install-pin bats drift.** `README-REF` in `tests/fixtures/ship-regression-versions.tsv` still read `0.3.62` after v0.3.63 updated the README, so the full-suite RMF-001 and INS-001 tests failed. The fixture now tracks the release pin.
- **Issues sync failed creating the first issue for a story (`could not add label`).** Every story gets its own `agtoosa:DEV-NNN` upsert label, and `gh issue create --label` refuses labels that do not exist yet, so the sync job exited 1 on the first new story after #193. `lib/github-issues-sync.sh` (and the template mirror) now creates each label before using it. Bats: DEV-147 GIP-015.

---

## [0.3.63] — 2026-08-24

Feature release: corporate/EDR runtime release asset, plus a version-scheme downgrade-guard fix.

### Added

- **Corporate runtime release asset (DEV-150).** Every release now publishes `agtoosa-runtime-vX.Y.Z.tar.gz` — just `agtoosa.sh`, `agtoosa.ps1`, `lib/`, and `template/` — as a materially smaller, corporate/EDR-friendly alternative to the full source archive; verify against the release `SHA256SUMS`, then extract and run directly (no bootstrap step, no in-memory script execution). Bats: RTA-001–RTA-007.

### Fixed

- **Historical 5.x installs blocked from updating into the renumbered 0.x line.** Renumbering `AGTOOSA_VERSION` from the `5.3.x` line to `0.3.x` (v0.3.62) made the downgrade guard refuse `--update`/`-Update` on any install still recording a `5.x` version marker, since `0.3.62` reads as numerically older. Scoped a one-time exception to AgToosa's actual historical majors (1–5) so that boundary crossing is treated as a normal update; genuine downgrades (including bogus/future markers and downgrades within the 0.x line) are still blocked. Bats: UPG-012, UPG-013.

---

## [0.3.62] — 2026-08-02

Patch release: pipe bootstrap project path prompt ([#99](https://github.com/sky2464/AgToosa/issues/99)).

### Fixed

- **Pipe bootstrap project path prompt.** `curl | bash` install no longer exits before the user can enter a project path; prompts read from `/dev/tty` when stdin is the script stream. Empty path defaults to `.` with clearer Enter/current-folder guidance (DEV-149 B33-001–B33-005; PR #100).

---

## [0.3.62] — 2026-08-02

Patch release: pipe bootstrap project path prompt ([#99](https://github.com/sky2464/AgToosa/issues/99)).

### Fixed

- **Pipe bootstrap project path prompt.** `curl | bash` install no longer exits before the user can enter a project path; prompts read from `/dev/tty` when stdin is the script stream. Empty path defaults to `.` with clearer Enter/current-folder guidance (DEV-149 B33-001–B33-005; PR #100).

---

## [0.3.61] — 2026-08-02

Patch release: bootstrap macOS bash 3.2 nounset fix ([#94](https://github.com/sky2464/AgToosa/issues/94)).

### Fixed

- **Bootstrap on macOS bash 3.2.** Pipe install with `--ref` only no longer fails with `forwarded_args[@]: unbound variable` under `set -u` (DEV-148 B32-001/B32-002; PR #95).

---

## [0.3.60] — 2026-08-01

Patch release: DEV-147 — Tracker CI Publish Hardening; DEV-148 — One-Line Install Hardening; DEV-149 — Issues-Sync README Guard.

### Fixed

- **DEV-149 — Issues-sync README guard.** Dry-run skips `--readme`; single END marker on repeat publish; GIS-011/012.
- **DEV-148 — One-line install hardening.** AV-safe install paths; readme-reference troubleshooting; INS-001–004.

### Added

- **DEV-147 — Tracker CI publish hardening.** `lib/github-issues-sync.sh`; doctor GIP-003; GIP-001–GIP-010 bats.

---

## [0.3.59] — 2026-07-28

Patch release: DEV-145 — Tracker Bootstrap Apply; DEV-146 — README First-Visit Simplification.

### Added

- **DEV-145 — Tracker bootstrap apply.** `bootstrap --apply` with dry-run default, selective `accept`, `--apply-all-new-external`, DEV ID allocation, title normalization, transaction journal; TBA-001–TBA-010 bats.

### Changed

- **DEV-146 — README first-visit simplification.** Tagline, Windows quick install, section reorder; readme-reference depth; RMF-001–003 bats.

---

## [0.3.58] — 2026-07-28

Patch release: DEV-144 — Operational Gitignore Auto-Merge.

### Added

- **DEV-144 — Gitignore auto-merge.** Marker-bounded `.gitignore` block on install/update; doctor GIG-003/GIG-004; operational-only scope (`.agtoosa/`, `.worktrees/`, `*.bak.*`); GIG-001–GIG-008 bats.

---

## [0.3.57] — 2026-07-28

Patch release: DEV-143 — Tracker Unlinked Status Finding.

### Added

- **DEV-143 — Tracker status-check.** `--tracker status-check` CLI; `.agtoosa/tracker/` cache auto-merge; `AgToosa_Status.md` Info finding + Part 5.5 row; TUS-001–TUS-008 bats.

---

## [0.3.56] — 2026-07-28

Patch release: DEV-142 — GitHub Surface Audit & Community Profile.

### Added

- **DEV-142 — GitHub surface audit.** Manifest + local/live audit scripts; GITHUB-SURFACES runbook; issue template config; labels sync from manifest; CI surface-audit workflow; GSA-001–GSA-010 bats.

---

## [0.3.55] — 2026-07-28

Patch release: DEV-141 — Tracker Discovery & Bootstrap.

### Added

- **DEV-141 — Tracker discover/bootstrap.** `--tracker discover` and `--tracker bootstrap`; proposal-only bootstrap with Master-Plan mutation guard; GitHub/Linear/repo-plans envelopes; TBS-001–TBS-010 bats.

---

## [0.3.54] — 2026-07-28

Patch release: DEV-140 — Help vs Next disambiguation hardening.

### Fixed

- **DEV-140 — Help vs Next disambiguation.** PROGRESS vs `/agtoosa-help next` table; forbidden closure anti-patterns; adapter hardening; `progress-continuation-proof` BCL scenario; NLX-009–013 bats; ADR-019 amended.

---

## [0.3.53] — 2026-07-28

Patch release: DEV-138 — Main CI Health.

### Fixed

- **DEV-138 — Main CI health.** Product Truth inventory `20 commands x 6 targets` (PTC-002); rename `Sanitize-PlatformMenuInput` → `ConvertTo-PlatformMenuInput` for PSScriptAnalyzer PSUseApprovedVerbs; CIH-001–004 bats.

---

## [0.3.52] — 2026-07-28

Patch release: DEV-139 — GitHub Issues PM Bridge (Phased B).

### Added

- **DEV-139 — GitHub Issues PM bridge.** `--tracker publish` and `--tracker intake` render local manifests and proposals; `agtoosa-issues-sync.yml` mirrors Master-Plan to GitHub Issues on `main`; community intake workflow with backlog draft proposals; README `AGTOOSA-ROADMAP` block; template opt-in workflow example; GIS-001–GIS-010 bats.

---

## [0.3.51] — 2026-07-28

Patch release: DEV-137 — Security Scanning CI health.

### Fixed

- **DEV-137 — Security Scanning CI health.** Resolve ShellCheck SC2207/SC2178 failures blocking Security Scanning workflow; SSC-001–004 regression bats; verified green workflow run on `main`.

---

## [0.3.50] — 2026-07-28

Patch release: DEV-136 — IDE host mode bridge for spec and review.

### Changed

- **DEV-136 — IDE Host Mode Bridge.** Map `/agtoosa-spec` and `/agtoosa-review` planning windows to native IDE plan mode; auditable `HOST-MODE:` handoff to Agent/Auto for artifact writes; ADR-020; product-truth `host_mode_policy`; supersede Compass plan-mode block; IDE-001–012 bats.

---

## [0.3.49] — 2026-07-28

Patch release: DEV-135 — natural-language continuation routes to `/agtoosa-next`.

### Changed

- **DEV-135 — NL continuation.** `PROGRESS` semantic class and Continuation Context Contract in Agent, Next, core rules, and ADR-019; context-aware disambiguation for `next`/`okay`/`do it`; blocked-state routing in Next Step 1b; NLX-001–008 bats.

---

## [0.3.48] — 2026-07-28

Patch release: DEV-134 — README hero media pass (catch-up formalization).

### Changed

- **DEV-134 — Hero media.** Slower ReadmeLoop workflow GIF with captions, `WorkflowSummaryScene`, Manrope + IBM Plex Mono typography; `verify:checkpoint` contract; MED-001–004 bats.

---

## [0.3.47] — 2026-07-28

Patch release: DEV-133 — GitHub branch hygiene for Cursor agent sprawl.

### Added

- **DEV-133 — Branch hygiene.** Maintainer `scripts/cleanup-github-branches.sh` (dry-run default, `cursor/` prefix filter, main/master denylist); weekly `.github/workflows/branch-hygiene.yml`; runbook in `docs/agtoosa-maintainer.md`; BRH-001–006 bats.

---

## [0.3.46] — 2026-07-27

Patch release: DEV-132 — Preserve Evidence JSONL on re-install and update.

### Fixed

- **DEV-132 — Evidence JSONL preservation.** Centralize project-owned Docs in `agtoosa_is_project_owned_doc()`; preserve `Docs/agtoosa-evidence.jsonl` on install, update, reinstall, uninstall, and plan paths (Bash + PowerShell); EVJ-001–006 bats.

---

## [0.3.45] — 2026-07-27

Patch release: DEV-131 — Sequential Approval + Release Publication Gate.

### Added

- **DEV-131 — Sequential Approval.** `/agtoosa-next` completes spec, review, and ship deploy approval gates in one invocation when readiness checks pass; post-ship idle routing scans backlog or prints cold-start recommendations (NXT-013–015).
- **Release publication gate.** Maintainer `deploy_command` in tech-stack; ship forbids `Release X shipped` until git tag + `deploy_verify` succeed; `check_release_tag_published` in launch readiness (RL-001–004).

---

## [0.3.44] — 2026-07-27

Patch release: DEV-130 — BCL Hardening & CI Wiring; Sivarena UX follow-up (UPG-010/011).

### Changed

- **DEV-130 — BCL hardening.** Jsonschema validation for scenario corpus/run JSON; `scenario-run.json` for all six platforms; BCL `@smoke` in CI fast path; `requirements-dev.txt`; BCL-014–BCL-015 bats; DEV-121 test plan sync.
- **Upgrade UX follow-up.** Staged-count banner with expected update estimate; Copilot detection from `.github/instructions/agtoosa-*`; UPG-010–UPG-011 bats.

---

## [0.3.43] — 2026-07-26

Patch release: DEV-129 — Smart Upgrade UX Polish.

### Changed

- **DEV-129 — Upgrade UX polish.** Compact cleanup plan/apply by default (`--cleanup --verbose` for full lists); clearer platform replace prompt with removed-platform echo; narrowing confirmation before apply; backup/gitignore + prepared-vs-updated copy; `/agtoosa-update` nudge on upgrade; UPG-008–UPG-009 and CLN-018–CLN-019 bats.

---

## [0.3.42] — 2026-07-26

Patch release: DEV-128 hotfix — interactive upgrade platform prompt.

### Fixed

- **DEV-128 hotfix.** Restore `read -rp` for the upgrade `Platforms:` prompt on macOS (v0.3.41 `read -e` hid the prompt and blocked input); UPG-007 regression.

---

## [0.3.41] — 2026-07-26

Patch release: DEV-128 — Smart Upgrade Platform Selection & Version Guards.

### Fixed

- **DEV-128 — Smart upgrade UX.** Platform digits on upgrade **replace** the active set (not union-add); downgrade guard blocks when generator is older than installed; menu input sanitizes escape sequences; Bash + PowerShell parity; UPG-001–UPG-006 bats.

---

## [0.3.40] — 2026-07-26

Patch release: DEV-124 — Cross-Framework Interchange.

### Added

- **DEV-124 — Cross-Framework Interchange.** Interchange manifest + loss-report schemas; four fixture-based providers (Spec Kit, OpenSpec, BMAD, Kiro-style); `agtoosa-interchange-export.sh`, `agtoosa-interchange-import.sh`, `agtoosa-interchange-assess.sh`; suggest-only default with opt-in `--strict`; CFI-001–CFI-012 bats; ADR-024 Accepted.

---

## [0.3.39] — 2026-07-26

Patch release: DEV-123 — Guarded Portable Execution.

### Added

- **DEV-123 — Guarded Portable Execution.** Execution capsule + capsule-return schemas; `lib/capsule.sh` + manual-handoff exporter; `agtoosa-capsule-pack.sh`, `agtoosa-capsule-verify.sh`, `agtoosa-capsule-return.sh`; suggest-only default with opt-in `--strict`; GPE-001–GPE-012 bats; ADR-023 Accepted.

---

## [0.3.38] — 2026-07-26

Patch release: DEV-122 — Change-Aware Adaptive Delivery.

### Added

- **DEV-122 — Change-Aware Adaptive Delivery.** Drift baseline/report + context-compilation schemas; `git-inventory` provider; `agtoosa-drift-assess.sh` + `agtoosa-context-compile.sh`; suggest-only default with opt-in `--strict`; DIA-001–DIA-012 bats; ADR-022 Accepted.

---

## [0.3.37] — 2026-07-26

Patch release: DEV-120 — Delivery Proof Fabric.

### Added

- **DEV-120 — Delivery Proof Fabric.** Evidence Provenance v2 contract; proof-graph schema; `local-hash` provider; `agtoosa-proof-verify.sh`; pilot `proof-graph-DEV-119.json`; DPF-001–DPF-012 bats; ADR-020 reaffirmed.

---

## [0.3.36] — 2026-07-26

Patch release: DEV-126 — Spec Interview Hardening.

### Added

- **DEV-126 — Spec Interview Hardening.** Validation floor, turn-stop, findings artifact, adapter parity; DEV-126 T-001–T-008 bats.

---

## [0.3.35] — 2026-07-26

Patch release: DEV-125 — /agtoosa-next Lifecycle Dispatcher.

### Added

- **DEV-125 — /agtoosa-next Lifecycle Dispatcher.** `AgToosa_Next.md`; six platform adapters; `command.next` product-truth; route-hint `spec_approved`; NXT-001–NXT-012 bats; ADR-019 Accepted.

---

## [0.3.34] — 2026-07-26

Patch release: DEV-121 — Behavioral Conformance Lab.

### Added

- **DEV-121 — Behavioral Conformance Lab.** Versioned scenario corpus; universal `lifecycle-compass-proof` × six platforms; `agtoosa-scenario-run.sh` + `agtoosa-scenario-verify.sh`; golden fixtures; DEV-094/096/101 cross-links; BCL-001–BCL-013 bats; ADR-021 Accepted.

---

## [0.3.33] — 2026-07-26

Patch release: DEV-127 — README Experience Refresh.

### Added

- **DEV-127 — README Experience Refresh.** Motion-first short README (~121 lines); `docs/guides/readme-reference.md` and `architecture-overview.md` deep dives; Remotion hero GIF + animated SVG under `docs/media/agtoosa-hero/`; RMH-001–009 bats; wiki home refresh.

---

## [0.3.32] — 2026-07-26

Patch release: DEV-119 — Recoverable Project Transaction.

### Added

- **DEV-119 — Recoverable Project Transaction.** Gitignored `.agtoosa/transactions/` journal with pre-image snapshots; late-commit rollback in `apply_commit_staging`; `agtoosa.sh --transaction-recover` and `--transaction-status`; RPT-001–RPT-012 bats; ADR-018 Accepted.

---

## [0.3.31] — 2026-07-25

Patch release: cross-model review consent and workflow policy.

### Added

- **Cross-model consent and model ceiling.** `workflow.md` keys `cross_model` and `reviewer_model` (defaults: `recommended`, `parent`); mandatory user-visible consent before reviewer subagents; reviewer must not exceed parent session model tier without explicit approval; same-model read-only subagent is valid; CM-008 bats.

---

## [0.3.30] — 2026-07-22

Patch release: DEV-118 — Product Truth & Adapter Contract.

### Added

- **DEV-118 — Product Truth & Adapter Contract.** Closed `contracts/product-truth-v1.json` schema; maintainer-only inert checker/renderer (`scripts/product-truth.py`); managed truth blocks on 19 commands × six native targets; governed capability claims with freshness boundaries; Windows bootstrap exact-ref validation; CI Product Truth gate plus adjacent PN/WP2/ACC/NET/PSP/CORE regressions; PTC-001–PTC-012 `@smoke` bats; ADR-015–ADR-017.

---

## [0.3.29] — 2026-07-14

Patch release: DEV-117 — Cycle Continuity Guard.

### Added

- **DEV-117 — Cycle Continuity Guard.** Bounded `Cycle state` Project Charter vocabulary (`Active` / `Idle — <reason>`); verifier Gate 3 recognizes explicit idle empty cycles without `G3-idle`; `/agtoosa-status` treats intentional idle as Info with no empty-cycle Plan Completeness deduction while retaining independent risk findings; CCG-001–CCG-005 bats with smoke tags.

---

## [0.3.28] — 2026-07-12

Patch release: DEV-116 — AgToosa Lifecycle Compass.

### Added

- **DEV-116 — AgToosa Lifecycle Compass.** Replaced Natural Language Intent Map with Lifecycle Compass semantic intent classes; added `--route-hint --format json` status formatting support in generator and PowerShell wrapper; added CMP-001–CMP-007 bats integration tests.

---

## [0.3.27] — 2026-07-12

Patch release: DEV-115 — `--cleanup` safety follow-up.

### Added

- **DEV-115 — `--cleanup` safety follow-up.** `--only backups` limits housekeeping to merge backups; preserve deep-merged `.claude/settings.json` when Claude is deselected; CLN-015–CLN-017 bats; `AgToosa_Update.md` guidance.

## [0.3.26] — 2026-07-12

Patch release: DEV-113 — Cursor intake hardening + fixture parity.

### Changed

- **DEV-113 — Cursor intake hardening.** FIX-001 exercises `cursor-intake-fixture.sh`; CIT-002–CIT-004; CLAUDE.md NL map parity; `AGTOOSA_SHIP_DIR` ship test isolation.

---

## [0.3.25] — 2026-07-12

Patch release: DEV-114 — `--cleanup` false-positive hotfix.

### Fixed

- **DEV-114 — `--cleanup` false positives.** Copilot/VS Code shared prompts no longer misclassified; `Docs/AgToosa_TestPlan-*` preserved; CLN-012–CLN-014.

---

## [0.3.24] — 2026-07-12

Patch release: DEV-112 — Smart Apply UX Polish + `--cleanup`.

### Added

- **DEV-112 — Smart Apply UX Polish.** Quiet upgrade output; platform legend with checkmarks; context-aware next steps; SAU-011–SAU-017.
- **DEV-112 — `--cleanup` housekeeping.** Opt-in removal of merge backups, orphan docs, and deselected platform files; CLN-001–CLN-011.

## [0.3.23] — 2026-07-12

Patch release: DEV-111 — Smart One-Command Install UX.

### Added

- **DEV-111 — Smart One-Command Install UX.** Auto-detect upgrade on re-run; `Found:` platform detect + optional add; `smart_apply()` unified path; smart per-file preserve/refresh; human summary buckets; `--force` hidden from interactive UX; PS1 parity; SAU-001–SAU-010 bats.

## [0.3.22] — 2026-07-12

Patch release: DEV-110 — AgToosa Project Intake.

### Added

- **DEV-110 — AgToosa Project Intake.** Dual-mode freeform PM classifier (soft expedite + hard gate); always-on `agtoosa-core.mdc`; Project Intake Protocol in Agent.md; Standing Corrections in `workflow.md`; ADR-013; INT-001–INT-012 bats.

## [0.3.21] — 2026-07-12

Patch release: DEV-109 — Lifecycle Next-Step Sync + Multi-Spec Clarity.

### Added

- **DEV-109 — Lifecycle Next-Step Sync + Multi-Spec Clarity.** Dual-line phase close (`Next:` lifecycle command + `SYNC:` pulse); `agtoosa.sh --status-line` and `agtoosa.ps1 -StatusLine` read-only Master-Plan parse; multi-spec intake + clarity tags (`ready` · `sa-ready` · `needs-interview`); repeating soft-cap interview budget; ADR-012; LNS-001–LNS-010 bats.

## [0.3.20] — 2026-07-12

Patch release: DEV-107 + Rev4 Wave 3 (DEV-095, DEV-096, DEV-098, DEV-099, DEV-101, DEV-102, DEV-103, DEV-104, DEV-106).

### Added

- **DEV-107 — Agent-Instructed Orchestration Brain.** Canonical `AgToosa_Orchestration.md` (inventory → lane plan → merge); step-0 hooks in Spec/Build/Review/Ship/Agent/Quickref/subagent guide; `lib/config.sh` registration; ORB-001–ORB-008 bats.
- **DEV-096 — Pack Validation CI.** `pack-validate.yml` + `scripts/validate-official-packs.sh`; manifest/SHA/fixture parity; PV-001–008 bats.
- **DEV-095 — Official Pack Expansion (5-pack max).** `official-react` + `official-security` pilots; inventory/checklist updates; OPE-001–010 bats.
- **DEV-104 — `--reinstall --clean` (ADR-004 Option C).** `lib/reinstall.sh`; archive + confirmation gate; bash/PS1 parity; RCL-001–008 bats.
- **DEV-098 — Navigation by User Job.** `docs/index.md` Start/Use/Trust/Adapt/Maintain nav; NAV-001–008 bats.
- **DEV-099 — Core vs Optional Pack Boundary.** `AgToosa_Core_Contract.md`; CORE-001–006 bats.
- **DEV-101 — Verified vs Community Pack Labeling.** Registry trust surface; TRUST-001–006 bats.
- **DEV-102 — Offline and Network-Dependency Matrix.** `AgToosa_Network_Matrix.md`; NET-001–006 bats.
- **DEV-103 — External Registry Publication Runbook.** `registry-external-publication-runbook.md`; PUB-001–007 bats.
- **DEV-106 — Built with AgToosa Showcase.** `built-with-agtoosa.md`; SHOW-001–007 bats.

## [0.3.19] — 2026-07-12

_Superseded by [0.3.20] batched ship — DEV-107 included in 0.3.20._

## [0.3.18] — 2026-07-12

Patch release: Rev4 Wave 1b/2 remainder (DEV-089, DEV-091, DEV-093, DEV-100).

### Added

- **DEV-089 — Evidence-Profile Verifier Gates.** Verifier Gate 7 after Gate 6; opt-in `.agtoosa/evidence.yml`; guided/evidenced WARN semantics; EPV-001–009 bats.
- **DEV-091 — Migration Wizard + Rollback Manifest.** MAJOR update gate; `--accept-breaking`; `.agtoosa/rollback/` manifests; MWZ-001–010 bats.
- **DEV-093 — Install State File + Lock Reconciliation.** `lib/state.sh` + `lib/lock.sh`; gitignored `.agtoosa/state.json`; STF-001–009 bats.
- **DEV-100 — Shared JSON Output for Install/Registry.** Catalog plan/info `--format json` reusing DEV-090 schema; JIO-001–007 bats.

## [0.3.17] — 2026-07-12

Patch release: Rev4 Wave 1a (DEV-086, DEV-090, DEV-105).

### Added

- **DEV-086 — Canonical Proof Product Experience.** README primary proof CTA; first-15 verifier success step; `tests/fixtures/proof-journey/`; launch-readiness proof-journey checks; PRF-001–009 bats.
- **DEV-090 — Unified Install/Update Plan Engine.** `lib/plan.sh` shared categorization; dry-run/`--format json` plan schema; Init/Update lock path `Docs/agtoosa-lock.json`; PLN-001–009 bats.
- **DEV-105 — PowerShell Maintain + Update Parity.** `-Verify`/`-Doctor`/`-Uninstall`; `-Update` delegates to bash `run_update`; Pester maintain suite; PSP bats.

## [0.3.16] — 2026-07-12

Patch release: Rev4 Wave 2 (DEV-092, DEV-094, DEV-097).

### Added

- **DEV-092 — Transactional Apply + Idempotency.** `lib/apply.sh` staging/hash-skip/summary helpers; install/update Docs path uses `apply_copy_if_changed`; TAP-001–008 bats.
- **DEV-094 — Assistant Compatibility Contract.** `AgToosa_Compatibility_Contract.md` Install/Render/Scenario tiers; AgentCapability cross-link (no matrix merge); ACC-001–008 bats.
- **DEV-097 — Framework Supply-Chain Threat Model.** `docs/security/framework-supply-chain-threat-model.md` + security README index; honest soft-warn signing boundary; FST-001–006 bats.

## [0.3.15] — 2026-07-12

Patch release: Rev4 Wave 1b (DEV-087, DEV-088).

### Added

- **DEV-087 — Delivery Evidence Contract + Profiles.** `AgToosa_Delivery_Evidence_Contract.md`; `.agtoosa/evidence.yml.example` + config index README; schema-only `agtoosa-evidence-profile-check.sh`; DEC-001–009 bats. Full profile gate enforcement remains DEV-089.
- **DEV-088 — Verifier and Doctor Machine Output.** `verify-result-v1` JSON schema; `agtoosa-verify.sh` / doctor `--format json`; Problem/Impact/Fix human findings; gate JSON step; VFJ-001–010 bats. VF-001/002 regression retained.

## [0.3.14] — 2026-07-11

Patch release: DEV-051 Tracker Sync Bridge.

### Added

- **DEV-051 — Tracker Sync Bridge.** `lib/tracker.sh` + `--tracker export|propose` CLI; `AgToosa_TrackerSync.md`; provider-neutral schema; six platform adapters; TS-001–TS-008 bats. Local export + proposal-only import — no live API sync.

## [0.3.13] — 2026-07-11

Patch release: post-ship hygiene (DEV-085).

### Changed

- **DEV-085 — Post-v0.3.12 release hygiene.** Restores ship-regression bats coverage (`bb8a8bd`) and reconciles `docs/Master-Plan.md` Completed This Cycle / Update Log / Epics after v0.3.12 ship drift.

## [0.3.12] — 2026-07-11

Patch release: wave 4 (DEV-058).

### Added

- **DEV-058 — Local Dashboard.** `agtoosa-dashboard.sh` Markdown/HTML stdout-only projection; `AgToosa_Dashboard.md`; DB-001–DB-008 bats. Read-only local; no hosted/CDN/telemetry.

## [0.3.11] — 2026-07-11

Patch release: wave 3 (DEV-052, DEV-056).

### Added

- **DEV-052 — Hook Automation Pack.** `AgToosa_Hooks.md`, Init/Update preview+approval, secret-safe exemplar, HK-001–HK-007 bats. No silent hook install.
- **DEV-056 — Retrospective Learning Loop.** `AgToosa_Retro.md` structured ship retro; proposal routing only via task/spec/amend; RL-001–RL-008 bats. No telemetry/ML/auto-enrollment.

## [0.3.10] — 2026-07-11

Patch release: wave 2 dependents (DEV-046, DEV-059).

### Added

- **DEV-046 — Optional Worktree Isolation.** `AgToosa_Worktree.md` dual-path; Build/Handoff/Import wiring; WT-001–WT-006 bats. Optional/agent-instructed (no automatic git worktree execution).
- **DEV-059 — Governance Policy-as-Code.** `AgToosa_GovernancePolicy.md`, inert example, deterministic checker, Handoff Applicable Policy, optional verifier WARN; GP-001–GP-009 bats. Missing policy stays healthy.

## [0.3.9] — 2026-07-11

Patch release: remaining-specs fan-out wave 1 (DEV-045, DEV-076, DEV-077, DEV-079, DEV-080, DEV-082, DEV-083, DEV-084).

### Added

- **DEV-045 — Work Package Wave DAG.** Normative `### 3.4 Work Package DAG` schema; Spec/Build/Handoff/Import wiring; DAG-001–DAG-007 bats. Agent-instructed dispatch (no runtime scheduler).
- **DEV-076 — Static Documentation Site Proof (spike).** Jekyll/Pages build-only proof from canonical `docs/`; SITE-001–SITE-008 bats; optional owner enablement.
- **DEV-077 — Authoring Guide and Onboarding Surface.** Extension + registry-pack authoring guides; Registry/README/help discovery pointers; AUTH-001–AUTH-008 bats.
- **DEV-079 — Verifier and CI Adoption Examples.** `docs/examples/verifier-ci-adoption.md`; gate/Quickref/Readiness alignment; VCA-001–VCA-009 bats.
- **DEV-080 — Official Registry Pack Pilot.** Local candidates `packs/official-{web,api,infra}`; OPP-001–OPP-010 bats; external publish manual-deferred.
- **DEV-082 — High-Assurance Signature Mode Validation (spike).** Decision **Defer**; HAS/HSV bats; no `AGTOOSA_REQUIRE_SIGNATURES`.
- **DEV-083 — Voluntary Workflow Metrics Kit.** MetricsKit + CaseStudy template; MET-001–MET-010 bats; no telemetry.
- **DEV-084 — Open-Source Sustainability Boundary.** Canonical SUPPORT.md boundary; OSS-001–OSS-007 bats; Sponsors live enablement manual-deferred.

## [0.3.8] — 2026-07-11

### Added

- 2026-07-11 — docs — DEV-075 Subagent and Persona Guide Suite (walkthrough + three audience guides, README discovery, ADP bats); agent-instructed — `docs/archived/spec-DEV-075.md` · `docs/archived/review-DEV-075.md`
- 2026-07-11 — feature — DEV-053 Extension and Preset Catalog (`lib/catalog.sh`, `--catalog` CLI, curated entries, PC bats); agent-instructed — `docs/archived/spec-DEV-053.md` · `docs/archived/review-DEV-053.md`
- 2026-07-11 — chore — DEV-078 First-15-Minutes Maintenance Gate (`check-launch-readiness.sh` pin drift checks, F15 bats) — `docs/archived/spec-DEV-078.md` · `docs/archived/review-DEV-078.md`
- 2026-07-11 — spike — DEV-081 Optional Local DX Add-on Validation (three defer decisions, spike evidence only, DXV bats) — `docs/archived/spec-DEV-081.md` · `docs/archived/review-DEV-081.md`

---

## [0.3.7] — 2026-07-11

### Added

- 2026-07-11 — feature — DEV-055 Agent Capability Matrix (`AgToosa_AgentCapability.md`, Handoff/Review/Build/Help hooks, Specialists cross-link, config registration, AM bats); agent-instructed — `docs/archived/spec-DEV-055.md` · `docs/archived/review-DEV-055.md`

---

## [0.3.6] — 2026-07-11

### Added

- 2026-07-11 — feature — DEV-050 Cross-Model Review Gate (`/agtoosa-review cross-model`, `AgToosa_CrossModelReview.md`, Specialists review hook, cross-model evidence row, GitHub reviewer agent, CM bats); agent-instructed — `docs/archived/spec-DEV-050.md` · `docs/archived/review-DEV-050.md`

---

## [0.3.5] — 2026-07-08

### Added

- 2026-07-08 — feature — DEV-054 Signed Registry Provenance (optional minisign soft-warn, ADR-011, registry/bootstrap verify path, SP bats); M-1 keygen still Manual/Deferred — `docs/archived/spec-DEV-054.md` · `docs/archived/review-DEV-054.md`

---

## [0.3.4] — 2026-07-08

### Added

- 2026-07-08 — feature — DEV-049 Evidence Ledger (`/agtoosa-evidence`, per-story `evidence-*.md`, optional JSONL); Review/Ship wiring; EL bats — `docs/archived/spec-DEV-049.md` · `docs/archived/review-DEV-049.md`

---

## [0.3.3] — 2026-07-08

### Added

- 2026-07-08 — feature — DEV-047 Async Agent Handoff Packs (`/agtoosa-handoff`) + DEV-048 Agent Result Import Gate (`/agtoosa-import`); dual-path docs, adapters, HO/IR bats — `docs/archived/spec-DEV-047.md` · `docs/archived/spec-DEV-048.md` · `docs/archived/review-DEV-047-048.md`

---

## [0.3.2] — 2026-07-08

### Added

- 2026-07-08 — feature — DEV-074 PS1 non-interactive install parity (`-Path`/`-Platforms`/`-Yes`), `ConvertTo-PlatformList`, bats DEV-074 + Pester NI-001–NI-005 — `docs/archived/spec-DEV-074.md`

---

## [0.3.1] — 2026-07-08

### Fixed

- 2026-07-08 — fix — v0.3.1 patch: pack lock provenance, re-install data loss, multi-root pack smuggle, npm/bootstrap durable pack queue (`AGTOOSA_PACK_QUEUE_DIR`), PowerShell hooks deep-merge and merge containment — `CHANGELOG.md`

---

## [0.3.0] — 2026-06-10

### Added

- 2026-06-10 — feature — DEV-042–DEV-043 + DEV-061–DEV-073 proof engine + supply chain wave: deterministic verifier, CI gate template, phase-event log, tar-slip hardening, pack containment, pinned install chain, executable workflows, adapter/governance fixes, token diet, non-interactive CLI/npm wrapper, spec amend/living specs, doctor/uninstall — `docs/archived/cycle-2026-06-10-release-5.3.0.md`

---

## [5.2.7] — 2026-06-08

### Added

- 2026-06-08 — chore — DEV-041 public launch publication proof: public repo, release, raw bootstraps, registry, Homebrew tap, support/community surfaces, proof repo, idempotent release workflows, Dependency-Check workflow fix, and bounded CI setup steps — `docs/archived/spec-DEV-041.md`

---

## [5.2.6] — 2026-06-07

### Added

- 2026-06-07 — chore — DEV-035-DEV-040 launch readiness buildout: public/private launch gate, Windows/registry parity, truthful launch docs, distribution hardening, first-15-minutes proof, and team trust roadmap — `docs/AgToosa_Launch_Readiness_Spec_Bundle.md`

---

## [5.2.6] — 2026-06-06

### Added

- 2026-06-06 — chore — **DEV-035 — PSScriptAnalyzer CI gate for agtoosa.ps1.** `windows-smoke` runs pinned PSScriptAnalyzer `PSUseApprovedVerbs` on `agtoosa.ps1`; PA-001–PA-003 bats — `docs/archived/spec-DEV-035.md`

---

## [5.2.5] — 2026-06-05

### Changed

- 2026-06-05 — chore — **DEV-034 — Maintainer release-state reconciliation.** LR bats + cycle compaction; Master-Plan ledger reconciled after v5.2.4 ship — `docs/archived/spec-DEV-034.md`

---

## [5.2.4] — 2026-06-05

### Fixed

- 2026-06-05 — fix — `/agtoosa-update` self-target uncertainty: operating-context detection, dogfood stop-before-Apply, CLI guidance; DEV-030 T-001–T-011 bats — `docs/archived/spec-DEV-030.md`
- 2026-06-05 — fix — DEV-033 agtoosa.ps1 approved PowerShell verbs: `Copy-StageFiles`, `Initialize-PackQueueDir`, `Move-ShipPacksToQueue`; DEV-033 PV-001–PV-003 bats — `docs/archived/spec-DEV-033.md`

---

## [5.2.3] — 2026-05-25

### Added

- 2026-05-25 — feature — Project-specific specialist subagents: `AgToosa_Specialists.md`, init/update/spec orchestration, approval-gated roster; DEV-031 T-001–T-015 bats — `docs/archived/spec-DEV-031.md`

---

## [5.2.2] — 2026-05-25

### Added

- 2026-05-25 — chore — Patch-first release cadence (ADR-005): default PATCH bumps on 5.x MINOR train; ship/review/maintainer docs; DEV-032 VP-001–VP-005 bats — `docs/archived/spec-DEV-032.md`

---

## [5.2.1] — 2026-05-25

### Added

- 2026-05-24 — feature — Plan-mode spec interview for `/agtoosa-spec`: research-first, infer-before-ask, adaptive cap 8 / quick cap 2, decision-complete checklist; DEV-028 T-001–T-010 bats (DEV-028) — `docs/archived/spec-DEV-028.md`
- 2026-05-24 — feature — Agentic `/agtoosa-update`: Detect → Plan → Apply → Verify, ask-then-apply, CLI-backed Apply; T-001–T-009 bats (DEV-027) — `docs/archived/spec-DEV-027.md`
- 2026-05-24 — fix — Codex agent mode spec execution contract on skill + prompt; CS1–CS5 bats (DEV-026) — `docs/archived/spec-DEV-026.md`
- 2026-05-24 — chore — Maintainer docs path normalization: `docs/` prefixes in workflow mirrors, Path conventions in `docs/agtoosa-maintainer.md`, PN1–PN5 bats (DEV-025) — `docs/archived/spec-DEV-025.md`
- 2026-05-24 — fix — Maintainer status/readiness doc parity for dogfood: Part 1.5 in `docs/AgToosa_Status.md`, new `docs/AgToosa_Readiness.md`, MD1–MD5 bats (DEV-024) — `docs/archived/spec-DEV-024.md`

### Added (prior)

- 2026-05-24 — fix — Registry publish PS1 redirect + offline cache trust docs; RC1–RC3 bats (DEV-022) — `docs/archived/spec-DEV-022.md`
- 2026-05-24 — fix — Registry pack queue: durable `.agtoosa/pack-queue/` staging, merge on install, legacy `ship/packs` salvage, PS1 parity; PK1–PK5 bats (DEV-018) — `docs/archived/spec-DEV-018.md`
- 2026-05-24 — fix — Registry install version pinning: fail-closed `pack@version` in Bash and PS1; RV1–RV5 bats (DEV-020) — `docs/archived/spec-DEV-020.md`
- 2026-05-24 — fix — Codex slash discoverability: `.codex/prompts/agtoosa-*.md` adapters, generator install wiring, OPENCODE.md; CX1–CX5 bats (DEV-017) — `docs/archived/spec-DEV-017.md`
- 2026-05-24 — fix — Gemini slash-command routing: native `/agtoosa-*` TOML guardrails, `AGENTS.md` reservation, synthesis collision checks; GM1–GM5 bats (DEV-016) — `docs/archived/spec-DEV-016.md`
- 2026-05-24 — fix — Registry prod-readiness: Case B merge, registry UX, PS1 array parsing, publish `jq -n`; RG1–RG8 bats (DEV-003) — `docs/archived/spec-DEV-003.md`

### Added (prior)

- 2026-05-24 — fix — Windsurf slash-command routing: native `/agtoosa-*` workflow guardrails, core/status rules, synthesis collision checks; WS1–WS5 bats (DEV-015) — `docs/archived/spec-DEV-015.md`

### Added (prior)

- 2026-05-24 — fix — Cursor slash-command routing: native `/agtoosa-*` command guardrails, core/status rules, synthesis collision checks; CU1–CU5 bats (DEV-014) — `docs/archived/spec-DEV-014.md`

### Added (prior)

- 2026-05-24 — fix — `/agtoosa-ship check` read-only Part 0 readiness audit; ship adapter alignment; C1–C6 bats (DEV-013) — `docs/archived/spec-DEV-013.md`

### Added (prior)

- 2026-05-24 — feature — GitHub slash-command routing: prompt `name` metadata, `/agtoosa-*` Copilot routing guardrails, reserved workflow skill names; G1–G5 bats (DEV-012) — `docs/archived/spec-DEV-012.md`

### Added (prior)

- 2026-05-24 — feature — product vs dogfood boundary: Generated Project Mode + Maintainer Dogfood Mode; B1–B5 bats (DEV-011) — `docs/archived/spec-DEV-011.md`

### Added (prior)

- 2026-05-24 — feature — workflow reliability: phase gates + terminal evidence; W1–W5 bats (DEV-010) — `docs/archived/spec-DEV-010.md`

### Added (prior)

- 2026-05-22 — test — M1–M4 bats parity for v4.2.0 manual-task workflow (DEV-005) — `docs/archived/spec-DEV-005.md`
- 2026-05-23 — feature — AgToosa Status Guide sub-agent for read-only status coaching with authorization gates (DEV-006) — `docs/archived/spec-DEV-006.md`
- 2026-05-23 — feature — `/agtoosa-help next` on-demand read-only assistance helper across platform help surfaces (DEV-007) — `docs/archived/spec-DEV-007.md`
- 2026-05-23 — feature — workflow skill synthesis: Codex skill contract, init/spec project-skill discovery, K1–K7 bats (DEV-008) — `docs/archived/spec-DEV-008.md`

### Changed

- 2026-05-22 — docs — CHANGELOG planned features moved to `[Unreleased]` (DEV-005)

---

## [2.4.0] — 2026-05-14

### Added
- `/agtoosa-task` command (`docs/AgToosa_Task.md`): lightweight Linear issue capture for bugs, chores, spikes, and fixes without a full spec cycle; includes type-specific DoD checklists and Discovery Triage origin tracking
- Linear Issue Standard anatomy: canonical title format `[Type]: [description]`, required description sections (Context, Scope, ACs, DoD, Related), Epic→Story→Task hierarchy, Phase Comment Protocol, and Discovery Triage Protocol — all documented in `docs/AgToosa_Agent.md`
- Epic creation in `/agtoosa-init`: agent creates Linear Epic issues with correct labels/status and records IDs in `docs/Master-Plan.md`
- Story creation with T-shirt sizing and cycle enrollment in `/agtoosa-spec`: agent creates a Linear Story issue (parent: Epic), records estimate, and enrolls in the active cycle
- Task sub-issue creation in `/agtoosa-build`: agent creates Linear Task issues per build task; transitions Story to `In Progress`; posts "Build 🏗️ Started" phase comment
- Discovery Triage Protocol in `/agtoosa-build`: classify out-of-scope findings, size them, and route to create-issue / expand-scope / ignore
- Status transition protocol: Story moves `Todo → In Progress → In Review → Done` at Build/Review/Ship boundaries; rollback resets to `In Review`
- Phase progress comments on Linear Story issues at every transition: Spec ✅ Approved, Build 🏗️ Started, Task 🟢 N/M, Review 🔍 Started/verdict, Ship 🚀/Rollback 🔙
- Rich `docs/Master-Plan.md` template: 8-section structured document (Project Charter, Epics, Active Cycle, Active Tasks, Backlog, Blocked, Completed This Cycle, Update Log)

---

## [2.3.0] — 2026-04-27

### Added
- Platform-native command files for Claude Code: `.claude/commands/` (8 slash commands — init, spec, build, qa, review, ship, revert, help), `.claude/settings.json` (Stop / PreToolUse / PostToolUse hooks), `.claude/skills/agtoosa-review.md`
- Platform-native rule files for Cursor: `.cursor/rules/` (7 MDX files — core, spec, build, qa, review, ship, revert)
- Platform-native command files for Gemini CLI: `.gemini/commands/` (8 TOML files)
- Platform-native rule files for Windsurf: `.windsurf/rules/` (7 MD files)
- Platform-native rule files for Roo: `.roo/rules/` (7 MD files)
- Platform-native prompt files for GitHub Copilot: `.github/prompts/` (8 prompt files) and `.github/agents/agtoosa.agent.md`
- Generator expansion: `lib/generate.sh` stages all new platform file sets into `ship/`; `lib/install.sh` installs them into the target project
- `lib/config.sh` — 7 new file-list arrays (`WINDSURF_RULE_FILES`, `ROO_RULE_FILES`, `GEMINI_COMMAND_FILES`, `COPILOT_PROMPT_FILES`, `COPILOT_AGENT_FILES`, `CLAUDE_HOOK_FILES`, `CLAUDE_SKILL_FILES`) and expanded `OPTIONAL_TEMPLATE_FILES`
- `merge_settings_json()` in `lib/copy.sh` — deep-merges AgToosa hooks into an existing `.claude/settings.json` without touching user settings, deduplicating by command string
- 48-test bats suite (up from ~15 at v2.2.0): coverage for all per-platform copy paths, `.claude/settings.json` hook deduplication, dry-run display, `inject_version`, `version_lt`, `backup_file`, `copy_platform_file`, and `merge_platform_file`

### Fixed
- `print_template_files()` no longer emits duplicate paths — removed redundant per-platform arrays already covered by `OPTIONAL_TEMPLATE_FILES`; CI template validation now passes (DEV-160)
- `AGTOOSA_VERSION` correctly set to `2.3.0` (regression from `2.2.0` → `2.1.1` in post-release commit) (DEV-161)

---

## [2.2.0] — 2026-04-27

### Added
- Smart merge/append for platform entry-point files (DEV-156): `inject_version()` wraps content in AgToosa START/END delimiters; `merge_platform_file()` handles 4 cases — new file, in-place block update, old-format migration, and append-to-user-file
- `.bak` backup creation and "✅ (up to date)" no-skip messaging for `merge_platform_file` (DEV-157)
- `/agtoosa-qa` slash command and `AgToosa_QA.md` workflow file
- Sub-command architecture across all four main AgToosa commands (`/agtoosa-spec`, `/agtoosa-build`, `/agtoosa-review`, `/agtoosa-ship`)
- Gemini CLI / Jules platform support (`AGENTS.md`, `template/AGENTS.md`, `GEMINI.md`)
- OpenCode platform support (`template/OPENCODE.md`)
- `lib/config.sh` — extracted file-list arrays and `print_usage` / `print_template_files` helpers
- `lib/version.sh` — extracted `inject_version`, `extract_version`, and `version_lt` helpers
- CI workflow updates: shellcheck action version bump, non-portable `grep -P` fix (DEV-114)

### Fixed
- 12 generator bugs (DEV-128–139): template pollution, dotfile copy, version badge, security versions, and related issues
- Consistency fixes across README phase clarity, ship revert wording, and platform file alignment (DEV-124–126)
- `/agtoosa-build` test sub-command scope and removed broken TDD guard external link (DEV-118–119)
- Replaced bare `/plan` `/build` `/test` `/review` with `/agtoosa-*` throughout `SECURITY.md` (DEV-116)
- Defined canonical approval and review artifacts for ship readiness gate (DEV-113)
- Bug report template updated to reference `--version` flag correctly

### Changed
- ~20% token reduction across all workflow markdown files (verbosity pass)
- Linear set as canonical source of truth for all project tracking
- `Master-Plan.md` updated to reflect Linear project state and backlog management

---

## [2.1.0] — 2026-04-01

### Added
- Initial AgToosa framework: `agtoosa.sh` interactive generator
- Core workflow files: `AgToosa_Agent.md`, `AgToosa_Spec.md`, `AgToosa_Build.md`, `AgToosa_Review.md`, `AgToosa_Ship.md`, `AgToosa_Init.md`
- Platform entry points: `CLAUDE.md`, `.cursorrules`, `.windsurfrules`, `.github/copilot-instructions.md`, `AGENTS.md`
- `--force`, `--dry-run`, `--version`, `--help` flags
- `install.sh` deprecated stub directing users to `agtoosa.sh`

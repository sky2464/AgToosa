# AgToosa Test Plan — Bats Tiers (DEV-153)

`tests/agtoosa.bats` is split into tiers selected by tag with `bats -f`.

| Tier | Tag | Size | Where it runs |
|------|-----|------|---------------|
| Smoke | `@smoke` | 70 tests (cap: 75), each <300 ms | Every PR (`validate` job), `scripts/test-fast.sh`, local loops |
| Regression | `@regression` | ~116 tests: ship-wave `SR-*` tests and slow integration tests (>2 s) | Pushes to `main`, before release |
| Full suite | untagged + all | ~1,300 tests | Before release or when changing tags |

```bash
bats tests/agtoosa.bats -f '@smoke'        # PR gate, ~20s sequential
bats tests/agtoosa.bats -f '@regression'   # ship waves + slow tests
bats tests/agtoosa.bats                    # everything
```

## Smoke-set scope

Smoke keeps at most two tests per feature group (BCL, PN, WP2, ACC, NET, PSP and CORE are kept in full) across: flags and bootstrap, copy/install, platform wiring, issues/tracker, feature proof (F15, PRF), compliance gates (OPP, MET, VCA, HSV) and template wiring. Every kept test passed and ran in under 300 ms when measured.

## Feature lanes and parallel execution

Lanes are independent (each test builds its own temp project), so smoke can be sharded by lane if you have GNU parallel (`bats --jobs 4`):

1. Flags / bootstrap
2. Copy / install
3. Platform (DAG, WT, F15)
4. Issues / tracker (mock `gh`)
5. Template wiring

Ship regression waves (`@regression`) read shared Master-Plan and CHANGELOG state through the version TSV (DEV-152); run them as one job.

## Guidance for test authors

- `@smoke`: fast (<300 ms), isolated, guards a core lane. Keep the total ≤75; if you add one, demote another.
- `@regression`: ship-wave `SR-*` tests (use `ship_regression_ver`, never hard-code versions) and anything slower than ~2 s.
- Untagged: everything else; runs in the full suite.

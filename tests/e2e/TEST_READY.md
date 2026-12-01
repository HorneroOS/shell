# TEST_READY — M4 Opaque-Box E2E (shell)

**Status: NOT READY (gate red against current `main`). Do not merge in red.**

## Scope

4-tier opaque-box E2E suite for Hornero Shell — The Living Desktop
(`tests/e2e/`, `tests/qa/tst_living_surfaces_e2e.qml`,
`tests/test_qa_matrix_gate.py`), per teamwork `9c66d5d7`
`sub_orch_m4_e2e_track/SCOPE.md` (M4.3) and `TEST_INFRA.md` (N=16,
Tier1/Tier2 >= 80, Tier3 >= 16, Tier4 >= 8 targeting the 20 flows).

## Evidence (2026-12-01, this worktree)

Branch `feat/m4-opaque-box-e2e` rebased cleanly onto current
`origin/main` `8a3491f` (#771) — was `e1afe1b` (#774) at rebase start;
3 local commits replayed with no conflicts.

Command (mandated local gate):

```bash
systemd-run --user --scope -p MemoryMax=2G -p MemorySwapMax=0 \
  env TMPDIR=/home/ulisesjcf/.cache/m4-tmp QT_QPA_PLATFORM=offscreen \
  LIBGL_ALWAYS_SOFTWARE=1 PYTHONPATH=. \
  python3 -m pytest tests/e2e/ tests/test_qa_matrix_gate.py \
    -q -p no:cacheprovider --basetemp=/home/ulisesjcf/.cache/m4-tmp/basetemp
```

Result (full run, 3495.11s): **19 failed, 220 passed**.

Neighbouring suites (same invocation style):

```bash
python3 -m pytest tests/test_pluginkit_ui.py tests/test_qa_matrix_gate.py -q
# 50 passed in 67.00s
```

`bash scripts/lint_qml.sh` on the touched runtime-adjacent files:
`lint-qml: PASS (645 files, no errors)`.

## Failure taxonomy (all reproduced deterministically, isolated reruns included)

1. **Runtime type error in merged shell code (4 tests)**
   `DisplaysPane.qml[2135:17]: DisplayProfilesPanel is not a type`
   (`test_t1_f09_displays_pane_discovers_outputs`,
   `test_t2_f08_liquid_gauge_clamps_above_1_and_below_0`,
   `test_t2_f08_audio_eq_studio_bypass_refuses_without_force`,
   `test_t4_flow_15_areapicker_ocr_and_color_picker_roundtrip`).
   `DisplayProfilesPanel.qml` exists in
   `modules/controlcenter/displays/` (added by #774, `e1afe1b`) and
   passes `qmllint`, yet Quickshell reports it as not a type at the
   `DisplaysPane.qml:2135` use site. The scene still emits its payload
   with `displaysCount: 0`. Root cause inside the merged runtime file
   was not isolated within this test-only worktree; no runtime source
   was edited here (M4 shell scope is test files only).

2. **Deterministic scene timeouts (15 tests, 180s `qs` timeout each)**
   Tier2: `test_t2_f09_displays_unconfirmed_15s_auto_rollback_reverts`,
   `test_t2_f09_orbital_clock_weather_forced_linear_under_reduced_motion`,
   `test_t2_f11_liquid_gauge_stops_wave_in_performance_profile`.
   Tier3: all 4 `test_t3_pairwise_motion_profile_by_living_surfaces`.
   Tier4: flows 07, 09, 10, 11, 12, 13, 16, 17.
   Reproduced in isolation (2 tests, `HORNERO_E2E_TIMEOUT=60`):
   `2 failed in 120.72s`, both `subprocess.TimeoutExpired` on
   `dbus-run-session -- qs -p <tree> --no-duplicate`.
   These scenes/actions predate the #767/#771/#774 API and behaviour
   changes now on `main`; the harness action waits never emit
   `E2E_JSON`. Not a live-session problem: everything ran offscreen
   with `QT_QPA_PLATFORM=offscreen`, no VM, no live Wayland session.

## Gate decision

- No test contract was weakened to force green.
- No merge: CI/local gate is red (see above).
- Next fix, in order: (a) isolate why Quickshell does not register
  `DisplayProfilesPanel` from `modules/controlcenter/displays/`
  (runtime fix in `HorneroOS/shell`, outside this suite's file scope);
  (b) re-adapt the harness action waits in `tests/e2e/harness_shell.qml`
  to the post-#767/#771/#774 pane APIs, one scene at a time, rerunning
  only the failing tests under the same `systemd-run` gate;
  (c) rerun the full suite above and update this file with the new
  textual result before any merge.

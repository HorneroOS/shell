# TEST_READY — M4 Opaque-Box E2E (shell)

**Status: READY (gate green against current `main`).**

## Scope

4-tier opaque-box E2E suite for Hornero Shell — The Living Desktop
(`tests/e2e/`, `tests/qa/tst_living_surfaces_e2e.qml`,
`tests/test_qa_matrix_gate.py`), per teamwork `9c66d5d7`
`sub_orch_m4_e2e_track/SCOPE.md` (M4.3) and `TEST_INFRA.md` (N=16,
Tier1/Tier2 >= 80, Tier3 >= 16, Tier4 >= 8 targeting the 20 flows).

## Evidence (2026-12-01, this worktree)

Branch `feat/m4-opaque-box-e2e` rebased on current `origin/main`
`643f809` (#777; includes #774 `e1afe1b` and #771 `8a3491f`).
Full suite re-run after that rebase: **242 passed in 492.93s**.

Command (mandated local gate):

```bash
systemd-run --user --scope -p MemoryMax=2G -p MemorySwapMax=0 \
  env TMPDIR=/home/ulisesjcf/.cache/m4-tmp QT_QPA_PLATFORM=offscreen \
  LIBGL_ALWAYS_SOFTWARE=1 PYTHONPATH=. \
  python3 -m pytest tests/e2e/ tests/test_qa_matrix_gate.py \
    tests/test_displays_profiles_panel_registration.py \
    -q -p no:cacheprovider --basetemp=/home/ulisesjcf/.cache/m4-tmp/basetemp-full
```

Result (full run): **242 passed in 542.54s** (previously 19 failed,
220 passed).

Neighbouring suites (same invocation style):

```bash
python3 -m pytest tests/test_m2_temporal_displays_qck.py \
  tests/test_pluginkit_ui.py tests/test_qa_matrix_gate.py \
  tests/test_full_shell_loads.py -q
# 60 passed, 1 skipped in 66.35s
```

`bash scripts/lint_qml.sh`: `lint-qml: PASS (645 files, no errors)`.

## Root cause of the previous 19 failures (single cause, fixed here)

`DisplayProfilesPanel is not a type` at `DisplaysPane.qml:2135` was
not a missing file: `DisplayProfilesPanel.qml` (#774) sat next to
`DisplaysPane.qml`, which only carries `import "."`. A minimal scene
proved that under Quickshell a bare `import "."` does not enumerate
sibling files (the qualified directory import loads the panel; the
self-import reports "is not a type"). `DisplaysPane` therefore failed
to create: isolated `panel_*` scenes emitted with the fatal log line
(4 tests), and every `living_panels` scene dereferenced the null
`displaysPane` loader item in the harness driver, never emitted
`E2E_JSON`, and died as a deterministic `subprocess.TimeoutExpired`
(15 tests across Tier2/Tier3/Tier4 — no timeout was raised and no
assertion was weakened).

Fixes in this PR:

1. `modules/controlcenter/displays/qmldir` (new) explicitly registers
   `DisplayProfilesPanel 1.0` and `DisplaysPane 1.0` for the directory
   import, with the maintained regression contract in
   `tests/test_displays_profiles_panel_registration.py`.
2. CI collection: the ubuntu `tests` job installs no Pillow, so a
   top-level `from PIL import ...` in `tests/e2e/shims.py` and
   `test_e2e_tier2_boundaries.py` broke collection for the whole
   suite (2 collection errors in CI). Pillow is now imported lazily
   inside the image helpers, and the three Pillow-only tests skip
   with `requires_pil` when it is absent (verified locally with a
   simulated no-Pillow interpreter: 239 tests collected, 3 skipped;
   the Arch `shell-load` job installs `python-pillow` and runs them).
3. Arch `shell-load` CI: all 49 of its failures were the already
   escalated `PluginBarWidgets.qml:133` null-`Overflow` `Qt.callLater`
   bug, which the harness exempts as a known upstream bug — but Arch's
   Qt words the TypeError "Cannot read property 'plan' of null" where
   this host's Qt says "Cannot call method 'plan' of null". The
   exemption regex now accepts both spellings of that exact
   file/line/message; no other QML error is exempted by it.
4. Flow 12 refuse-last re-adaptation: since #774 `visualOutputs` also
   joins backend-reported outputs, the single-active-display
   precondition now needs the backend to report no extra output
   beyond the screen. `run_qs_scene`/`prepare_e2e_env` thread an
   explicit `niri_outputs` override to the Niri shim (whose
   `outputs or default` also swallowed an explicit empty dict), and
   the refuse sub-case passes `niri_outputs={}`. The assertion
   (`"last active display"` refusal, `safetyActive is False`) is
   unchanged.

## Gate decision

- Full local gate green (242 passed) plus neighbouring suites green.
- Ready to merge once CI is fully green on the pushed head.

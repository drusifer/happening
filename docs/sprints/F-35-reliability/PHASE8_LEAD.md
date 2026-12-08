# F-35 Phase 8 Lead Review

**Reviewer:** Morpheus · **Date:** 2026-12-05  
**Verdict: APPROVE — Phase 8 sole native mutation lane, in-lane callbacks, and startup/disposal fencing (`Task 8.1`).**

Prerequisites verified on disk:
- [USER_STORIES.md](USER_STORIES.md) (`F35-05 AC1–2`) and [ARCHITECTURE.md](ARCHITECTURE.md) (`§§3–5, 8`) boundaries respected.
- [Trin QA PASS](PHASE8_QA.md) (5/5 acceptance & boundary checks, 0 failures).
- [Switch Security Gate: No blocking findings](PHASE8_SECURITY.md).
- Step 0 RED evidence (`build/f35-phase8/red-window.out`: `192/6 FAIL`, `red-focus.out`: `9/1 FAIL`) and post-final-edit green evidence (`build/f35-phase8/post-window.out` **198 PASS**, `post-focus.out` **10 PASS**, `full-test.out` **720 passed / 5 skips / 0 failed**, `lint.out` **PASS** — 0 analyzer issues, 0 unused files, 123 files formatted / 0 changed; 3 pre-existing complexity warnings plus nonfatal `WindowService._onDisplayChangedInner` complexity 21).

## Fix Lifecycle & Architecture Assessment (`LOOP_FIX`)

| Criterion | Grade | Lead assessment |
| --- | --- | --- |
| `REPRO` — Deterministic Reproduction | **S** | Step 0 added deterministic failing tests (`red-window.out` `192/6 FAIL`, `red-focus.out` `9/1 FAIL`) reproducing concurrent native mutators, missing startup lock, un-fenced post-dispose tasks, missing standalone `WindowService` reapply without `reapplyHandler`, reentrant Windows mode callbacks, and overlapping Linux metrics/undock, all retained as permanent regression tests. |
| `DIAG` — Root Cause Diagnosis | **S** | Diagnosed dual native lanes (`_runPlacementLane` + direct entrypoints + `reapplyHandler`), eager `_laneTail` zone hopping in `testWidgets` `FakeAsync`, `reapplyStateInLane` bypassing `HarnessWindowService.applyState` test overrides, and reentrant Windows `onWindowModeChanged → reassertAppBar()`. Confirmed diagnosis in `CHAT.md` before Step 1 implementation. |
| `SURG` — Surgical Scope | **S** | Bounded to `window_intent.dart`, `window_service.dart`, platform subclasses (`linux_`, `windows_`, `macos_`), `strip_controller.dart` (`reapplyHandler` removal), `timeline_focus_controller.dart` (`_zOrderGen`/disposal fences), and matching tests. Zero Phase 9 readback/deadline/quarantine changes or `window_adapter.dart` edits mixed in. |
| `NOSIDE` — Regression Sweep | **S** | Post-final-edit `post-window.out` (`198/0`), `post-focus.out` (`10/0`), `full-test.out` (`720/5/0`), `bobp make lint` (`PASS`, 0 analyzer errors, 123/0 formatted), and `git diff --check` (`0`) all verified green with zero weakened assertions. |
| `GUARD` — Anti-Loop & Escalation | **S** | Clean convergence within bounds: isolated zone-aware lazy `_laneTail` and inline `applyState` routing solved `FakeAsync`/harness interactions cleanly on first diagnosis, followed by two trivial lint cleanups before final full verification. |

## Phase 9 Readiness

`WindowService` now owns a single serialized native mutation lane (`runInLane` / `executeNativeStep` / `_drainPlacementBatch`) with `@immutable WindowIntent`, exclusive startup, disposal fencing, in-lane subclass helpers, and non-blocking clock/calendar execution. Note for Phase 9 (`9.1` · E3 `*fix`): keep new helper decomposition small so `WindowService._onDisplayChangedInner` (currently nonfatal complexity 21) does not accumulate additional branching. Phase 9 observation, injected deadlines (`5s`/`15s`/`2s@50ms`), effect-key dedup, and timeout quarantine are ready to open under Mouse. Live process `PID 237798` and all incident artifacts remain preserved; no build/deploy/commit/push performed.

**Next:** Mouse may mark Task `8.1` and Phase 8 gate cells `[x]` in `task.md`, close Phase 8 (`12/16 = 75.0%`), and open Phase 9 (`9.1` E3 `*fix`).

rubric LOOP_FIX: REPRO=S DIAG=S SURG=S NOSIDE=S GUARD=S

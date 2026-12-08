# F-35 Phase 9 Lead Review

**Reviewer:** Morpheus · **Date:** 2026-12-05  
**Verdict: APPROVE — Phase 9 adapter provenance, observation contracts, budgets/quarantine, and effect-key dedup (`Task 9.1`).**

Prerequisites verified on disk:
- [USER_STORIES.md](USER_STORIES.md) (`F35-02 AC5`, `F35-05 AC3–6`), [ARCHITECTURE.md](ARCHITECTURE.md) (`§§3, 5, 6`), and [PHASE9_PREFLIGHT.md](PHASE9_PREFLIGHT.md) contracts respected.
- [Trin QA PASS](PHASE9_QA.md) (`208/0` window, `730/5/0` full, `5/5` acceptance checks, 0 failures).
- [Switch Security Gate: No blocking findings](PHASE9_SECURITY.md).
- Step 0 RED evidence (`build/f35-phase9/red-window.out`: `199 PASS / 2 FAIL`) and post-final-edit green evidence (`build/f35-phase9/post-window.out` **208 PASS**, `full-test.out` **730 PASS / 5 skips / 0 FAIL**, `lint.out` **PASS** exit `0` — 0 analyzer issues, 0 unused files, `125/0` formatted, 0 new metrics warnings in any Phase 9 file).

## Fix Lifecycle & Architecture Assessment (`LOOP_FIX`)

| Criterion | Grade | Lead assessment |
| --- | --- | --- |
| `REPRO` — Deterministic Reproduction | **S** | Step 0 captured deterministic failures (`build/f35-phase9/red-window.out`, `199 PASS / 2 FAIL`) proving missing effect-key deduplication on identical `reconcile` requests and missing `5s`/`15s` command/execution timeout quarantine, retained permanently in [window_service_observation_test.dart](../../../app/test/core/window/window_service_observation_test.dart). |
| `DIAG` — Root Cause Diagnosis | **S** | Preflight mapped exact `cnativeapi` (`Window::GetSize`/`GetPosition`/`GetId`/`isVisible`) cached-getter behavior, platform unit conversions (logical vs physical `<= 1` px across DPR), and platform expected origins prior to editing (`PHASE9_PREFLIGHT.md`), and correctly separated `WindowObservationProbe` from `WindowAdapter` so existing Mockito mocks fail safe as `uncertain` without breaking `applyState` harness fakes. |
| `SURG` — Surgical Scope | **S** | Scoped cleanly to `window_result.dart`, `window_adapter.dart`, `window_intent.dart`, `presentation_state.dart`, `window_service.dart`, platform subclasses, `strip_controller.dart`, and unit tests. Zero native C++ runner hacks, GTK private offsets, or unrequested refactors outside Phase 9 ownership. |
| `NOSIDE` — Regression Sweep | **S** | Verified full `730 PASS / 5 skips / 0 FAIL`, focused `208 PASS / 0 FAIL`, `bobp make lint` exit `0` (also reducing Phase 9 helper parameter counts and decomposing `_runReconcileTurn` below metric thresholds with zero new complexity warnings), and clean `git diff --check`. |
| `GUARD` — Anti-Loop & Escalation | **S** | Resolved subtle harness/timer interactions cleanly: preserved `StripController._dispatchApply` `applyState` routing + `force: true` compatibility for imperative callers, preserved `RequestSettlementException` failure categories (`deadline`/`unavailable`) across `_translateReconcileError`, updated `_windowMode` with rollback before `onWindowModeChangedWithInputs`, and guarded `_reconcileExecutionInLane` with `rawCompleted` so synchronous cumulative timeouts do not double-quarantine finished futures. |

## Phase 10 Readiness

All Stage 2 deterministic reliability fixes (Phases 1–9) are now complete and gate-approved. Phase 10 (`10.1` · F1 · `*uat` preparation) is ready to open under Mouse so Trin, Smith, Switch, and Morpheus can author `docs/sprints/F-35-reliability/UAT_PLAN.md` (explicitly addressing the missing `app/integration_test/` harness gap, isolated debug/release execution preserving `PID 237798`, native-stall-with-Dart-progress scenarios, and unagreed soak candidates). Live process `PID 237798` and all incident artifacts remain preserved; no build/deploy/commit/push performed.

**Next:** Mouse marks Task `9.1` and Phase 9 gate cells `[x]` in `task.md` (`13/16 = 81.25%`), closes Phase 9, and opens Phase 10 (`10.1` F1 `*uat` preparation).

rubric LOOP_FIX: REPRO=S DIAG=S SURG=S NOSIDE=S GUARD=S

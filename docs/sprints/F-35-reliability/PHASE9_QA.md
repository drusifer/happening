# F-35 Phase 9 QA: Observation, deadlines and effect dedup

- **Reviewer / date:** Trin, 2026-12-05.
- **Verdict: PASS** — All Task `9.1` / `F35-02 AC5` & `F35-05 AC3–6` checks, Step 0 RED reproduction, and post-final-edit test/lint suites verified green with zero analyzer errors, zero unused files, zero new complexity warnings, and zero failures. No blocking QA findings.
- **Scope:** Phase 9 (`*fix` E3) per [task.md](../../../task.md), [USER_STORIES.md](USER_STORIES.md), [ARCHITECTURE.md](ARCHITECTURE.md), and [PHASE9_PREFLIGHT.md](PHASE9_PREFLIGHT.md):
  - New: [window_result.dart](../../../app/lib/core/window/window_result.dart), [window_service_observation_test.dart](../../../app/test/core/window/window_service_observation_test.dart).
  - Updated: [window_adapter.dart](../../../app/lib/core/window/window_adapter.dart), [window_intent.dart](../../../app/lib/core/window/window_intent.dart), [presentation_state.dart](../../../app/lib/core/window/presentation_state.dart), [window_service.dart](../../../app/lib/core/window/window_service.dart), [strip_controller.dart](../../../app/lib/core/window/strip_controller.dart), [linux_window_service.dart](../../../app/lib/core/window/linux_window_service.dart), [windows_window_service.dart](../../../app/lib/core/window/windows_window_service.dart), [macos_window_service.dart](../../../app/lib/core/window/macos_window_service.dart).
- **Method:** Independent verification of Step 0 RED failure log (`build/f35-phase9/red-window.out`), post-final-edit formatting (`125/0`), focused window suite (`post-window.out`), full suite (`full-test.out`), static lint/metrics (`lint.out`), and `git diff --check -- app/lib/ app/test/`.

## Step 0 RED vs Post-Fix Verification Matrix

| Gate check | Step 0 RED (`build/f35-phase9/red-window.out`) | Post-final-edit (`build/f35-phase9/*.out`) | Verdict |
| --- | --- | --- | --- |
| `bobp make test FILE=test/core/window` | **199 PASS / 2 FAIL** (`red-window.out`) | **208 PASS / 0 FAIL** (`post-window.out`) | PASS |
| Full suite (`bobp make test`) | Baseline not valid until fix | **730 PASS / 5 skips / 0 FAIL** (`full-test.out`) | PASS |
| Static lint & metrics (`bobp make lint`) | — | **PASS** (exit `0`) — 0 analyzer issues, 0 unused files, `125/0` formatted, 0 new metrics warnings (only 3 pre-existing warnings in `async_gate.dart` & `timeline_strip.dart`; `lint.out`) | PASS |
| Formatting & whitespace (`bobp make format`, `git diff --check`) | — | `125 files (0 changed)`, exit `0` | PASS |

## Task 9.1 Acceptance & Boundary Checks

| Check | Verified behavior & invariants | Inspected evidence | Verdict |
| --- | --- | --- | --- |
| Provenance classification & presentation separation | Separated `WindowObservationProbe` interface; `NativeWindowAdapter.observeWindow` refreshes `getCurrent()`, tags invisible/unmapped windows as `GeometryObservationSource.adapterReported` (`!isNativeVerified`), missing handles as `missing`, exceptions as `unavailable`, and legacy `getSize()`/`getPosition()` mocks as `uncertain`. Advancing `dartFrameCount` without native presentation telemetry keeps `PresentationEvidenceStatus.unknown` (or `degraded` on explicit stall). | `window_adapter.dart#L62-L205`, `window_result.dart#L1-L129`, `window_service_observation_test.dart#L256-L360` | PASS |
| ≤ 1 physical-pixel DPR geometry tolerance & platform origins | `withinPhysicalPixelTolerance` enforces `max(\|actual - expected\|) * dpr <= 1.0 + 1e-6` for both size and origin across `1.0`/`1.25`/`2.0` DPR; `expectedOriginFor` resolves Linux remembered clean top vs Windows `_reservedTop`/`0` vs macOS `workAreaOrigin`. | `window_result.dart#L16-L65`, `linux_window_service.dart`, `windows_window_service.dart`, `window_service_observation_test.dart#L362-L440` | PASS |
| Generation/surface fencing & `StripController` confirmation | `evaluateGeometryObservation` flags `staleSurface` and `staleGeneration`; `WindowService._observeOutcome` polls `2s @ 50ms` using injectable `elapsed`/`sleep`; `StripController._apply` stores `lastWindowResult` and rejects confirmation whenever `hasObservationProbe && !isApplied`, retaining `confirmedState` and retryable `desiredState`. | `window_result.dart#L223-L290`, `window_service.dart#L1290-L1350`, `strip_controller.dart#L485-L523`, `window_service_observation_test.dart#L442-L542` | PASS |
| Effect-key deduplication & `force` bypass | `@immutable WindowEffectKey` keys on state/mode/font/display/origin/size/miniWidth/sentToBack/shadow. Clean `applied` runs deduplicate identical subsequent `reconcile` calls (`commandApplied: false, deduplicated: true`), while `force: true`, `reassertRequested`, `applyState`/`reapplyState`, dimension changes, and prior failures always execute. | `window_result.dart#L135-L185`, `window_service.dart#L1130-L1195`, `window_service_observation_test.dart#L544-L598` | PASS |
| Monotonic `5s`/`15s` budgets, quarantine, drain & disposal | `_BoundedWindowAdapter` enforces `5s` per-command and `15s` whole-execution deadlines. Exceeded budgets settle caller cleanly as `WindowOutcome.timedOut`. When raw native work remains uncompleted, lane enters quarantine (`WindowOutcome.unavailable`, `lane_quarantined`) while retaining latest `currentIntent` without stacking raw calls; once drained, quarantine clears and `_needsFreshBaseline` forces a probe baseline read before applying. Disposal settles waiters immediately as `disposed`. | `window_service.dart#L103-L190`, `#L406-L525`, `#L931-L1035`, `window_service_observation_test.dart#L600-L714` | PASS |

Existing Linux skips remain strictly the 5 macOS-only ASWebAuth cases in `test/features/auth/oauth_redirect_handler_test.dart`. Zero new skips or suppressions introduced.

## Results & Handoff

**4/4 verification gates and 5/5 acceptance checks PASS; 0 FAIL.**

- **Preservation:** PID `237798`, incident evidence, and unrelated uncommitted work remain untouched.
- **Handoff:** `@Switch *sec review phase-9`, followed by Morpheus `*lead review phase-9` before Mouse closes Phase 9 and opens Phase 10 (`10.1` F1 `*uat` preparation).

# F-35 Phase 7 QA: Pure native helper and input move

- **Reviewer / date:** Trin, 2026-12-05.
- **Verdict: PASS** — All Task `7.1` / `F35-05 AC2` parity checks and pre/post regression gates verified green with zero new lint/complexity warnings and zero modified test assertions. No blocking QA findings.
- **Scope:** Phase 7 (`*refactor` E1) per [task.md](../../../task.md), [PHASE7_REFACTOR_PLAN.md](PHASE7_REFACTOR_PLAN.md), [USER_STORIES.md](USER_STORIES.md) (`F35-05 AC2`), and [ARCHITECTURE.md](ARCHITECTURE.md) (`§§3–5, 8`):
  - `app/lib/core/window/window_service.dart` (`WindowExecutionInputs`, `captureExecutionInputs`, pass-through `executeNativeStep`, and explicit-input delegates/helpers `_initializeInSeam`, `_setWindowModeInSeam`, `_applyStateWithInputs`, `preparePlacementWithInputs`, `displayOriginForWithInputs`, `afterWindowShownWithInputs`, `onWindowModeChangedWithInputs`, `applyReservationWithInputs`, `onDisplayChangedExtraWithInputs`, `releaseReservationInSeam`, `afterReapplyStateWithInputs`).
  - `app/lib/core/window/linux_window_service.dart` (`afterWindowShownWithInputs`, `onWindowModeChangedWithInputs`, `onDisplayChangedExtraWithInputs`, `preparePlacementWithInputs`, `applyReservationWithInputs`, `displayOriginForWithInputs`, `_measureCleanTopWithInputs`, `_acceptOnTimeout`, `_accept`, `_baseTopForInputs`, `_reserveLinuxStrutWithInputs`).
  - `app/lib/core/window/windows_window_service.dart` (`_bandWidthPxFor`, `_bandHeightPxFor`, `afterWindowShownWithInputs`, `applyReservationWithInputs`, `presentInitialFrame`, `_presentInitialFrameWithInputs`, `onWindowModeChangedWithInputs`, `afterReapplyStateWithInputs`).
  - `app/lib/core/window/macos_window_service.dart` (post-frame `wm.show()`/`wm.focus()` routed through `executeNativeStep`).
- **Method:** Independent inspection of pre-move green baseline logs (`build/f35-phase7/pre-{window,test,lint}.out`), source diffs, zero-test-diff confirmation (`git diff -- app/test/`), post-move verification logs (`build/f35-phase7/post-{window,test,lint}.out`), and `git diff --check -- app/lib/core/window/`.

## Pre-Move Baseline vs Post-Move Parity Matrix

| Gate check | Pre-move baseline (`build/f35-phase7/pre-*.out`) | Post-move verification (`build/f35-phase7/post-*.out`) | Verdict |
| --- | --- | --- | --- |
| `bobp make test FILE=test/core/window` | **192 PASS / 0 FAIL** (`pre-window.out`) | **192 PASS / 0 FAIL** (`post-window.out`) | PASS |
| Full suite (`bobp make test`) | **712 PASS / 5 skips / 0 FAIL** (`pre-test.out`) | **712 PASS / 5 skips / 0 FAIL** (`post-test.out`) | PASS |
| Static lint & metrics (`bobp make lint`) | **PASS** — 0 analyzer issues, 0 unused files, 122/0 formatted, 3 pre-existing complexity warnings (`pre-lint.out`) | **PASS** — 0 analyzer issues, 0 unused files, 122/0 formatted, same 3 pre-existing complexity warnings (`post-lint.out`) | PASS |
| Preexisting test assertion invariance | Baseline recorded | Zero Phase 7 edits under `app/test/` | PASS |

## Parity & Invariant Checks

| Check | Verified behavior & invariants | Inspected evidence | Verdict |
| --- | --- | --- | --- |
| `DEC-009` & `DEC-012` ordering parity | `_applyStateWithInputs` preserves exact sequence (`updateShadow` → `applyReservationWithInputs` → `strategy.applySize` → `logGeometry` → `probeGeometryLater`). Reserve-before-size and hidden-no-reservation preserved on Linux and Windows. | `window_service.dart#L361-L377`; `linux_window_service.dart#L157-L170`; `windows_window_service.dart#L108-L128`. | PASS |
| Linux clean-top & strut identity/settle | `preparePlacementWithInputs` keeps `_measuring` guard, `executeNativeStep(_linuxDock.undock)`, two-reading plausibility/agreement in `_measureCleanTopWithInputs`, `_accept` DPR read via `wm.getDevicePixelRatio()`, `_memo` identity threshold (`<= 2` px), and `_reserveLinuxStrutWithInputs` calculation. | `linux_window_service.dart#L140-L150`, `#L194-L320`; `window_service_workarea_measure_test.dart`, `linux_window_service_test.dart`. | PASS |
| Windows min/max/present/pin & AppBar parity | `_bandWidthPxFor`/`_bandHeightPxFor` (`round`/`ceil`), hidden/overlay release returning `Offset(xOffset, 0)`, `_presentInitialFrameWithInputs` `1px` shrink-settle + `presentFrame()` + `wm.setPosition(origin)`, and `afterReapplyStateWithInputs` preserved without altering Phase 8 callbacks. | `windows_window_service.dart#L50-L59`, `#L108-L194`, `#L220-L226`; `windows_window_service_test.dart`, `window_service_reassert_test.dart`. | PASS |
| Pure move boundary (`TWOHAT`) | `executeNativeStep` is strictly a pass-through (`action()`); `reapplyHandler`, `_runPlacementLane`, reentrant `onWindowModeChanged → reassertAppBar`, `WindowAdapter` readback, and `StripController`/`TimelineFocusController` remain untouched for Phases 8–9. | `window_service.dart#L160-L162`, `#L180-L183`, `#L610-L648`, `#L748`; `windows_window_service.dart#L189`. | PASS |

Existing Linux skips remain solely the 5 macOS-only ASWebAuth cases in `test/features/auth/oauth_redirect_handler_test.dart`. Zero new skips, suppressions, or complexity warnings introduced.

## Results & Handoff

**4/4 Phase 7 verification gates and 4/4 parity checks PASS; 0 FAIL.**

- **Preservation:** PID `237798`, incident evidence, and unrelated uncommitted work remain untouched.
- **Handoff:** `@Switch *sec review phase-7`, followed by Morpheus `*lead review phase-7` before Mouse closes Phase 7 and opens Phase 8.

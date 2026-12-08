# F-35 Phase 8 QA: Sole native mutation lane

- **Reviewer / date:** Trin, 2026-12-05.
- **Verdict: PASS** — All Task `8.1` / `F35-05 AC1–2` checks, Step 0 RED reproduction, and post-final-edit test/lint suites verified green with zero new analyzer issues, zero unused files, and zero failures. No blocking QA findings.
- **Scope:** Phase 8 (`*fix` E2) per [task.md](../../../task.md), [USER_STORIES.md](USER_STORIES.md) (`F35-05 AC1–2`), and [ARCHITECTURE.md](ARCHITECTURE.md) (`§§3–5, 8`):
  - New: `app/lib/core/window/window_intent.dart` (`@immutable WindowIntent`).
  - Modified: `app/lib/core/window/window_service.dart`, `linux_window_service.dart`, `windows_window_service.dart`, `macos_window_service.dart`, `strip_controller.dart`, `app/lib/features/timeline/focus/timeline_focus_controller.dart`, and matching tests in `test/core/window/` and `test/features/timeline/timeline_focus_controller_test.dart`.
- **Method:** Independent verification of Step 0 RED failure logs (`build/f35-phase8/red-window.out`, `red-focus.out`), post-final-edit formatting (`123/0`), focused window and focus suites (`post-window.out`, `post-focus.out`), full test suite (`full-test.out`), static lint/metrics (`lint.out`), and `git diff --check -- app/lib/ app/test/`.

## Step 0 RED vs Post-Fix Verification Matrix

| Gate check | Step 0 RED (`build/f35-phase8/red-*.out`) | Post-final-edit (`build/f35-phase8/*.out`) | Verdict |
| --- | --- | --- | --- |
| `bobp make test FILE=test/core/window` | **192 PASS / 6 FAIL** (`red-window.out`) | **198 PASS / 0 FAIL** (`post-window.out`) | PASS |
| `bobp make test FILE=test/features/timeline/timeline_focus_controller_test.dart` | **9 PASS / 1 FAIL** (`red-focus.out`) | **10 PASS / 0 FAIL** (`post-focus.out`) | PASS |
| Full suite (`bobp make test`) | Baseline not valid until fix | **720 PASS / 5 skips / 0 FAIL** (`full-test.out`) | PASS |
| Static lint & metrics (`bobp make lint`) | — | **PASS** — 0 analyzer issues, 0 unused files, 123/0 formatted, 3 pre-existing + nonfatal `WindowService._onDisplayChangedInner` (21) complexity note (`lint.out`) | PASS |
| Formatting & whitespace (`bobp make format`, `git diff --check`) | — | `123 files (0 changed)`, exit `0` | PASS |

## Task 8.1 Acceptance & Boundary Checks

| Check | Verified behavior & invariants | Inspected evidence | Verdict |
| --- | --- | --- | --- |
| Sole native mutator serialization (`maxActiveMutators <= 1`) | Lazy `_laneTail` / `_laneZoneKey` serializes `initialize`, `applyState`, `reapplyState`, `setWindowMode`, `updateHeights`, `sendToBack`, `restoreToFront`, `focus`, `reassertAppBar`, `_onDisplayChanged`, and `presentInitialFrame` on one lane. | `window_service.dart#L116-L222`; `window_service_test.dart`; `window_service_workarea_measure_test.dart` (+198 PASS). | PASS |
| Reverse `reapplyHandler` & separate placement lane removed | Deleted `StripController.reapplyHandler` assignment and `_runPlacementLane`; standalone `WindowService` executes `reapplyCurrentState` -> `reapplyStateInLane(_stripState)` directly without bouncing out to `StripController`. Coalesced `_enqueuePlacementBatch` / `_drainPlacementBatch` share the sole lane. | `window_service.dart#L256-L302`, `#L711-L776`, `#L860-L877`; `strip_controller.dart`; `window_service_reassert_test.dart`. | PASS |
| Reentrant Windows mode/show callbacks replaced with in-lane helpers | `afterWindowShownWithInputs` calls `applyStateInLane`, `showStrip()` runs `applyStateInLane` + `presentInitialFrameInLane` in one `runInLane` turn, and `onWindowModeChangedWithInputs` calls `reassertInLane()` directly instead of re-entering `reassertAppBar()`. | `windows_window_service.dart#L76-L91`, `#L134-L140`, `#L176-L209`; `windows_window_service_test.dart`. | PASS |
| Linux `didChangeMetrics` & undock isolation | Display notifications and `didChangeMetrics` enqueue onto the sole lane so metrics during `_measureCleanTopWithInputs` undock cannot start a second mutator or dock prematurely. | `window_service.dart#L403-L423`, `#L711-L743`; `linux_window_service.dart#L140-L153`; `window_service_workarea_measure_test.dart`. | PASS |
| Exclusive startup ownership, disposal fences & clock/calendar independence | `initialize` holds the sole lane before runtime listeners attach; `isDisposed` fences post-await native calls and queued lane tasks; `TimelineFocusController` serializes `setWindowMode`/`sendToBack`/`restoreToFront` behind the active lane while `ClockService` and `CalendarController` continue unblocked. | `window_service.dart#L187-L201`, `#L306-L388`; `macos_window_service.dart#L26-L34`; `timeline_focus_controller.dart#L27-L64`; `timeline_focus_controller_test.dart` (10 PASS). | PASS |

Existing Linux skips remain strictly the 5 macOS-only ASWebAuth cases in `test/features/auth/oauth_redirect_handler_test.dart`. Zero new skips or suppressions introduced.

## Results & Handoff

**5/5 verification gates and 5/5 acceptance checks PASS; 0 FAIL.**

- **Preservation:** PID `237798`, incident evidence, and unrelated uncommitted work remain untouched.
- **Handoff:** `@Switch *sec review phase-8`, followed by Morpheus `*lead review phase-8` before Mouse closes Phase 8 and opens Phase 9 (`9.1` E3 `*fix`).

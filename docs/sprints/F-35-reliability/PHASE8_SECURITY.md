# F-35 Phase 8 Security Gate

**Reviewer:** Switch · **Date:** 2026-12-05  
**Verdict:** No blocking findings. Recorded after [Trin QA PASS](PHASE8_QA.md), focused window `198 PASS` (`build/f35-phase8/post-window.out`), focus `10 PASS` (`build/f35-phase8/post-focus.out`), full `720 passed / 5 skips / 0 failed` (`build/f35-phase8/full-test.out`), and `bobp make lint` PASS (`build/f35-phase8/lint.out`).

## Scope and Method

Bounded security review of Phase 8 Task `8.1` across `app/lib/core/window/window_intent.dart`, `window_service.dart`, `linux_window_service.dart`, `windows_window_service.dart`, `macos_window_service.dart`, `strip_controller.dart`, and `app/lib/features/timeline/focus/timeline_focus_controller.dart`.

Reviewed boundaries: disposal and lifecycle fencing across async awaits, elimination of reentrant native callback escalation/deadlock paths, immutability of `WindowIntent`, clock/calendar isolation from stalled native execution, FFI/plugin surface invariance, and automatic Gitleaks precommit reliance per [SDLC](../../SDLC.md).

## Boundary Assessment

| Boundary | Assessment |
| --- | --- |
| Disposal & late-continuation fences | PASS: `WindowService.runInLane` settles safely when disposed (`StateError` for non-nullable returns, immediate null for void/nullable) and checks `_disposed` both on enqueue and inside `run()` before invocation (`window_service.dart#L187-L201`). Subclasses (`linux_window_service.dart#L118-L168`, `windows_window_service.dart#L77-L183`, `macos_window_service.dart#L27-L32`) and `TimelineFocusController` (`_disposed` + `_zOrderGen` timer fencing, `timeline_focus_controller.dart#L32-L64`) block post-dispose mutations. |
| Reentrancy & deadlock prevention | PASS: Zone-key reentrancy guard (`_isInSoleLane`), removal of reverse `StripController.reapplyHandler`, and replacement of `WindowsWindowService.onWindowModeChanged -> reassertAppBar` with `reassertInLane()` (`windows_window_service.dart#L204`) eliminate lane-on-lane self-deadlock and competing mutator windows. Startup `initialize` holds exclusive lane ownership before registering `WidgetsBindingObserver` / `DisplayService` listeners (`window_service.dart#L339-L345`). |
| Immutable intent & clock/calendar independence | PASS: `@immutable WindowIntent` carries non-secret UI/window state only (`window_intent.dart`). Native lane stalls cannot block `ClockService` ticks or `CalendarController` refreshes (verified in `timeline_focus_controller_test.dart`). |
| Native surface, secrets & hygiene | PASS: Zero edits to `window_adapter.dart`, C++/GTK runner/plugins, `windows_app_bar.dart`, `linux_dock_window_manager.dart`, `pubspec.yaml`, or auth/token paths. `bobp make lint` clean (0 analyzer issues, 0 unused files, 123/0 formatted, `git diff --check` clean). Automatic pre-commit Gitleaks remains relied upon per SDLC. |

## Findings and Next Action

No blocking findings in Phase 8 scope. Nonfatal complexity metric note on `WindowService._onDisplayChangedInner` (21) is noted for Phase 9 awareness when readback/observation is added. Adapter readback provenance, native command/execution/observation deadlines, timeout quarantine, and effect-key deduplication remain Phase 9 (`9.1`). Live process `PID 237798` and unrelated uncommitted work remain untouched.

**Next:** Morpheus performs the bounded Phase 8 lead review (`PHASE8_LEAD.md`) before Mouse closes Phase 8.

security gate (phase 8): No blocking findings

Severity: Info | Verdict: No blocking findings | Owner: Morpheus

# F-35 Phase 7 Refactoring Plan (E1): Pure Native Helper & Input Move

- **Author:** Morpheus · **Date:** 2026-12-05
- **Scope:** Phase 7 Task `7.1` (E1: pure move of native helper bodies and explicit inputs under the executor seam in `WindowService` and platform subclasses).
- **Controlling rule (`LOOP_REFACTOR` / Two-Hats):** Zero behavioral change. Do NOT add sole-lane routing, remove `reapplyHandler`, alter Windows mode callbacks, or add observation/deadlines/dedup (those belong to Phases 8 and 9).

## 1. Boundary & File Ownership

| File | Structural Refactoring Scope | Invariants Preserved |
| --- | --- | --- |
| `app/lib/core/window/window_service.dart` | Add `@immutable class WindowExecutionInputs` and `@protected WindowExecutionInputs captureExecutionInputs()`. Add pass-through executor seam (`@protected Future<T> executeNativeStep<T>(Future<T> Function() action)`) and move native helper bodies (`_applyStateWithInputs`, `_sizeForWithInputs`, `_applyModeWithInputs`, `_applyZOrderStep`, `_applyInitializeSequence`, `_moveToDisplayWithInputs`, `_reassertSequence`, `_onDisplayChangedSequence`) to accept explicit `WindowExecutionInputs` and run through `executeNativeStep`. | Exact call order (`updateShadow` → `applyReservation` → `_strategy.applySize` → `logGeometry` → `probeGeometryLater`), `reapplyHandler` reverse callback, `_runPlacementLane`, `_displayPollTimer`, `DEC-009` reserve-before-size, `DEC-012` clean-top & settle, zero policy/timeout changes. |
| `app/lib/core/window/linux_window_service.dart` | Move Linux native helper bodies (`_reserveLinuxStrutWithInputs`, `_baseTopForWithInputs`, `_measureCleanTopWithInputs`, `_awaitWindowAt`, `_acceptWithInputs`, `_undockInSeam`) onto explicit `WindowExecutionInputs` routed via `executeNativeStep`, delegated from the preserved `@protected` hooks. | Linux clean-top `_memo` identity/threshold, two-reading agreement, `_measuring` guard, hidden-no-reservation, `positionSettleTimeout`, `workAreaTimeout`, `refreshDisplaysOnMetrics = true`. |
| `app/lib/core/window/windows_window_service.dart` | Move Windows native helper bodies (`_bandWidthPxFor`, `_bandHeightPxFor`, `_applyWindowsReservationWithInputs`, `_presentInitialFrameWithInputs`, `_onWindowModeChangedWithInputs`, `_releaseReservationInSeam`) onto explicit `WindowExecutionInputs` routed via `executeNativeStep`, delegated from preserved `@protected` hooks. | Reserve-before-size, `ceil()` band height, `1px` shrink-settle + `presentFrame` + origin re-pin, hidden/overlay release returning `Offset(xOffset, 0)`, reentrant `reassertAppBar()` in `onWindowModeChanged` (until Phase 8). |
| `app/lib/core/window/macos_window_service.dart` | Route `performShow()` post-frame `wm.show()`/`wm.focus()` sequence through `executeNativeStep`. | Exact post-frame callback scheduling and completion timing. |
| `app/test/core/window/` | Keep all preexisting test assertions unchanged. Verify full `test/core/window/` parity before and after extraction. | Zero assertions weakened, deleted, or modified to force green output. |

## 2. Preflight & Parity Sequence

1. **Trin preflight (`build/f35-phase7/`):** Run `bobp make test FILE=test/core/window`, full `bobp make test`, and `bobp make lint` BEFORE any edit under `app/lib/`.
2. **Neo pure extraction:** Implement `WindowExecutionInputs`, `executeNativeStep`, and explicit-input helper moves cleanly across `window_service.dart` and its three platform subclasses, keeping every public and `@protected` override signature backward-compatible with all existing tests and fakes.
3. **Trin post-move parity:** Run `bobp make format`, `bobp make test FILE=test/core/window`, full `bobp make test`, and `bobp make lint` AFTER the move with zero edits to preexisting assertions.
4. **Gates:** Trin `*qa verify phase-7` → Switch `*sec review phase-7` → Morpheus `*lead review phase-7` (`LOOP_REFACTOR` rubric).

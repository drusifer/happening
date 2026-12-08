# F-35 Phase 5 Refactoring Plan (D1): Visibility Orchestration Extraction

- **Author:** Morpheus · **Date:** 2026-12-04
- **Scope:** Phase 5 Tasks `5.1` (characterization) and `5.2` (pure move into `StripController` + adjacent visibility/animation port).
- **Controlling rule (`LOOP_REFACTOR` / Two-Hats):** Zero behavioral change. Do NOT mix Phase 6 authority/generation-fencing, 1s animation timeout, or cancellation fixes into Phase 5.

## 1. Boundary & File Ownership

| Artifact | Ownership & Action | Layering Rule |
| --- | --- | --- |
| `app/lib/core/window/strip_visibility_port.dart` (new) | Immutable callback/port value bridging view animation (`animateToHidden`, `animateToShown`), view cleanup (`prepareHideCollapse`, `prepareShowContent`, `isMounted`), and focus z-order (`isSentToBack`, `restoreToFront`, `sendToBack`). | Lives in `core/window/` — must NOT import `features/`. |
| `app/lib/core/window/strip_controller.dart` | Owns `isMiniRendered` (`ChangeNotifier`-published), `_preHideSentToBack`, and orchestration methods `hideStrip()` / `showStrip()` using the attached `StripVisibilityPort` (plus existing `collapse`, `collapseFromHover`, `expand`, `hide`, `show`, `refreshPlacement`, `reapply`, `updateMiniFootprint` untouched). | Retains exact gate & native semantics; new methods kept small to avoid lint complexity warnings. |
| `app/lib/features/timeline/timeline_strip.dart` | Removes `_isHidden`, `_preHideSentToBack`, `_hideStrip()`, and `_showStrip()`. Keeps mechanical `_hideAnim` (`300ms`), local `_mutedMeetingStartTime`, and `_buildLayout` switch `(_stripController.isMiniRendered || _hideAnim.value < 1.0)`. | Hide/show taps delegate to `_stripController.hideStrip()` / `_stripController.showStrip()`. |
| Tests (Task 5.1 then 5.2) | `timeline_strip_hide_test.dart`, `timeline_strip_test.dart`, `timeline_focus_controller_test.dart`, `strip_controller_test.dart` (`countdown_audio_service_test.dart` if needed). | Existing + 5.1 characterization assertions remain **unchanged** across 5.2 to prove 100% behavioral parity. |

## 2. Behavioral Invariants to Characterize (5.1) & Preserve (5.2)

1. **Hide sequence:**
   `restoreToFront` (if sent-to-back, remembering `_preHideSentToBack = true`) → view clears hover/settings & `_lastSentExpansionState = collapsed` → `StripController.collapse()` (abort cleanly if `!isCompleted` or unmounted) → `isMiniRendered = true` (`notifyListeners`) → `300ms` reverse fade (`_hideAnim.reverse()`) → `StripController.hide()` (mini resize).
2. **Show sequence:**
   `isMiniRendered = false` (`notifyListeners`) & view clears `_isHoveringStrip` (note: `_hideAnim.value` remains `0.0 < 1.0`, so mini widget stays painted until forward fade finishes) → `StripController.show()` (native show; abort cleanly before fade if `!isCompleted` or unmounted) → `300ms` forward fade (`_hideAnim.forward()`) → if `_preHideSentToBack`, `sendToBack()` last and clear `_preHideSentToBack = false`.
3. **Timings & grace:** `300ms` hide/show animation (`_hideAnim`), `250ms` default `hoverCollapseDelay` on `StripController.collapseFromHover()`.
4. **Focus, settings & lifecycle:**
   - Opening settings stays expanded on `AppLifecycleState.inactive`; closed settings collapses on focus loss while shown.
   - While hidden, lifecycle loss / hover / incidental `collapse()` or `expand()` do not inflate mini to full width.
   - While `isSentToBack == true`, hovering the strip does not expand.
   - `_toggleSendToBack()` continues to run `_resetToFreshCollapsedState()` + `refreshPlacement()` before `sendToBack()` or after `restoreToFront()`; 10s auto-restore stays isolated.
5. **Audio / mute:** Tapping mini `CountdownDisplay` while hidden mutes the current meeting target (`_mutedMeetingStartTime = tickTarget`, `_audioService.stop()`) and restores the strip via `showStrip()`, keeping that meeting muted on the full strip.

## 3. Execution Gate Sequence

1. **Trin baseline verify:** Confirm Phase 4 green tree (`686 passed / 5 skips / 0 failed`, `lint PASS`) before Task 5.1.
2. **Task 5.1 (Neo):** Add characterization tests for all invariants above; verify Task 5.1 targets AND run full `bobp make test` + `bobp make lint` immediately **before** Task 5.2 extraction (save logs in `build/f35-phase5/`).
3. **Task 5.2 (Neo):** Perform the pure extraction into `StripVisibilityPort` + `StripController` + `TimelineStrip` with **zero changes to existing test assertions**; run Task 5.2 focused checks AND full `bobp make test` + `bobp make lint` immediately **after** extraction (save logs in `build/f35-phase5/`).
4. **Phase 5 Gates:** Trin `*qa verify phase-5` → Switch `*sec review phase-5` → Morpheus `*lead review phase-5` (`LOOP_REFACTOR` rubric).

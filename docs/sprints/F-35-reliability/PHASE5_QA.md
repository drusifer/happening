# F-35 Phase 5 QA: characterization & pure visibility orchestration move

- **Reviewer / date:** Trin, 2026-12-04.
- **Verdict: PASS** — 100% behavioral parity and zero regressions across Tasks `5.1` and `5.2`. No blocking QA findings.
- **Scope:** Phase 5 (`*refactor` D1) per [PHASE5_REFACTOR_PLAN.md](PHASE5_REFACTOR_PLAN.md):
  - Task `5.1`: Characterization tests across `timeline_strip_hide_test.dart`, `strip_controller_test.dart`, `timeline_strip_test.dart`, `timeline_focus_controller_test.dart`, and `countdown_audio_service_test.dart`.
  - Task `5.2`: Extraction of `hideStrip()`, `showStrip()`, `isMiniRendered`, and `_preHideSentToBack` into `app/lib/core/window/strip_controller.dart` via `app/lib/core/window/strip_visibility_port.dart`, with `app/lib/features/timeline/timeline_strip.dart` retaining `_hideAnim`, `_prepareHideCollapse`, `_prepareShowContent`, and `_mutedMeetingStartTime`, plus unit tests for `StripVisibilityPort` orchestration.
- **Method:** Independent inspection of `PHASE5_REFACTOR_PLAN.md`, `git diff`, production/test sources, pre-move baseline (`build/f35-phase5/pre-test.out`, `pre-lint.out`), and post-move final evidence (`build/f35-phase5/post-test.out`, `post-lint.out`, focused suites). Trin made zero source edits or runtime/deploy/git actions.

## Pre-Move vs Post-Move Parity Summary

| Gate check | Pre-move baseline (after 5.1, before 5.2) | Post-move final (after 5.2) | Verdict |
| --- | --- | --- | --- |
| Full test suite (`bobp make test`) | **694 passed / 5 skips / 0 failed** (`build/f35-phase5/pre-test.out`) | **697 passed / 5 skips / 0 failed** (`build/f35-phase5/post-test.out`; +3 `StripVisibilityPort` unit tests) | PASS |
| Static lint & metrics (`bobp make lint`) | **PASS** — 0 analyzer issues, 0 unused files, 120/0 formatted, 3 pre-existing complexity warnings (`build/f35-phase5/pre-lint.out`) | **PASS** — 0 analyzer issues, 0 unused files, 121/0 formatted, same 3 pre-existing complexity warnings (`build/f35-phase5/post-lint.out`) | PASS |
| Existing & 5.1 test assertions | Baseline green | Zero preexisting or 5.1 assertions modified or deleted across 5.2 | PASS |
| Pure refactor boundary (Two-Hats) | Characterization only | No Phase 6 generation-fencing, 1s animation timeout, or cancellation fixes mixed in | PASS |

## Acceptance & Parity Matrix

| Case / trace | Scenario verified | Inspected source & test evidence | Verdict |
| --- | --- | --- | --- |
| P5-1 Hide/show sequence & z-order parity | Hide runs `restoreToFront` (if sent-to-back, capturing `_preHideSentToBack`) → `prepareHideCollapse` (clear hover/settings, reset `_lastSentExpansionState`) → `collapse()` → `isMiniRendered = true` (`notifyListeners`) → `300ms` reverse fade (mini visible, `hide()` waits past `299ms`) → `hide()`. Show runs `isMiniRendered = false` + `prepareShowContent` (mini stays painted while `_hideAnim.value < 1.0`) → `show()` → `300ms` forward fade (past `299ms`) → `sendToBack()` last when `_preHideSentToBack`. | `strip_controller.dart#L138-L209`, `strip_visibility_port.dart#L17-L37`, `timeline_strip.dart#L185-L197`, `#L654-L668`, `#L819`; `timeline_strip_hide_test.dart#L455-L538` (16 PASS); `strip_controller_test.dart#L537-L660` (32 PASS). | PASS |
| P5-2 Failed hide/show recovery & state preservation | Aborted pre-hide `collapse()` prevents `isMiniRendered = true`, reverse fade, and `hide()`; failed `show()` skips forward fade and preserves `_preHideSentToBack` until a subsequent `showStrip()` retry succeeds. | `strip_controller.dart#L154-L172`, `#L192-L206`; `timeline_strip_hide_test.dart#L540-L569`; `strip_controller_test.dart#L622-L659`. | PASS |
| P5-3 Timings & grace parity | `_hideAnim` duration remains `300ms`; `StripController.hoverCollapseDelay` defaults to `250ms` (holds at `249ms`, collapses at `250ms`); `TimelineFocusController.restoreTimeout` defaults to `10s` and `dispose()` cancels pending auto-restore. | `timeline_strip.dart#L175-L179`, `strip_controller.dart#L29`; `strip_controller_test.dart#L516-L534` (32 PASS); `timeline_focus_controller_test.dart#L139-L155` (8 PASS). | PASS |
| P5-4 Focus, settings, lifecycle & hidden isolation | Hover and `AppLifecycleState.inactive`/`paused` while hidden do not inflate mini strip or open `HoverDetailOverlay`. Hover while `isSentToBack == true` does not expand and resumes after `restoreToFront`. | `timeline_strip.dart#L476-L500`, `strip_controller.dart#L261-L267`; `timeline_strip_hide_test.dart#L571-L615`; `timeline_strip_test.dart#L572` (34 PASS). | PASS |
| P5-5 Audio / mute persistence | Tapping mini `CountdownDisplay` mutes target meeting (`_mutedMeetingStartTime`, `_audioService.stop()`), invokes `_stripController.showStrip()`, and keeps mute active on full strip; `updateRemainingSeconds(..., enabled: false)` stops playback. | `timeline_strip.dart#L1051-L1060`; `timeline_strip_hide_test.dart#L617-L672`; `countdown_audio_service_test.dart#L128-L135` (13 PASS). | PASS |
| P5-6 Layering & formatting hygiene | `StripVisibilityPort` lives in `app/lib/core/window/strip_visibility_port.dart` with zero `features/` imports; `git diff --check` clean; 121 files formatted with 0 changes. | `strip_visibility_port.dart#L1-L38`; `build/f35-phase5/post-lint.out`; `git diff --check`. | PASS |

## Final Execution Evidence Summary

| Check | Saved artifact / log | Result |
| --- | --- | --- |
| Pre-move baseline (`bobp make test` & `bobp make lint`) | `build/f35-phase5/pre-test.out`, `build/f35-phase5/pre-lint.out` | **694 PASS / 5 skips / 0 FAIL**, lint **PASS** |
| Focused suites (`strip_controller`, `timeline_strip_hide`, `timeline_strip`, `timeline_focus_controller`, `countdown_audio_service`) | `agents/neo/state.md` & `build/build.out` | 32 + 16 + 34 + 8 + 13 all PASS |
| Post-move full suite (`bobp make test`) | `build/f35-phase5/post-test.out` | **697 PASS / 5 skips / 0 FAIL** |
| Post-move lint (`bobp make lint`) | `build/f35-phase5/post-lint.out` | **PASS** (0 analyzer issues, 0 unused files, 121/0 formatted, 3 pre-existing complexity warnings only) |

Existing Linux skips remain solely the 5 macOS-only ASWebAuth cases in `test/features/auth/oauth_redirect_handler_test.dart` (`skip: !_isMacOS`). No new skips, suppressions, or test-assertion rewrites were introduced.

## Results & Handoff

**6/6 Phase 5 parity checks PASS; 0 FAIL; 0 BLOCKED.**

- **Limitations:** Pure refactoring preserves existing widget/controller behavior without fixing Phase 6 authority/generation-fencing or 1s animation cancellation limits (intentionally deferred to Phase 6). Native GTK presentation remains Phases 10–12 scope.
- **Preservation:** PID `237798`, incident evidence, and unrelated uncommitted work were left untouched.
- **Handoff:** `@Switch *sec review phase-5`, followed by Morpheus `*lead review phase-5` before Mouse closes Phase 5.

# F-35 Phase 6 QA: Authoritative intent and animation cancellation

- **Reviewer / date:** Trin, 2026-12-04.
- **Verdict: PASS** — All Task `6.1` / `F35-04 AC1, 3–5` acceptance criteria and regression gates verified green with zero new lint/complexity warnings. No blocking QA findings.
- **Scope:** Phase 6 (`*fix` D2) per [task.md](../../../task.md), [USER_STORIES.md](USER_STORIES.md) (`F35-04 AC1, 3–5`), and [ARCHITECTURE.md](ARCHITECTURE.md) (`§§3–5, 8`):
  - `app/lib/core/window/presentation_state.dart` (new immutable `PresentationState` + `VisibilityPhase`).
  - `app/lib/core/window/strip_visibility_port.dart` (added optional `cancelAnimation` and `snapAnimationToState`).
  - `app/lib/core/window/strip_controller.dart` (generation-fenced `hideStrip`/`showStrip`, `shouldRenderMini`, 1s `animationTimeout`, `verifyState` native no-op rejection, coordinated `_refreshPlacement`, hidden incidental-expansion guard, idempotent `dispose()`).
  - `app/lib/features/timeline/timeline_strip.dart` (removed `_hideAnim.value < 1.0` build-time visibility split, wrapped `TickerFuture.orCancel` handling `TickerCanceled`, wired `cancelAnimation` + `snapAnimationToState`, ordered `dispose()`, `reportRequest` wrapping on hide/show taps).
  - `app/test/core/window/strip_controller_test.dart` (+11 Phase 6 tests) and `app/test/features/timeline/timeline_strip_hide_test.dart` (+4 widget tests).
- **Method:** Independent inspection of Step 0 RED reproduction logs (`build/f35-phase6/red-phase6.out`), source diffs, post-final-edit focused logs, full suite (`build/f35-phase6/full-test.out`), lint (`build/f35-phase6/lint.out`), and `git diff --check`. Trin made zero source edits or runtime/deploy/git actions.

## Step 0 RED Reproduction vs Final Green Verification

| Gate check | Step 0 RED before `app/lib/` edits | Post-final-edit green result | Verdict |
| --- | --- | --- | --- |
| `strip_controller_test.dart` | **32 PASS / 6 FAIL** (`build/f35-phase6/red-strip-controller.out`) | **43 PASS / 0 FAIL** (`build/f35-phase6/focused-strip-controller.out`) | PASS |
| `timeline_strip_hide_test.dart` | **18 PASS / 1 FAIL** (`build/f35-phase6/red-hide.out`) | **20 PASS / 0 FAIL** (`build/f35-phase6/focused-hide.out`) | PASS |
| `timeline_strip_test.dart` | Baseline 34 PASS | **34 PASS / 0 FAIL** (`build/f35-phase6/focused-strip.out`) | PASS |
| Full suite (`bobp make test`) | Baseline 697/5/0 | **712 PASS / 5 skips / 0 FAIL** (`build/f35-phase6/full-test.out`) | PASS |
| Static lint & metrics (`bobp make lint`) | Baseline PASS (3 pre-existing warnings) | **PASS** — 0 analyzer issues, 0 unused files, 122/0 formatted, same 3 pre-existing complexity warnings (`build/f35-phase6/lint.out`) | PASS |

## Acceptance Criteria & Test Coverage Matrix

| Criterion | Verified behavior & edge cases | Inspected source & test evidence | Verdict |
| --- | --- | --- | --- |
| `F35-04 AC1` Sole coordinator visibility truth | `_presentation` (`PresentationState`) owns `desiredState`, `confirmedState`, `generation`, `phase`, `animationTarget`, and `lastResult`. `_buildLayout` switches solely on `_stripController.shouldRenderMini`; `_onHideAnimTick` and `_hideAnim.value < 1.0` removed. `snapAnimationToState` keeps `_hideAnim.value` synced to `confirmedState` on rollback/timeout/no-op. | `presentation_state.dart#L29-L68`, `strip_controller.dart#L59-L121`, `timeline_strip.dart#L449-L452`, `#L827`; `strip_controller_test.dart#L582-L621`, `#L895-L936`. | PASS |
| `F35-04 AC3` Rapid reversals, refresh & 1s bounded cancellation | `_activeVisibilityGen` fences every await in `_runHideStrip` and `_runShowStrip`; superseding transitions call `_retireActiveVisibility(RequestStatus.superseded)` and `_visibilityPort?.cancelAnimation`, settling interrupted `hideStrip`/`showStrip` callers immediately without executing late `hide()` or `sendToBack()` or clearing `_preHideSentToBack`. View awaits `tickerFuture.orCancel` catching `TickerCanceled` cleanly. `_awaitAnimation` bounds animations to injected `animationTimeout` (default `1s`), canceling view animation, snapping back, and settling `RequestFailure.deadline`. `_refreshPlacement` waits for active visibility via `_waitForActiveVisibility` without superseding `show()`, and stays immediate when idle (`_activeVisibilityDone != null` guard). Hidden incidental `expand()`/`collapse()`/`collapseFromHover()` are ignored while `confirmedState == hidden` OR actively hiding, while failed `hide()` leaves full strip hoverable. | `strip_controller.dart#L97-L109`, `#L161-L408`, `timeline_strip.dart#L195-L198`, `#L441-L447`; `strip_controller_test.dart#L721-L773`, `#L797-L893`, `#L938-L984`; `timeline_strip_hide_test.dart#L676-L699`, `#L717-L745`. | PASS |
| `F35-04 AC4` Safe disposal during animation/transition | `StripController.dispose()` is idempotent (`if (_disposed) return`), settles active visibility/animation/hover/gates with `RequestStatus.disposed`, cancels active view animation before `_hideAnim.dispose()` in `_TimelineStripState.dispose()`, and suppresses post-dispose native calls or `notifyListeners()`. | `strip_controller.dart#L210-L224`, `#L533-L545`, `timeline_strip.dart#L361-L362`; `strip_controller_test.dart#L775-L795`; `timeline_strip_hide_test.dart#L747-L765`. | PASS |
| `F35-04 AC5` Native no-op / failure & retryability | Optional `verifyState` and `_apply`/`_confirmState` reject failed/no-op native applications with `RequestResult(RequestStatus.failed, failure: RequestFailure.handler)`, revert `shouldRenderMini`, snap animation to `confirmedState`, preserve prior confirmation (`failed show` keeps `hidden` protected from `expand()`), and retain retryable `desiredState` for identical retries (`_lastNativeHideAttempted` ensures retried `showStrip` still calls native `show`). | `strip_controller.dart#L62`, `#L283-L287`, `#L479-L527`; `strip_controller_test.dart#L849-L868`, `#L895-L936`, `#L986-L1042`; `timeline_strip_hide_test.dart#L701-L715`. | PASS |
| Boundary & hygiene parity | Zero edits to `window_service.dart`, `window_adapter.dart`, platform window services, `async_gate.dart`, or `timeline_focus_controller.dart` (Phases 7–9 scope). `git diff --check` clean; 0 new complexity warnings (`AsyncGate.send` 25, `_buildMiniWidget` 26, `_buildCountdownPositioned` 25 only). | File timestamps & `git diff --check`; `build/f35-phase6/lint.out`. | PASS |

Existing Linux skips remain solely the 5 macOS-only ASWebAuth cases in `test/features/auth/oauth_redirect_handler_test.dart` (`skip: !_isMacOS`). No new skips, suppressions, or weakened assertions were introduced.

## Results & Handoff

**5/5 Phase 6 QA criteria PASS; 0 FAIL; 0 BLOCKED.**

- **Limitations:** Native command lane deduplication/executor unification, platform readback (`WindowAdapter`), and real-desktop GTK presentation/freeze soak remain Phases 7–12 scope.
- **Preservation:** PID `237798`, incident evidence, and unrelated uncommitted work remain untouched.
- **Handoff:** `@Switch *sec review phase-6`, followed by Morpheus `*lead review phase-6` before Mouse closes Phase 6.

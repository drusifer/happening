# F-35 Phase 6 Security Gate

**Reviewer:** Switch · **Date:** 2026-12-04  
**Verdict:** No blocking findings. Recorded after [Trin QA PASS](PHASE6_QA.md), focused `43/20/34 PASS`, full `712 passed / 5 skips / 0 failed` (`build/f35-phase6/full-test.out`), and `bobp make lint` PASS (`build/f35-phase6/lint.out`).

## Scope and Method

Bounded security review of Phase 6 Task `6.1` across `app/lib/core/window/presentation_state.dart`, `app/lib/core/window/strip_visibility_port.dart`, `app/lib/core/window/strip_controller.dart`, `app/lib/features/timeline/timeline_strip.dart`, and matching tests.

Reviewed boundaries: generation fencing across async suspension points (`_isCurrentVisibility`, `_retireActiveVisibility`), click-eating / hidden-window inflation resistance (`_ignoresIncidentalExpansion`, failed `show()` / native no-op handling), bounded animation timer resource hygiene (`_awaitAnimation` 1s `animationTimeout`, idempotent `dispose()`), layer isolation (`core/window/` free of `features/` imports), and automatic Gitleaks precommit reliance per [SDLC](../../SDLC.md).

## Boundary Assessment

| Boundary | Assessment |
| --- | --- |
| Generation & mounted/disposal fencing | PASS: Every async yield inside `_runHideStrip()` and `_runShowStrip()` (`strip_controller.dart#L246-L310`) re-checks `_isCurrentVisibility(gen)` (`!_disposed && _activeVisibilityGen == gen && isMounted()`) before mutating state or invoking `hide()`, `sendToBack()`, or clearing `_preHideSentToBack`. `dispose()` is idempotent, settles pending waiters with `RequestStatus.disposed`, cancels active animations, and runs before `_hideAnim.dispose()` (`timeline_strip.dart#L361-L362`). |
| Hidden-state integrity & anti-inflation | PASS: `_ignoresIncidentalExpansion` (`strip_controller.dart#L102-L109`) blocks stray `expand()`, `collapse()`, and `collapseFromHover()` whenever `confirmedState == StripState.hidden` OR actively hiding (`_inFlightDirectHideGen != null` or active visibility targeting `hidden`). Failed or no-op `show()`/`showStrip()` retains `confirmedState == StripState.hidden` and keeps `shouldRenderMini == true` (`#L238`, `#L484-L527`), preventing hover/focus events from inflating an invisible/mini strip into a full-width click-eating window. |
| Bounded timers & cancellation safety | PASS: `_awaitAnimation` (`#L324-L366`) enforces `animationTimeout` (default `1s`), cancels timers in `finally` and `_retireActiveVisibility`, and view-side `_awaitAnimation(TickerFuture)` catches `TickerCanceled` on `tickerFuture.orCancel` (`timeline_strip.dart#L441-L447`), eliminating hung futures and timer leaks. All 4 UI hide/show handlers route outcomes through `reportRequest`. |
| Layering, I/O & dependency hygiene | PASS: `presentation_state.dart` and `strip_visibility_port.dart` are pure `@immutable` value types in `core/window/` with zero `features/` imports, no new packages, no IPC/network/file I/O, and no secret-bearing strings. Automatic pre-commit Gitleaks remains enabled per owner instruction. |

## Findings and Next Action

No blocking findings or accepted risks in Phase 6 scope. Native mutation lane unification and readback verification (Phases 7–9) plus local desktop GTK soak/acceptance (Phases 10–12) remain future gated phases. Live process `PID 237798` and unrelated uncommitted work remain untouched.

**Next:** Morpheus performs the bounded Phase 6 lead review (`PHASE6_LEAD.md`) before Mouse closes Phase 6.

security gate (phase 6): No blocking findings

Severity: Info | Verdict: No blocking findings | Owner: Morpheus

# F-35 Phase 4 Security Gate

**Reviewer:** Switch · **Date:** 2026-12-04  
**Verdict:** No blocking findings. Recorded after [Smith Visual Gate APPROVE](PHASE4_VISUAL_GATE.md), [Trin QA PASS](PHASE4_QA.md), final `686 passed / 5 existing skips / 0 failed` (`build/f35-phase4/full-test.out`), and `bobp make lint` PASS (`build/f35-phase4/lint.out`).

## Scope and Method

Bounded manual security review of the Phase 4 diff across `app/lib/app.dart`, `app/lib/features/calendar/calendar_controller.dart`, `app/lib/features/timeline/timeline_strip.dart`, `app/lib/features/timeline/mini_countdown_fit.dart`, `app/lib/core/window/strip_controller.dart`, `app/lib/core/window/window_service.dart`, and deletion of `calendar_freshness.dart` / `intentRevision`.

Assets remain appointment confidentiality, account-scoped schedule integrity, and availability of core calendar/countdown/window controls. Reviewed threats: cross-account leakage during snapshot consumer migration, raw error/credential/event payload exposure, unintended external actions or privilege escalation from mini/full refresh or Send-to-Back UX reset, and UI/race re-entrancy.

## Boundary Assessment

| Boundary | Assessment |
| --- | --- |
| Account & snapshot isolation | PASS: `HappeningApp` (`app/lib/app.dart#L287-L309`) binds `StreamBuilder<ScheduleSnapshot>` exclusively by `ValueKey(_calendar!.accountEpoch)` and feeds `ScheduleSnapshot` directly to `TimelineStrip` with the transitional nullable-list bridge removed (`CalendarController.lastEvents` deleted). Sign-out retirement, mounted/epoch guards, and per-account/per-source raw budgets from Phase 3 remain intact. |
| Surface & data minimization (2026-12-04 direction) | PASS: Complete removal of `calendar_freshness.dart` and status/details UI eliminates any UI surface for source failure summaries, timestamps, or detail popovers. No provider errors, OAuth tokens, credentials, or raw calendar payloads are rendered in tooltip/semantics/mini widgets (mini refresh exposes only fixed tooltip/semantic label `'Refresh calendar'`). |
| Control separation & re-entrancy | PASS: Both full-strip and mini `Icons.refresh` call `calendarController?.refresh()` exclusively—no native placement, focus, reveal, mute, or external I/O side effects. Send-to-Back (`_toggleSendToBack()` in `app/lib/features/timeline/timeline_strip.dart#L405-L423`) serializes UX reset + placement reassertion behind an in-flight `_togglingSendToBack` guard and `StripController.refreshPlacement()`'s existing `AsyncGate` coalescing, checking `mounted` across awaits before invoking `sendToBack()` or resetting collapsed state. |
| Sizing & resource bounds | PASS: `CountdownMetrics` and `miniCountdownMaxScale` (`mini_countdown_fit.dart`) are pure layout computations bounded to digit/hour-count metrics; `_syncMiniFootprint` updates `WindowService.setMiniFootprint` / `StripController.updateMiniFootprint` only at account/style/font/target hour-digit boundaries (never on 1s/10s ticks) and performs no external I/O or unbounded allocation. |
| Dependencies, secrets & privileges | PASS: No new package dependencies, persistence mechanisms, endpoints, or OS privileges added. Per [SDLC](../../SDLC.md) and owner preference, automatic Gitleaks pre-commit remains the secret check; Switch ran no extra scans, builds, or test runs. |

## Findings and Next Action

No security findings or accepted risks in Phase 4 scope. Native GTK presentation, compositor frame-sync, and unattended reliability remain deferred to Phases 10–12. Live process `PID 237798` and all unrelated uncommitted work remain untouched.

**Next:** Morpheus performs the bounded Phase 4 lead review (`PHASE4_LEAD.md`) before Mouse closes Phase 4.

security gate (phase 4): No blocking findings

Severity: Info | Verdict: No blocking findings | Owner: Morpheus

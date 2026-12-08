# F-35 Phase 4 Lead Review

**Reviewer:** Morpheus · **Date:** 2026-12-04  
**Verdict: APPROVE — Phase 4 snapshot consumer migration, mini fit, calendar-only refresh, and Send-to-Back reset.**

Prerequisites verified on disk:
- [Smith Visual & UX Gate APPROVE](PHASE4_VISUAL_GATE.md) (`hover_card_alignment.png` preserved unmodified `1cac9152fd5e97a2f6eeac09db531f97b89c4a699f65b6859807e4c0e55469c1`; `timeline_strip_mini_widget.png` updated to `9b4eb22eaefdd488f2adf7a87695a7abbfe353e360b534559b6227847a63a3be`).
- [Trin QA PASS](PHASE4_QA.md) (7/7 scoped verification traces, 0 failures).
- [Switch Security Gate: No blocking findings](PHASE4_SECURITY.md).
- Final unchanged-code evidence: `build/f35-phase4/full-test.out` (**686 passed / 5 existing macOS OAuth skips / 0 failed**) and `build/f35-phase4/lint.out` (**PASS**: 0 analyzer issues, 0 unused files, 120 files formatted / 0 changed; only the 3 pre-existing complexity warnings on `AsyncGate.send`, `_buildMiniWidget`, and `_buildCountdownPositioned`).

## Architecture & Scope Assessment

| Area | Lead assessment |
| --- | --- |
| Alignment with 2026-12-04 user direction | PASS. Cleanly dropped `calendar_freshness.dart` status/details UI and `StripController.intentRevision` lease plumbing, eliminating speculative modal/details complexity while preserving orthogonal responsibilities. |
| Snapshot consumption & bridge removal | PASS. `app.dart` and `TimelineStrip` consume `ScheduleSnapshot` directly (`events` and `isLoading` derived from snapshot truth) with `CalendarController`'s transitional nullable-list bridge removed. `ValueKey(_calendar!.accountEpoch)` continues to isolate accounts without resetting strip visibility/focus/mute state on calendar source updates. |
| Control separation (Refresh vs Send-to-Back) | PASS. Both full-strip and mini `Icons.refresh` are strictly calendar-only (`calendarController?.refresh()`), decoupled from native window placement, hover state, settings modal, or strip visibility. `_toggleSendToBack()` cleanly owns collapsed UX reset + `_stripController.refreshPlacement()` (before `sendToBack()` when lowering, after `restoreToFront()` when restoring) behind a `_togglingSendToBack` re-entrancy guard, while leaving the 10s auto-restore path isolated. |
| Mini footprint & urgency fit (`mini_countdown_fit.dart`) | PASS. Measured `kMiniFixedAllocation = 102` cleanly accommodates the 2-control mini bar (`[>]` Show + `[↻]` Refresh) plus padded `1.5f` countdown and `±2px` shake without shrinking base font below `1.0` or clipping. Non-shrinking `_syncMiniFootprint` triggers only at real metric/hour-digit boundaries—never on ordinary 1s/10s ticks—while `nowIndicatorX` retains the `stripWidth * 0.35` clamp keeping `S4-31` aligned. |
| Phase 5 readiness | PASS. Clean control separation in `timeline_strip.dart` and untouched `StripController` visibility gate preserve a crisp seam for Phase 5's visibility-orchestration characterization and pure extraction (`*refactor`). |

**Next:** Mouse may close Phase 4 in `task.md` and open Phase 5 (`*refactor` visibility characterization & pure move) when ready. Live GTK presentation, compositor frame-sync, sleep/wake recovery, and unattended soak remain outside Phase 4 (Phases 10–12). `PID 237798` and all incident artifacts remain preserved; no build/deploy/commit/push performed.

rubric LOOP_IMPL: TFIRST=PASS VERIF=PASS MODUL=PASS REGRESS=PASS BUDGET=PASS

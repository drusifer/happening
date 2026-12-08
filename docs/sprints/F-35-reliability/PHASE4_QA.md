# F-35 Phase 4 QA: snapshot consumption, mini fit, calendar-only refresh & send-to-back reset

- **Reviewer / date:** Trin, 2026-12-04.
- **Verdict: PASS** for all scoped Phase 4 checks under the revised 2026-12-04 user direction. No blocking QA findings.
- **Scope:** Task 4.1 (`lib/app.dart`, `lib/features/timeline/timeline_strip.dart`, `lib/features/timeline/mini_countdown_fit.dart`, `lib/core/window/window_service.dart`, `lib/core/window/strip_controller.dart`, `lib/features/calendar/calendar_controller.dart`, matching unit/widget/integration/golden tests, and visual renders). Supersedes the obsolete 2026-12-03 pre-direction matrix preparation.
- **Method:** Independent review of the frozen final implementation, named test assertions, Smith's visual gate ([PHASE4_VISUAL_GATE.md](PHASE4_VISUAL_GATE.md)), and Neo's final verification logs (`build/f35-phase4/full-test.out`, `build/f35-phase4/lint.out`). Reused unchanged-code execution evidence; Trin ran no tests/builds or runtime/source-control actions.

## Revised Scope & User Direction Alignment (2026-12-04)

Per explicit user direction (2026-12-04), the earlier freshness status badge/details popover proposal was dropped from Phase 4 in favor of a simpler, orthogonal control split:

1. **Freshness UI & details lease removed:** Deleted `app/lib/features/timeline/calendar_freshness.dart`, `app/test/features/timeline/calendar_freshness_test.dart`, and `app/test/features/timeline/calendar_details_test.dart`, plus `StripController.intentRevision` details-lease plumbing.
2. **Calendar-only Refresh:** Full-strip and mini-strip `Icons.refresh` trigger `calendarController?.refresh()` exclusively and remain independent of native placement, hover cards, settings modal, hide/show, or countdown mute.
3. **Send-to-Back (`Icons.flip_to_back`) owns UX reset + window placement refresh:** `_toggleSendToBack()` runs `_resetToFreshCollapsedState()` (clearing hover/settings/layout and invoking `_stripController.refreshPlacement()`) before `sendToBack()` when in front, and after `restoreToFront()` when sent-to-back, with an in-flight guard (`_togglingSendToBack`). The 10s `TimelineFocusController` auto-restore timer stays unchanged without reasserting placement.
4. **Snapshot consumer & mini fit preserved:** `HappeningApp` and `TimelineStrip` consume immutable `ScheduleSnapshot` directly without the transitional nullable-list bridge (`CalendarController.lastEvents` removed), and mini countdown footprint sizing is updated cleanly for **2** controls (`[>]` Show + `[↻]` Refresh, `kMiniFixedAllocation = 102`).

## Acceptance Matrix

| Case / trace | Scenario verified | Inspected source & test evidence | Verdict |
| --- | --- | --- | --- |
| P4-1 Snapshot-only consumption & bridge removal | `HappeningApp` streams `ScheduleSnapshot` keyed only by `accountEpoch`; `TimelineStrip` derives `events` and `isLoading` (`pending && !hasKnowledge`) directly from `ScheduleSnapshot?`; transitional nullable list removed from `CalendarController`. | `app/lib/app.dart#L287-L309`, `app/lib/features/calendar/calendar_controller.dart`, `app/lib/features/timeline/timeline_strip.dart#L91-L110`; `app_integration_test.dart` (7 PASS, incl. `sign-out clears account publication before auth cleanup awaits`, `removing last known source clears events without resetting hidden strip`, `app retains last-good events across partial failure and refreshes calendars`) & calendar tests. | PASS |
| P4-2 Removal of freshness status/details UI & `intentRevision` | Confirmed zero remaining `calendar_freshness.dart` / status badge / details popover / `intentRevision` symbols in production or test trees. | `git status` & file checks (`calendar_freshness*` and `calendar_details_test.dart` deleted; `strip_controller.dart` clean); `strip_controller_test.dart` (28 PASS). | PASS |
| P4-3 Full-strip & mini calendar-only Refresh (`Icons.refresh`) | Both full-strip toolbar refresh and mini circular `IconButton(Icons.refresh)` (tooltip `'Refresh calendar'`, focus ring) call `calendarController?.refresh()` only. Pointer and keyboard (`Tab`+`Enter`) work even while placement pends or fails; open hover cards, strip hidden/shown state, and audio mute remain untouched. | `app/lib/features/timeline/timeline_strip.dart#L717-L741`, `#L1011-L1015`, `#L1342-L1346`; `timeline_strip_test.dart`: `full-strip refresh is calendar-only and keeps hover card open`, `mini-strip refresh is calendar-only via pointer and keyboard even when placement pends or fails`. | PASS |
| P4-4 Send-to-Back (`Icons.flip_to_back`) UX reset & placement refresh | Clicking Send-to-Back when in front resets collapsed UX state and calls `_stripController.refreshPlacement()` before `sendToBack()`. Clicking while sent-to-back calls `restoreToFront()` first, then resets UX and placement. Rapid double-taps are guarded by `_togglingSendToBack` and coalesced by `refreshPlacement()`. 10s `TimelineFocusController` auto-restore returns to front without reasserting placement. | `app/lib/features/timeline/timeline_strip.dart#L376-L423`, `#L1348-L1353`; `timeline_strip_test.dart`: `tapping send-to-back re-places the window once before lowering; a double tap does not overlap placement`, `send-to-back resets timeline to a fresh collapsed state before lowering`, `send-to-back while sent to back restores first then resets placement and UX`, `send-to-back 10s auto-restore returns to front without reasserting placement`. | PASS |
| P4-5 Mini footprint allocation & urgency fit (2 controls) | `kMiniFixedAllocation = 102` (`kMiniLeadingInset = 8`, 2× `34px` controls, `8px` control gap, `4px` leading clearance, `14px` trailing gap incl. `2px` shake). `miniCountdownMaxScale` caps urgency scale to available envelope, never below `1.0`. Footprint expands non-shrinkingly only on account/style/font/target hour-digit boundaries, never on ordinary 1s ticks. | `app/lib/features/timeline/mini_countdown_fit.dart#L19-L137`, `app/lib/core/window/strip_controller.dart#L151-L158`, `app/lib/features/timeline/timeline_strip.dart#L225-L292`, `#L1071-L1077`; `mini_fit_test.dart` (10 PASS across `f=11/15/22`, `textScale=1.0/1.25`, `Ahem` + `F35Real`, both modes, dark + light `0.1` opacity, `now`–`1000 h 59 min`, non-shrinking & tick isolation). | PASS |
| P4-6 Visual, full-strip layout & golden parity | `nowIndicatorX` `stripWidth * 0.35` upper clamp preserved (`S4-31` `nowIndicatorX == 280`). Smith reviewed 28 rendered PNGs in `build/f35-phase4/` + `F-31` diff candidates and issued explicit **APPROVE**. `hover_card_alignment.png` passed unmodified; only `timeline_strip_mini_widget.png` updated for `[↻]`. | [PHASE4_VISUAL_GATE.md](PHASE4_VISUAL_GATE.md); `timeline_strip_golden_test.dart` (2/2 PASS strict); `hover_card_alignment.png` SHA-256 `1cac9152fd5e97a2f6eeac09db531f97b89c4a699f65b6859807e4c0e55469c1` (unmodified); `timeline_strip_mini_widget.png` SHA-256 `9b4eb22eaefdd488f2adf7a87695a7abbfe353e360b534559b6227847a63a3be`. | PASS |
| P4-7 Full suite & static lint | Full suite and lint re-verified after all final Phase 4 edits (`git diff --check` clean; `app/test/goldens/failures/` clean). | `build/f35-phase4/full-test.out`: **686 passed / 5 existing macOS OAuth skips / 0 failed**. `build/f35-phase4/lint.out`: **PASS** (0 analyzer issues, 0 unused files, 120 files formatted / 0 changed; only 3 pre-existing complexity warnings: `AsyncGate.send` 25, `_buildMiniWidget` 26, `_buildCountdownPositioned` 25). | PASS |

## Final Execution Evidence Summary

| Check | Saved artifact / log | Result |
| --- | --- | --- |
| Focused suites (`strip_controller`, `mini_fit`, `timeline_strip`, `hide`, `app_integration`, `golden`) | `agents/neo/state.md` & `build/f35-phase4/` (`28` mini PNGs + `F-31` candidates) | 28 + 10 + 33 + 12 + 7 + 2 all PASS |
| Smith Visual & UX Gate | [PHASE4_VISUAL_GATE.md](PHASE4_VISUAL_GATE.md) | **APPROVE** (`hover_card_alignment.png` unmodified; `timeline_strip_mini_widget.png` updated) |
| Full test suite (`bobp make test`) | `build/f35-phase4/full-test.out` | **686 passed / 5 skips / 0 failed** |
| Lint (`bobp make format && bobp make lint`) | `build/f35-phase4/lint.out` | **PASS** (0 analyzer issues, 0 unused files, 120/0 formatted) |

Existing Linux skips remain solely the 5 macOS-only ASWebAuth cases in `test/features/auth/oauth_redirect_handler_test.dart` (`skip: !_isMacOS`). No new skips or check suppressions were introduced.

## Results & Handoff

**7/7 Phase 4 verification traces PASS; 0 FAIL; 0 BLOCKED.**

- **Limitations:** Widget/golden verification establishes deterministic Flutter layout, hit areas, focus/semantics, and snapshot wiring. Native GTK presentation, compositor frame-sync, sleep/wake recovery, and unattended soak remain outside Phase 4 and deferred to Phases 10–12.
- **Preservation:** PID `237798`, incident evidence, and unrelated uncommitted work were left untouched. Trin made no source edits, builds, or test runs.
- **Handoff:** `@Switch *sec review phase-4`, followed by Morpheus `*lead review phase-4` before Mouse closes Phase 4.

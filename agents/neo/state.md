# Neo Agent State — F35 11.1 complete (isolated native spike & clean revert, build-linux pass)

## Context — Phase 11 reviewed local native experiment (`*spike` F2) 2026-12-05
- Executed symmetric `66s` isolated `mutter --headless --virtual-monitor 1920x1080` Xwayland (`DISPLAY=:2`, isolated `HOME`) runs for **Arm A (`frame_sync=TRUE`)** vs **Arm B (`gdk_x11_window_set_frame_sync_enabled(gdk_win, FALSE)`)** using `bobp make build-linux` release bundles (`build/f35-phase11/arm{A,B}/`).
- Observed: Arm A `frames 61->91` (`+30`), `draws 59->89` (`+30`), `3.2% CPU`, `_NET_WORKAREA = 0, 55, 1920, 1025`; Arm B (`HappeningDiagnostics SPIKE arm=B frame_sync_enabled=FALSE`) `frames 31->62` (`+31`), `draws 31->62` (`+31`), `3.0% CPU`, `DOCK`, `_NET_WM_STRUT_PARTIAL = 0,0,55,0,0,0,0,0,0,1918,0,0`, `_NET_WORKAREA = 0, 55, 1920, 1025`.
- Verified controlled Dart-progress + native-stall rejection (`bobp make test FILE=test/core/window/window_service_observation_test.dart`: `10 PASS / 0 FAIL`, `build/f35-phase11/stall-probe.out`).
- **Cleanly reverted** temporary `my_application.cc` toggle (`git diff -- app/linux/` shows only baseline diagnostics) and rebuilt clean release bundle (`build/f35-phase11/build-linux-clean.out`, exit `0`). Preserved `build/frozen-*`, `~/.config/happening/`, and sent zero signals to `PID 237798`.
- **Finding & Gates:** [NATIVE_FINDING.md](../../docs/sprints/F-35-reliability/NATIVE_FINDING.md), [PHASE11_QA.md](../../docs/sprints/F-35-reliability/PHASE11_QA.md) (**PASS**), [PHASE11_SECURITY.md](../../docs/sprints/F-35-reliability/PHASE11_SECURITY.md) (**No blocking findings**), [PHASE11_LEAD.md](../../docs/sprints/F-35-reliability/PHASE11_LEAD.md) (**APPROVE**, `LOOP_SPIKE` all **S**).

---

# Preserved Phase 9 State — F35 9.1 complete (730 pass / 5 macOS skips / 0 fail, lint pass)

## Context — Phase 9 observation, deadlines and effect dedup (`*fix` E3) 2026-12-05
- **Preflight & Step 0 RED:** Mapped `cnativeapi` cached getters, DPR tolerance, and platform origins in `docs/sprints/F-35-reliability/PHASE9_PREFLIGHT.md`. Captured RED (`build/f35-phase9/red-window.out`: `199 PASS / 2 FAIL`). Morpheus confirmed diagnosis and boundaries in `CHAT.md`.
- **Surgical Fix (Task 9.1):**
  - Created `app/lib/core/window/window_result.dart` (`GeometryObservationSource`, `PresentationEvidenceStatus`, `NativeWindowObservation`, `WindowEffectKey`, `WindowResult`, `withinPhysicalPixelTolerance`, `buildNativeWindowObservation`, `buildPresentationEvidence`, `evaluateGeometryObservation`) and `app/test/core/window/window_service_observation_test.dart`.
  - Updated `window_adapter.dart` (`WindowObservationProbe` separated from `WindowAdapter`; `NativeWindowAdapter.observeWindow` refreshes `getCurrent()`, tags invisible/unmapped handles `adapterReported`, missing handles `missing`, exceptions `unavailable`, and legacy mocks `uncertain`).
  - Updated `window_intent.dart` (`force`, `WindowIntent.toEffectKey`), `presentation_state.dart` (`lastWindowResult`), `strip_controller.dart` (confirmed state only advances when `!hasObservationProbe || result.isApplied`, retaining retryable `desiredState`; preserved `_dispatchApply` `applyState` signature compatibility with `force: true`), and `window_service.dart` (`5s` command / `15s` execution deadlines via `_BoundedWindowAdapter`, `2s @ 50ms` observation polling, stale surface/generation fences, `lane_quarantined` raw-drain lock + `_needsFreshBaseline`, `WindowEffectKey` deduplication, `RequestSettlementException` preservation, and `setWindowMode` error rollback), plus `linux_`/`windows_`/`macos_window_service.dart` (`expectedOriginFor`).
- **Verification (post-final-edit):** `bobp make format` (`125/0`), `build/f35-phase9/post-window.out` (**208 PASS / 0 FAIL**), `timeline_strip_hide_test.dart` (**20 PASS / 0 FAIL**), `full-test.out` (**730 PASS / 5 skips / 0 FAIL**), `lint.out` (**PASS** exit `0`, 0 analyzer errors, 0 unused files, `125/0` formatted, 0 new metrics warnings in Phase 9 files), `git diff --check -- app/lib/ app/test/` clean.
- **Gates:** [PHASE9_QA.md](../../docs/sprints/F-35-reliability/PHASE9_QA.md) (**PASS**), [PHASE9_SECURITY.md](../../docs/sprints/F-35-reliability/PHASE9_SECURITY.md) (**No blocking findings**), [PHASE9_LEAD.md](../../docs/sprints/F-35-reliability/PHASE9_LEAD.md) (**APPROVE** `LOOP_FIX: REPRO=S DIAG=S SURG=S NOSIDE=S GUARD=S`).

---

# Preserved Phase 8 State — F35 8.1 complete (720 pass / 5 macOS skips / 0 fail, lint pass)

## Context — Phase 8 sole native mutation lane (`*fix` E2) 2026-12-05
- **Step 0 (RED reproduction):** Added Phase 8 failing tests in `test/core/window/{window_service_test.dart,window_service_workarea_measure_test.dart,window_service_reassert_test.dart,windows_window_service_test.dart}` and `test/features/timeline/timeline_focus_controller_test.dart`; captured RED (`build/f35-phase8/red-window.out`: `192 PASS / 6 FAIL`; `red-focus.out`: `9 PASS / 1 FAIL`). Confirmed diagnosis with Morpheus in `CHAT.md`.
- **Step 1 (Surgical Fix — Task 8.1):**
  - Created `app/lib/core/window/window_intent.dart` (`@immutable WindowIntent`).
  - Updated `app/lib/core/window/window_service.dart`: lazy zone-aware `_laneTail` (`_laneZoneKey`), `runInLane`, `executeNativeStep`, exclusive `initialize`, `applyStateInLane`, `reapplyState`/`reapplyStateInLane`, `reassertInLane`, `reapplyCurrentState` without `reapplyHandler`, coalesced `_enqueuePlacementBatch`/`_drainPlacementBatch`, and `isDisposed` fences.
  - Updated `windows_window_service.dart` (`applyStateInLane`, `presentInitialFrameInLane`, single-turn `runInLane` `showStrip`, in-lane `reassertInLane()`), `linux_window_service.dart` (`isDisposed` fences), `macos_window_service.dart` (`isDisposed` checks), `strip_controller.dart` (removed `reapplyHandler`), and `timeline_focus_controller.dart` (`_disposed` + `_zOrderGen` fences).
- **Verification (post-final-edit):** `build/f35-phase8/post-window.out` (**198 PASS**), `post-focus.out` (**10 PASS**), `full-test.out` (**720 PASS / 5 skips / 0 FAIL**), `lint.out` (**PASS**, 0 analyzer issues, 0 unused files, `123/0` formatted, nonfatal `WindowService._onDisplayChangedInner` complexity 21 note). Starting Phase 9 (`9.1` E3 `*fix`).

---

# Preserved Phase 6 State — F35 6.1 complete (712 pass / 5 macOS skips / 0 fail, lint pass)
- **Task 5.1 (Characterization):** Added 8 characterization tests without altering preexisting assertions:
  - `app/test/features/timeline/timeline_strip_hide_test.dart` (+4): exact `restoreToFront` → `apply:collapsedShown` → `300ms` reverse fade (mini visible, `hideStrip` waits past `299ms`, runs after completion) → `hideStrip`/`apply:hidden`; `showStrip`/`apply:collapsedShown` → `300ms` forward fade (mini stays painted past `299ms`, `sendToBack` waits) → full strip + `sendToBack` last; failed `show` retains `_preHideSentToBack` until retry; hover & `AppLifecycleState.inactive`/`paused` while hidden do not inflate mini strip; tapping mini `CountdownDisplay` mutes target meeting (`stopCalls == 1`, `lastEnabled == false`), calls `show`, and keeps mute active on full strip.
  - `app/test/core/window/strip_controller_test.dart` (+1): default `hoverCollapseDelay == 250ms` (holds at `249ms`, collapses at `250ms`).
  - `app/test/features/timeline/timeline_strip_test.dart` (+1): hover while `isSentToBack` does not expand and resumes after `restoreToFront`.
  - `app/test/features/timeline/timeline_focus_controller_test.dart` (+1): default `restoreTimeout == 10s` and `dispose()` cancels pending auto-restore.
  - `app/test/core/audio/countdown_audio_service_test.dart` (+1): `updateRemainingSeconds(..., enabled: false)` stops active playback.
  - Captured pre-move full green baseline: `build/f35-phase5/pre-test.out` (**694 pass / 5 skips / 0 fail**), `build/f35-phase5/pre-lint.out` (**PASS**, 0 analyzer issues, 0 unused files, 120/0 formatted, 3 pre-existing complexity warnings).
- **Task 5.2 (Pure move, zero behavioral change):**
  - Created `app/lib/core/window/strip_visibility_port.dart` (`StripVisibilityPort` immutable callback value object in `core/window/`, zero `features/` imports).
  - Updated `app/lib/core/window/strip_controller.dart`: added optional `StripVisibilityPort? visibilityPort`, `isMiniRendered` getter, `_preHideSentToBack`, `_canContinueVisibility`, `_setMiniRendered`, `hideStrip()`, and `showStrip()`; retained all existing gate/native APIs unchanged.
  - Updated `app/lib/features/timeline/timeline_strip.dart`: wired `StripVisibilityPort` in `initState`, removed `_isHidden`, `_preHideSentToBack`, `_hideStrip()`, and `_showStrip()`, kept `_prepareHideCollapse()` / `_prepareShowContent()` and mechanical `_hideAnim` (`300ms`), updated `_buildLayout` to `_stripController.isMiniRendered || _hideAnim.value < 1.0`, and routed all 4 hide/show taps through `_stripController.hideStrip()` / `_stripController.showStrip()`.
  - Appended 3 unit tests (`hideStrip / showStrip orchestration via StripVisibilityPort`) to `app/test/core/window/strip_controller_test.dart` without touching any existing/5.1 assertions.
  - Strictly preserved Two-Hats invariant: NO Phase 6 generation-fencing, 1s animation timeout, or cancellation fixes included.
- **Post-move Verification:**
  - Focused: `strip_controller_test.dart` (32 pass), `timeline_strip_hide_test.dart` (16 pass), `timeline_strip_test.dart` (34 pass), `timeline_focus_controller_test.dart` (8 pass), `countdown_audio_service_test.dart` (13 pass).
  - Full suite: **697 passed / 5 existing macOS OAuth skips / 0 failed** (`build/f35-phase5/post-test.out`).
  - Lint: **PASS** (`build/f35-phase5/post-lint.out`) — 0 analyzer issues, 0 unused files, 121 files formatted (0 changed), only the same 3 pre-existing complexity warnings (`AsyncGate.send` 25, `_buildMiniWidget` 26, `_buildCountdownPositioned` 25).
  - `git diff --check` clean; PID `237798`, incident evidence, and others' uncommitted work preserved; no deploy/install/commit/push.

## Current Task
- Phase 5 Tasks 5.1 & 5.2 complete (100%); frozen awaiting Trin → Switch → Morpheus Phase 5 gates.

## Next Steps
1. `@Trin *qa verify phase-5` parity review, followed by Switch (`*sec review phase-5`) and Morpheus (`*lead review phase-5`).
2. Phase 6 remains closed until Mouse opens it after Phase 5 approval.
3. Preserve PID `237798` and local-first policy; no deploy/install/commit/push.

---

# Preserved Phase 4 State — F35 4.1 complete (686 pass / 5 macOS skips / 0 fail, lint pass)

## Context — Phase4 revised implementation 2026-12-04
- Implemented explicit user direction from 2026-12-04:
  1. Removed calendar freshness status/details UI (`calendar_freshness.dart`, `calendar_freshness_test.dart`, `calendar_details_test.dart`) and controller `intentRevision` details-lease plumbing in `strip_controller.dart` and `strip_controller_test.dart`.
  2. Made both full-strip and mini-strip `Icons.refresh` controls strictly calendar-only (`calendarController?.refresh()`), independent of native placement, hover/settings state, collapse/show, or countdown mute.
  3. Moved UX reset (`_resetToFreshCollapsedState()` -> clears hover/settings/layout and calls `_stripController.refreshPlacement()`) behind every `Icons.flip_to_back` (Send-to-Back) click in `_toggleSendToBack()`: before `sendToBack()` when in front, and after `restoreToFront()` when sent-to-back, with an in-flight toggle guard (`_togglingSendToBack`); 10s `TimelineFocusController` auto-restore timer left unchanged without reassert.
  4. Preserved Phase 4 `ScheduleSnapshot` consumption (`app.dart`, `timeline_strip.dart`), transitional nullable-list removal in `calendar_controller.dart`, and mini countdown fit (`mini_countdown_fit.dart`, `WindowService.setMiniFootprint`/`getMiniWidth`, `StripController.updateMiniFootprint`) adjusted for 2 mini controls (`kMiniFixedAllocation = 102`, `kMiniControlGap = 8`, `kMiniControlExtent = 34`, `kMiniCountdownLeadingGap = 4`, `kMiniCountdownTrailingGap = 14`).
  5. Restored `nowIndicatorX` upper clamp `stripWidth * 0.35` in `_buildLayout`, keeping `nowIndicatorX == 280` in `S4-31` (`hover_card_alignment.png` passes unmodified).
- Verification:
  - Focused: `strip_controller_test.dart` (28 pass), `mini_fit_test.dart --dart-define=F35_IMAGES=true` (10 pass across f11/15/22, textScale 1.0/1.25, Ahem+F35Real, both modes), `timeline_strip_test.dart` (33 pass), `timeline_strip_hide_test.dart` (12 pass), `app_integration_test.dart` (7 pass), `timeline_strip_golden_test.dart` (2 pass after Smith visual gate updated ONLY `timeline_strip_mini_widget.png`).
  - Full suite: **686 passed / 5 existing macOS OAuth skips / 0 failed** (`build/f35-phase4/full-test.out`).
  - Lint: **PASS** (`build/f35-phase4/lint.out`) — 0 analyzer issues, 0 unused files, 120 files formatted (0 changed); 3 nonfatal complexity warnings (`AsyncGate.send` 25, `_buildMiniWidget` 26, `_buildCountdownPositioned` 25).
  - Rendered mini PNGs in `build/f35-phase4/` (`28` images) and golden candidates archived in `build/f35-phase4/golden-candidates/`. `app/test/goldens/failures/` clean; `git diff --check` clean.
  - Preserved PID237798, incident diagnostics, and all others' uncommitted work; no deploy/install/commit/push.

---

# Preserved F35-03 calendar repair ready for QA

## Context — Phase3 preparation 2026-12-03
- Root assigned calendar snapshot/bounded fetch ownership. Read protocol, SWE/fix/make/test-runner, SDLC/task Phase3, accepted architecture/stories and docs/DOMAIN.md; trust completed explorer preflight. Preserve PID237798, diagnostics and all others' work. No runtime/restart/deploy/git/scans/subagents.
- Controller currently serializes requests, catches failure as empty, and lacks scope/disposal guards. Preserve primary+selected source ordering, first bare-ID dedup, event translation/timezones/tasks/audio. Service range must remain local midnight converted UTC plus48 elapsed hours; capture requested coverage once and pass explicitly. No pagination/completeness guarantee.
- Root approved minimal app.dart account-isolation FIX now: shared app-lifetime raw budget across retired controllers; opaque accountEpoch; retire publication and clear visible account data before awaiting signOut; mounted/epoch guards around late auth/start. No auth protocol/client ownership changes. Phase4 owns snapshot consumer/freshness UI; fake signature migrations allowed.

## Current Task — Phase3
- Implementation/self-validation complete (100%); independent gates pending. Root START followed persisted Phase2 approval. Behavioral RED14PASS/2expectedFAIL proved serial source blocking and failure-erases-knowledge. Saved build/f35-calendar-red.out.
- Added immutable schedule/source snapshots with per-source last-good/coverage/success/attempt/pending/outcome facts, atomic ordered revision and original first bare-ID dedup. Explicit optional service coverage preserves local-midnight→UTC+48elapsedhours query/translation; provider pagination/completeness remain unproven.
- Concurrent logical attempts expire15s; raw2/source+8app-session cap persists across retired owners, key opaqueaccountEpoch+source, releases ONLY rawfuture completion/error; immediate raw error handlers and no controller transport close. Rotated admission (>8 fixtures); generation/attempt/disposal/account fences; settings synchronous removal.
- Minimal app account-isolation FIX shares appbudget and opaqueepoch; retires/clears account BEFOREawaitsignOut; lateauth mounted/epochguards. Approved nullable transitional List stream preserves nullunknown vs acceptedempty and clears removed-lastknownsource while SAME TimelineStrip State stayshidden. Builder key accountEpochONLY; fullsnapshot/freshness/details/retryUI remains4. Unknowncurrently loading, retainedstale lacks UIstatus: AC4 not complete.
- Final review found delayedtimer/rawmicrotask expiry race; approved narrow correction RED confirmed successvsdeadline (build/f35-calendar-elapsed-red.out). Injectable elapsed/defaultStopwatch+per-attempt deadline now checked BEFORE success/failure publication; final test injects16s without wallwait.
- Final focused calendar89PASS; appintegration6PASS; full667PASS/5existingmacOSOAuthskips/0FAIL; lintPASS analysis0issues/nounusedfiles/format116files0changes. Existing AsyncGate.send+twoTimelineStrip metricwarnings only, none newcalendar. Lint first3styleinfos fixed via guardbraces/importorder only; full behavior evidence unchanged. Logs build/f35-calendar-{green,app-green,tests,lint}.out. CALENDAR_SNAPSHOT_REPAIR.md records contracts/evidence/limits. Code frozen, no planned source changes.

## Next Steps — Phase3
1. Root conducts ordered Trin→Switch→Morpheus Phase3 gates using CALENDAR_SNAPSHOT_REPAIR.md and saved logs/source/tests. Exclusive make lane released after selfvalidation handoff. Do not repeat unchanged tests without material gap.
2. Phase4 owns full snapshot consumer/status/details/retryUI and Smith visual gate. Preserve nullable interim meaning; do not key view by selection/coverage generation or reset visibility/mute/focus on source changes.
3. Preserve all others' work, PID237798, native diagnostics and existing lint warnings. No runtime/restart/install/deploy/git/scans/subagents. No completeness/indefinitehungtransport/nativepresentation/unattendedreliability claim. Source code frozen after monotonic delta; lint-only braces/importordering afterward.

---

# Preserved F35-02 request settlement

## F35-02 current checkpoint — 2026-12-03

### Context
- Phase1 baseline passed Trin/Switch/Morpheus (PHASE1_LEAD.md). Approved refs match Smith hashes; full624PASS/5macOSskips/lintPASS. BASELINE_REPAIR.md and build/f35-baseline-{focused,tests,lint}.out preserve evidence. Original reference provenance unproven; keep both goldens and semantic preconditions.
- Phase2 authorized by conductor; Mouse owns task.md. Own async_gate.dart, new request_result.dart, StripController, minimal result-aware widget/service callback plumbing and matching tests. Preserve pre-existing diagnostics in strip_controller/window_service/main/native runner and all others' work. Live PID237798 untouched.
- Morpheus approved narrow placement error propagation: first error/stack latched per existing lane, existing commands/order/compensation retained, shared batch error survives later coalesced success, background display/metrics failures consumed/logged. No executor/routing/observations refactor.
- SDK Flutter3.50.1/Dart3.14.0; engine4d35714800b9266b6693a58e1225ecd7e9e45ed7. Native incident evidence/history remains below; no restart/build/install/deploy/git operation.

### Current Task
- Implementation/self-validation complete (100%); independent Phase2 gates pending. Tests-first RED confirmed eager failure cache, premature active completion, dangling queued disposal and stale controller publication. Logs build/f35-gate-red.out and build/f35-strip-red.out.
- Implemented typed completed/superseded/failed/disposed results; handler/deadline/unavailable categories; per-run context fence; successful-current-only cache, failure retry, active/pending joins, fresh A->B->A contexts and forced subsequent apply.
- 20s monotonic deadline counts queue/hover grace time; timeout/disposal invalidate publication. Raw work is not canceled: quarantine prevents overlap until drain; explicit retry then works. Shared private refresh gate bounds only refresh workflow and is force-run; both gates disposed together. Widget continuations inspect results; typed fire-and-forget requests use shared reporting.
- Final window173PASS, hide12PASS, focus7PASS; full648PASS/5existingmacOSOAuthskips/0FAIL; lintPASS analysis0issues/no unusedfiles/format114files0changes. New nonfatal AsyncGate.send complexity25 warning plus two existing strip metrics warnings; no disabled checks. First lint doc-comment HTML fixed; six owned Dart files formatted. Logs build/f35-{window,hide,focus}-green.out and build/f35-request-{tests,lint}.out. REQUEST_SETTLEMENT_REPAIR.md records contracts/evidence/limits. Whitespace clean; no remaining source change planned.

### Next Steps
1. @Trin *qa verify Phase2 against REQUEST_SETTLEMENT_REPAIR.md, changed source/tests and saved expected-red/final-green logs. Do not repeat unchanged tests without a material gap. Include the new nonfatal send-complexity warning in review.
2. Switch/Morpheus ordered gates follow; root conductor coordinates. Exclusive make ownership released after handoff. Phase3 not authorized here.
3. Preserve all other work and PID237798. Timeout does not stop legacy native method bodies or prove native geometry/pixels; global native ownership remains Phase8. No commit/push/install/deploy. No test-q target; test FILE is SDLC equivalent.

---

# Preserved prior engineering and diagnostic context

## Context
- **Task**: Refactor `happening` off `package:window_manager/legacy.dart` and `package:screen_retriever/legacy.dart` onto modern native APIs (`0.7.0` / `0.4.0`), fix Linux startup visibility, and eliminate floating shadow artifacts.
- **Key Completed Changes**:
  1. **Phase 1 (`screen_retriever` -> `DisplayManager`)**:
     - Updated [screen_retriever_adapter.dart](file:///var/home/drusifer/Projects/happening/app/lib/core/display/screen_retriever_adapter.dart) to wrap `DisplayManager.instance` with safe `dispose()` in `finally` blocks.
     - Removed redundant `ScreenRetriever` parameters across all window services and tests.
  2. **Phase 2 (`window_manager` -> `WindowAdapter` / `NativeWindowAdapter`)**:
     - Created [window_adapter.dart](file:///var/home/drusifer/Projects/happening/app/lib/core/window/window_adapter.dart) defining Flutter-typed contracts over `WindowManager.instance.getCurrent()!`.
     - Preserved exact Linux GTK setup order (`titleBarStyle = hidden` before `setSize`, `setFrameless(true)`, `bounds` in `setPosition`).
     - Kept startup initialization clean and synchronous with Flutter's widget lifecycle.
  3. **Phase 3 (Linux Dynamic Window Shadow)**:
     - Added `setHasShadow(bool)` to `WindowAdapter` and `NativeWindowAdapter`.
     - In [window_service.dart](file:///var/home/drusifer/Projects/happening/app/lib/core/window/window_service.dart), added `updateShadow(state)` inside `applyState`:
       - `collapsedShown`: `hasShadow = true` (displays subtle bottom border shadow under the 45px dock bar).
       - `expandedShown`: `hasShadow = false` (removes the floating 280px rectangular window shadow across underlying windows).
       - `hidden`: `hasShadow = false`.
  4. **Codebase Cleanup**:
     - Removed temporary C++ diagnostic logging from `my_application.cc` and `linux_dock_window_manager_plugin.cc`.
     - Retained debug file logging in `main.dart` for development builds.

## Verification Status
- `bobp make analyze`: 0 issues found.
- `bobp make test FILE=test/core/window`: 97/97 passed.
- `bobp make test FILE=test/core/display`: 49/49 passed.
- `bobp make test FILE=test/app_test.dart`: 7/7 passed.
- `bobp make build-linux`: release bundle built successfully.
- UAT verified by user: window displays properly, reservations hold, and shadow behaves cleanly.

## Ready For
- Commit and push changes on `main`.

## Current Task (2026-12-02): F-34 display-change fix — IMPLEMENTED (tasks 1-8), awaiting live verify + Trin
Spec: docs/sprints/F-34-display-change/DISPLAY_CHANGE_FIX_ARCH_2026-12-02.md (DEC-012). Not committed.

### What changed (all Dart, nothing under app/linux)
- display_info.dart: `position`, `monitorOrigin`, `isSameMonitorAs`, 'Unknown' generic, connector regex (HDMI-A-1, XWAYLAND0, Meta-0), labelFor sorts by monitorOrigin.
- screen_retriever_adapter.dart: fills `position`.
- display_service.dart: change detection by `isSameMonitorAs` (fresh values always stored, notify only on identity/fallback change); `requestRefresh()`; `onChoiceHealed`; `FingerprintChoiceResolver` self-heals (geometry/strong/exact-v1, never weak).
- persisted_display_choice.dart: fingerprint v2 (`version`, clean monitorOrigin), tiers exact/strong/geometry/weak, ambiguity -> no match, name normalisation ('' = null = 'Unknown').
- window_service.dart: identity-based activeChanged; queued pending-flag `_onDisplayChanged`; `displayOriginFor` hook; `refreshDisplaysOnMetrics` + 5 s poll (`displayPollInterval`, off under FLUTTER_TEST); didChangeMetrics -> requestRefresh.
- resize_strategy/window_resize_strategy.dart: `moveToDisplay(display, {origin})`.
- linux_window_service.dart: `_StrutMemo` base-top range rule, `displayOriginFor` override, `refreshDisplaysOnMetrics=true`, `onDisplayChangedExtra` only waits (`positionSettleTimeout` 400 ms / `positionPollInterval` 25 ms; zero under FLUTTER_TEST), no dock there.
- main.dart: `onChoiceHealed` -> settingsSvc.update + log.
- Tests: NEW app/test/core/window/window_service_display_loop_test.dart (18); added to display_info_test, display_service_test, persisted_display_choice_test; repro test now uses LinuxWindowService (green).

### LATEST (2026-12-02): refresh button re-places the window on all platforms — DONE, verified after resume
- StripController.refreshPlacement(): forced collapse through the gate -> WindowService.reassertAppBar; concurrent clicks share one run.
- WindowService: one placement lane (`_runPlacementLane`) for display changes + reassert; reassert = releaseReservation -> DisplayService.refreshNow -> preparePlacement -> move -> settle -> reapply. `reRegisterReservation` replaced by `releaseReservation`.
- Windows: only overrides releaseReservation (ABM_REMOVE); present now pins to the reserved top (`_reservedTop`) instead of y=0.
- timeline_strip.dart wired; docs/ARCH.md (Display/DPI, Always-Visible Controls) and DEC-004 note updated.
- Tests: window_service_reassert_test.dart (macOS, 4), windows refresh group (7), strip_controller (4), workarea double refresh (1), widget double tap (1). Mutation check: removing the Windows present turns tests red.
- Verified: analyze 0, `lint` (incl. metrics) PASS, format 0 changed, window 146, display 88, settings 29, timeline 218, app 7, build-linux PASS.
- NOT verified: real Windows / macOS. Notes: hover during a re-placement still goes through the gate (not blocked by the lane); Win32 reserveTopBand always uses rcLeft=0 (pre-existing, check secondary-monitor choice).

### UAT round 2 fix (2026-12-02, ~10:40 log) — DONE, needs live re-test
- Bug: a single mid-reconfiguration work-area read became the permanent clean top (unplug: (0,0) -> strut 115; replug: 192px-wide (1728,58) -> strut 231).
- Fix: `preparePlacement` hook (WindowService; base = identity). Linux: undock -> read every 500 ms via `DisplayService.refreshNow` -> 2 equal trustworthy reads (timeout 3 s) -> `_accept` (memo + corrected DisplayInfo) -> move -> settle -> dock. Implausible (width < half monitor, top outside upper quarter) ignored; suspect (own strut echo, bare primary) accepted only at timeout; stuck echo falls back to remembered top. Superseded -> `_needsPlacement` + queued rerun. `_measuring` blocks docking. reassertAppBar shares the lane and re-measures (reverses earlier memo deviation). `reRegisterReservation` only undocks (never dock while hidden).
- No one-shot re-verification (would release the strut again and reflow maximized windows).
- Native task 9 done: set_strut x_end inset by `scale` (arithmetic was already correct; hedge for compositor rounding). build-linux PASSED.
- New tests: app/test/core/window/window_service_workarea_measure_test.dart (12).
- Final: analyze 0, lint-style 0, lint-format 0 changed; window 130, display 88, settings 29, timeline 217, app 7.
- Open limits: startup (initialize) still trusts its first read; a bare-primary transient lasting > 3 s would still be accepted; reassertAppBar has NO UI caller, hide/show does not re-measure (restart or replug repairs).

### Review follow-up (2026-12-02, arch section 10 / DEC-012 items 7-10) — DONE
- Geometry candidates only when BOTH names unstable (`isUsableOsName` now public); with a weak candidate present, geometry only if position-corroborated and unique.
- `samePosition` public (uses `currentVersion`); geometry heals only when corroborated (uncorroborated still places the strip).
- `onDisplayChangedExtra({required bool moved})`: Linux settle wait only after a real move.
- `bobp make format` run. Resolves the "geometry tier concern" below for real model names; two connector-named same-size monitors still place on the survivor but never overwrite the choice.
- app/pubspec.lock deliberately NOT reverted (user decision, overrides arch 10 item 4).
- 2 golden failures (test/goldens/timeline_strip_golden_test.dart) pre-existing on clean HEAD (per Trin/Morpheus), left.
- Final: analyze 0, lint-style 0, lint-format 0 changed; core/window 118, core/display 88, core/settings 29, features/timeline 217, app_test 7 — all pass.

### Results before follow-up (2026-12-02)
analyze: 0 issues. test/core/window 116/116, test/core/display 80/80, test/core/settings 29/29, timeline display_fallback_indicator 8/8, settings_panel 25/25, app_test 7/7.

### Deviations / notes
- reassertAppBar does NOT clear the base-top memo (arch risk note said it should): clearing it while DisplayService holds a strut-polluted work area would re-introduce the creep. Foreign-panel height change while docked is picked up only on restart.
- Existing tests whose fixtures assumed name-only matching were re-fixtured (same-size different-name now matches by geometry by design).
- Geometry tier concern for Trin/Morpheus: two distinct same-size monitors (e.g. Dell + ASUS both 1920x1080); choosing Dell then unplugging it makes the strip jump to ASUS (unique same-size) and heal the fingerprint, instead of falling back to primary. Per arch table; flagged as accepted twin risk (9).
- Task 9 (native x-range inset) SKIPPED: not testable headless; pending live evidence (x still 1729 after loop fix).

### Cold-start next steps
1. User: `make run-linux`; re-pick display repeatedly (strip y stays put, strut stays), change scale/replug monitor (resize within ~1-5 s), restart and check fallback icon + settings.json chosenDisplay healed to "version": 2.
2. If live log shows DP-3 workArea x=1729: do task 9 (set_strut x_end inset) in app/linux/runner/linux_dock_window_manager_plugin.cc.
3. Live UAT by user (Trin PASS-WITH-NOTES and Morpheus APPROVE-WITH-CHANGES done; follow-up applied). Commit only on request.

## (Prior) Display-change diagnosis (2026-12-02)
- Symptoms: strip does not resize on screen change + fallback ("display unavailable") icon.
- Root causes (details: agents/neo/display_change_diagnosis_2026-12-02.md):
  1. screen_retriever 0.4.x/nativeapi Linux DisplayManager never emits events (TODO in display_manager_linux.cpp) -> DisplayService stale after init -> WindowService "no change, skipping".
  2. Persisted chosenDisplay.osName="DP-1" but OS now reports "DP-3" (connector rename) -> matchIn name-first -> permanent fallback.
  3. Secondary: _displayChangeInProgress drops overlapping events; strut set before window move (stale monitor x-range).
- Repro test (FAILS as expected): app/test/core/window/window_service_display_change_repro_test.dart
- No code changes under app/lib or app/linux.

## Next Steps
1. Read the latest completion checkpoint below. Linux UAT already passed per user.
2. Present removal candidates; delete only after user chooses (prior promise). Commit only on request; leave app/pubspec.lock and unrelated agent migration intact.
3. Real Windows/macOS refresh hardware verification remains outstanding.

## Completion checkpoint — 2026-12-02, resumed after provider limit

### Context
- User asked to add missing tests and inspect possible removals, then asked to continue.
- Interrupted work had already added eight runtime test cases: three measurement safeguards, three Linux failure cases, and two Windows failure cases. It also added WindowService recovery. The Linux agreement check was left temporarily mutated (`MUTANT-R2a`); restored origin AND size equality.
- `WindowService._restoreAfterFailedPlacement` reapplies current state once, skips after disposal, catches/logs recovery failures, and clears pending-placement bookkeeping. No retry loop. Linux resets `_measuring` in finally before recovery; hidden state remains unreserved. DEC-012 item 16 documents recovery.
- Removal audit: `agents/neo/test_removal_audit_2026-12-02.md`. Nine redundant tests recommended, tenth optional no-op; no deletions made. Keep unique goldens and macOS skips. No commits made. Existing unrelated agent migration and lockfile preserved.

### Current Task
- Status: Completed (100%) for test additions, error recovery and removal audit.
- `bobp make test FILE=test/core/window/window_service_workarea_measure_test.dart`: 19 passed.
- Mutation evidence: weakened agreement left by interruption fails the new differing-reads test (255 vs 185). Removing dispose and monitor-supersede guards together fails their respective new cases. Removing reservation recovery fails Linux change/refresh and Windows shown-refresh cases; hidden cases still pass. That last filtered command also supplied an accidental extra `failure` path due to shell quoting; its three assertion failures were individually visible. All mutations restored; no mutation markers remain.
- `bobp make test`: 631 passed, 5 macOS skips, 2 known golden failures only. Full log saved at `build/f34-tests.out`.
- `bobp make lint`: analysis and metrics passed; format reported two test files. `bobp make format` changed only those two. Final `bobp make lint-format` passed (113 files, zero changes).
- `git diff --check -- app/lib app/test docs`: clean after removing trailing blank line in DECISIONS.md.
- No production changes after the full test run; only formatter output and documentation.

### Next Steps
1. Delivery complete: user approved all ten removals plus commit and push. Removed app/test/app_test.dart (seven cases), the standalone untracked display repro (one), and two duplicate strip-controller tests. Retained suites cover their behavior; docs/sprints/F-34-display-change/TEST_CLEANUP.md records the mapping.
2. Final verification after cleanup: 621 passed, five macOS skips, two pre-existing golden failures; format check passes, staged diff clean, gitleaks commit hook passes. Prior analysis/metrics pass applies to unchanged production code. Full test log: build/f34-tests.out.
3. Committed as 45f6b5a on fix/linux-display-change and pushed to origin with upstream tracking. Commit contains only app source/native/tests and F-34 docs. app/pubspec.lock and unrelated agents reorganization remain uncommitted. No PR created or merge performed.
4. Remaining optional follow-ups: repair golden baselines, real Windows/macOS hardware checks, secondary-monitor Windows AppBar issue. Do not repeat checks without new changes.

## Version follow-up — 2026-12-02
- User requested 1.6.1 after commit/push. Ran `bobp make set-version VERSION=1.6.1`; updated version source, Dart app metadata, pubspec version and MSIX 1.6.1.0. Added Flatpak release 1.6.1 dated 2026-12-02, preserving prior release history.
- Verified all version references, XML parsing and diff whitespace. Gitleaks hook passed. Commit c94b28a on fix/linux-display-change; pushed to origin. No release tag or published package created. Existing lockfile and agent migration remain untouched.

## Main delivery — 2026-12-02
- User requested merging to main, then explicitly authorized committing the remaining Bob Protocol migration and dependency lockfile too. Commit migration separately from lockfile; fast-forward main to the complete delivery and push origin/main.
- Lockfile updates window_manager 0.7.0→0.7.1, screen_retriever 0.4.0→0.4.1, nativeapi/cnativeapi/nativeapi_flutter 0.6.1→0.6.2, jni 1.1.2→1.2.1 and jni_flutter 1.0.4+1→1.1.0. This exact working lockfile was used in the completed test/build checks; no new test run needed for committing it.
- Migration replaces .agents symlink with canonical skill directories, moves persona documents, updates harness definitions, templates and CLI integration. Preserve all user changes. Final delivery status is in git history/remote refs; no PR or release tag requested.

## Active diagnosis — frozen strip (2026-12-02, after main delivery)

### Context
- User reports timeline frozen AND no clicks work. Treat as whole visible window, not just clock. Main is pushed at 850fcad; working production code unchanged.
- Original debug app PID 107163 still logged display polls every 5s and TimelinePainter paint every 10s while user saw frozen window. X11 window 0xa00003 belonged to it; outer geometry 8208x642 at (3192,-194), input region (264,264,7680,114), corresponding to 3840x57 content at DPR2 plus native shadow gutter. Geometry anomaly is diagnostic evidence, NOT a confirmed cause.
- Saved original app log to build/frozen-strip-2026-12-02.log, terminated only that process, and restarted via bobp make run-linux. New PID112246 reported OpenGL frame timeouts (expected7680x114, have0x0) at startup; Dart proceeded with data and paint ticks. Captured full console to build/frozen-strip-impeller.out.
- Tested Impeller hypothesis without source changes: /tmp/happening-flutter-skia.sh wraps flutter run with --no-enable-impeller (passes other subcommands through). Restarted via bobp make run-linux 'FLUTTER=bash /tmp/happening-flutter-skia.sh'. App PID112815, exec session50636. Same startup OpenGL warning, so Impeller alone is not established as cause. Console snapshot build/frozen-strip-skia.out. Keep the running app for user check.
- VM service inspection (read-only getObject, no application mutations) found lifecycle resumed, frames enabled, scheduler idle, firstFrameSent=true and debug frame count110. Source evaluation unavailable because no compilation service. VM service URL is in current build/build.out if further diagnostics needed; do not copy its auth token into user messages.

### Current Task
- Status: diagnosis in progress, 30%; no production edits or regression tests yet. Clock and shouldRepaint code appear consistent; cannot claim bug fixed or cause confirmed.
- Async questions pending: trigger preceding freeze; after restart do buttons and time work? User feedback required for visible behavior.
- Fix skill was read: before production changes, provide reproduced diagnosis and proposed fix for confirmation unless user authorizes proceeding. Avoid speculative patches based solely on startup warnings.
- Credential scans are automatic pre-commit Gitleaks per explicit user preference; do not run extra manual credential searches.

### Next Steps
1. User answered: original freeze occurred while idle; after diagnostic restart both buttons and timeline work. Recovery confirmed, root cause remains unconfirmed. Current app was launched with --no-enable-impeller, so restart versus backend effect has not been isolated. Leave this working instance running; do not claim permanent repair or change production defaults from this evidence alone. If it recurs, capture console plus native/Flutter state before restarting.
2. Once a repeatable cause is found, add a failing regression or native integration reproduction, explain the surgical fix, then implement within confirmed scope.
3. No new production source changes have been made; only chat/state notes differ from main. Earlier main merge and dependency/agent commits succeeded. No additional commit requested for current diagnosis.

## Flatpak handoff to Tank — 2026-12-02
- User supplied build output: Flatpak Flutter3.47.7 bundles Dart3.13.5; screen_retriever>=0.4.0 needs Dart>=3.14.0. Verified local SDK metadata: Flutter3.50.1/Dart3.14.0.
- Hand off manifest pin update and packaging validation to Tank. This packaging compatibility issue is independent of the idle freeze; working diagnostic app should remain running.

## Release diagnostics — 2026-12-03

### Context
- User reports installed system Flatpak1.6.1 frozen again, then confirms laptop slept. Screenshot shows a nighttime strip beneath Dec3 10:57AM panel clock. Do not assume10:15 means AM; host suspend actually began Dec2 22:49:16, resumed Dec3 10:55:37.
- Frozen instance2625216026, host PID193913, sandbox PID2. No restart performed. User confirmed still frozen after debugger inspection. Existing release log ~/.config/happening/debug.log only has startup INFO entries at Dec2 21:38:36; fine-level timer/paint logs are filtered out.
- Native journal confirms Impeller active in packaged app despite FLUTTER_ENGINE_SWITCH_IMPELLER=0 env; that variable must not be treated as proof of disabled renderer. No render backend change made here.
- Obtained native stack traces via SDK gdb launched on host with its library path and sysroot/proc/193913/root. Main thread waits in GLib ppoll; raster thread waits epoll; no obvious GPU lock. Namespace warning means interpret cautiously. Evidence: build/frozen-flatpak-2026-12-03-threads.txt and build/frozen-flatpak-2026-12-03-suspend.txt.

### Current Task
- User explicitly authorized adding diagnostic logging. Added AppDiagnostics observer,30s Dart heartbeat with lifecycle/frame/input counts and ages, wall-clock gap and monotonic uptime; no forced frames/native calls. Records pointer-down counts, no coordinates/text. Metrics/lifecycle logs at INFO in release.
- main.dart starts diagnostics, captures Flutter/platform exceptions while preserving previous handlers, logs error and stack payloads, and emits version/PID/build-mode startup after listener registration. Refresh and reassert start/completion are visible at INFO.
- Native my_application.cc adds independent30s GTK heartbeat to journal and native draw count/age; source removed on dispose. No proposed behavioral fix; root cause still unknown.
- docs/FREEZE_DIAGNOSTICS.md explains interpretation and collection.
- Focused20 tests pass. Full suite622 pass/5skip/2known golden failures only; log build/freeze-diagnostics-tests.out. bobp make lint passes, diff whitespace clean. No commit/push requested for these diagnostics yet.
- Diagnostic Flatpak built successfully via bobp make dist-flatpak (exit0, Dec3 11:09:41). Artifact dist/happening-1.6.1-linux-x64.flatpak; OSTree commit2297afa8b7ffca0769299c5b4e7ece474c6b161eec9274c7a02b52e71b63cd22. Packaged version1.6.1 and native diagnostics string verified. Installed frozen PID193913 remains untouched. Preserve existing pending Flatpak SDK pin change and all notes.

### Next Steps
1. SUPERSEDED by user preference: test locally before any further deployment. Stopped frozen installed instance via flatpak kill after saving evidence. Started bobp make run-linux with default renderer and new diagnostics in exec session35770 on Dec3 11:14. Do not install/rebuild/deploy further Flatpaks unless requested. No commit/push made.
2. On next recurrence collect Dart debug.log and GTK journal before restart; compare heartbeat/frame/input signals rather than claiming suspend is proven cause.
3. Do not claim fix, install automatically, or run extra credential scans. Gitleaks remains automatic in pre-commit per user instruction.

### Local testing preference
User prefers normal local use and sleep/wake testing before deployment. Similar
freeze happened in local debug app too, so sandbox-specific cause is unproven.
Keep renderer defaults initially so diagnostics can identify the failure rather
than changing both packaging and rendering at once. Preserve the working local
instance; collect heartbeats and native stacks before restarting a recurrence.

## Confirmed GTK clock freeze — Dec3 13:41–13:51

### Context
- User restarted locally in own terminal; PID237798 (debug/default renderer) froze again. No Flatpak process involved. Only one live Happening process. User prefers local tests before deployment; no package build/install/restart performed this round.
- Dart diagnostics remained live: pointer-downs processed, timers/polls continued, frame timings incremented (>8k), framesEnabled=true, lifecycle inactive/resumed normally. Hide request at13:41:45–46 completed in Dart, asked for mini214x57.5 but OS window stayed3840x57 and old strip remained visible.
- Native last draw corresponds to expand→collapse at13:31:10 (not a contemporaneous sleep). GTK native draw counter stuck5741; last monotonic draw34611304724us, GTK frame counter5740 while Dart kept producing frames.
- Used SDK gdb on host, reading MyApplication diagnostics and public GTK queries. GTK window and FlView mapped/visible, view3840x57. GDK window toplevel freeze count0 and impl update freeze count0, but GdkFrameClockIdle private freeze_count=1. Private offsets verified from loaded GDK disassembly: clock priv pointer+0x20, freeze_count+0x48; window toplevel freeze+0x100, impl pointer+0xf8 and update freeze+0xc0. These offsets are investigation only, NEVER production code.
- A diagnostic gtk_widget_queue_draw(window) did NOT recover drawing: counter remained5741. Source app code unchanged beyond earlier instrumentation.
- Then invoked GDK internal frame-clock thaw ONCE using debugger (implementation address verified by disassembly: gdk_frame_clock_end_updating+0x1b0), guarded on count==1, and queued draw. Count changed1→0, native draws later5810 and frame counter5809; no restart. This establishes the stuck GTK clock mechanism; trigger/ownership still requires isolation. Await visible recovery feedback from user.
- GTK X11 source freezes the clock while awaiting compositor FRAME_DRAWN ack; supported gdk_x11_window_set_frame_sync_enabled(window,FALSE) is a candidate dock-window workaround to evaluate, not yet applied. Docs https://docs.gtk.org/gdk3-x11/method.X11Window.set_frame_sync_enabled.html and source https://raw.githubusercontent.com/GNOME/gtk/gtk-3-24/gdk/x11/gdkwindow-x11.c. Do not claim missing ack is proven solely from freeze count; other GTK paths can freeze clocks.

### Current Task
Diagnosis advanced: confirmed native frame clock stuck, live diagnostic thaw resumed draws. No additional production edits, fixes, commits, builds or deploys. User asked whether show/hide stops painting: full painter is replaced by mini widget when _isHidden or hide animation<1; it does not intentionally stop global clock. Native resize/shadow operations are relevant boundary, but specific app-call fault not proven.
Saved evidence in build/frozen-local-2026-12-03-1341.log, build/frozen-local-clock-before.txt, build/frozen-local-clock-thaw.txt, build/frozen-local-clock-after-thaw.txt, build/frozen-local-window-freeze-counts.txt. /tmp/happening-gtk-query.gdb and /tmp/happening-thaw-clock.gdb document debugger actions. Avoid repeating private thaw without fresh evidence; current instance has been altered diagnostically and pending compositor bookkeeping may differ.

### Next Steps
1. User confirms visible recovery. Their reply targeted the earlier plain-repaint prompt but arrived after the later clock thaw; do not attribute recovery to plain repaint. Native measurements establish plain repaint left counter5741, whereas thaw changed freeze1→0 and resumed draws5810. Leave process running.
2. Isolate transition/frame-sync handling and propose a small local-only change once supported by evidence. Use documented APIs in production, never debugger offsets/internal thaw.
3. Respect user local-first preference; no further Flatpak build/install/deploy until requested. Existing diagnostics/manifest changes remain uncommitted.

## Handoff — Morpheus reliability review
User explicitly requests Morpheus review/refactoring strategy for the timeline
and rendering/window paths, given ADHD users depend on current information.
Engineering investigation is checkpointed above. No additional app change,
restart, deployment or frame-sync workaround authorized/applied this turn.
Review should distinguish confirmed native GTK clock failure from suspected
triggers and recommend a design that does not silently present stale state as
healthy. Morpheus owns review document/state; production implementation follows
after the proposed design is reviewed.

# Neo Agent State — Native Window & Display API Refactoring & Linux Shadow Fix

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

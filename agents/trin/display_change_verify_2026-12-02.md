# Trin QA verify: F-34 Linux display-change fix (2026-12-02)

Verdict: **PASS-WITH-NOTES** (no functional failures from this change; 2 follow-ups for Neo before commit).
Scope: uncommitted working tree, app/lib + app/test. Spec: docs/sprints/F-34-display-change/DISPLAY_CHANGE_FIX_ARCH_2026-12-02.md (DEC-012).
No app/lib or app/test files were modified or committed by Trin. Mutation work was done in a scratch copy only.

## 1. Gate results (independently run)
| Gate | Result |
|---|---|
| `bobp make analyze` | 0 issues |
| test/core/window | 116/116 pass |
| test/core/display | 80/80 pass |
| test/core/settings | 29/29 pass |
| test/features/timeline | 217/217 pass |
| test/app_test.dart | 7/7 pass |
| Full `bobp make test` | +584 ~5 -2: 2 FAIL, both golden pixel diffs in test/goldens/timeline_strip_golden_test.dart ("F-31: timeline strip hidden mini widget (golden)" 2.14%/534px; "S4-31: hover card follows mouse X (BUG-13 regression)" 5.21%/10421px). PRE-EXISTING: reproduced on a clean `git worktree` of HEAD 7c2a22c (same 2 fail). Not caused by F-34. |
| `bobp make lint-style` | pass |
| `bobp make lint-metrics` | pass (2 warnings, `_TimelineStripState._buildMiniWidget/_buildCountdownPositioned`, untouched file, pre-existing) |
| `bobp make lint-format` | **FAIL**: `dart format` would change 4 Neo files: lib/core/window/linux_window_service.dart, test/core/display/display_info_test.dart, test/core/display/persisted_display_choice_test.dart, test/core/window/window_service_display_change_repro_test.dart. Fix: `cd app && dart format <those>` (Neo; Trin does not edit app/). |

## 2. Test-diff review (weakened / vacuous?)
- display_service_test (4 fixtures: "no match returns null", "initialChoice constructs FingerprintChoiceResolver", "hoisted onWeakMatch triggered on weak match", "...not triggered/weak at runtime") and persisted_display_choice_test ("no display with same name -> null"): the only edits change the fixture SIZE (1920x1080 -> 1600x900, or the unrelated display to 1280x720) so the case still means "no tier can match / name-only weak". Assertions are unchanged, comments state why. Legit, not weakened: the old data would now match by the new geometry tier by design. Same-size-different-name is covered by new positive tests, so no intent is lost.
- Repro test now drives LinuxWindowService: correct, since the fix is deliberately Linux-only; a separate test pins that base WindowService never refreshes (no timer, no refresh off Linux). Asserts real width 1280 via setSize; not vacuous (M4 below fails it).
- New loop tests assert on an ordered shared log, final widths and dock heights, not just "no throw".

## 3. Mutation sanity (13 mutants, scratch copy, all KILLED)
M1 drop instead of queue -> task-4 queued test. M2 revert exact strut equality -> 2 base-top tests. M3 activeChanged back to == -> task-2 test. M4 remove metrics refresh -> 4 tests incl. repro. M5 remove poll -> poll test. M6 remove geometry tier -> 7 tests. M7 never heal -> 4 tests. M8 DisplayService uses == -> 2 tests. M9 ambiguous geometry picks first -> 15 tests. M10 extra re-dock in onDisplayChangedExtra -> order/hidden tests. M11 drop settle wait -> wait test. M12 drop origin override in moveToDisplay -> base-top move test. M13 trust v1 y -> legacy exact test. Every new loop/matching test would also fail against the old code.

## 4. Plan mapping
| Plan # | Status | Test |
|---|---|---|
| 1 own-strut work-area shift keeps choice | COVERED | display_service_test "own strut work-area shift"; loop test task 2 |
| 2 osName change documented | COVERED (behavior changed: now geometry match) | persisted_display_choice "renamed connector" |
| 3 null/empty/Unknown name | COVERED | "empty, null and 'Unknown' names equal each other (pinned)" (also #20) |
| 4 transient empty probe then restore | GAP (low) | none |
| 5 re-poll after event | N/A (poll covers) | "safety poll" test |
| 6 move < dock < setSize, docks once | COVERED | loop task 5 ordering |
| 7 overlapping event not lost | COVERED | task 4 queued (gated setPosition, last-wins width AND dock height) |
| 8 stale-then-settled converge | COVERED | task 8 stale read |
| 9 fallback to primary resizes | COVERED | task 8 "chosen display removed" (asserts isInFallback + width; does not assert primary ORIGIN) |
| 10 change while expanded | GAP (low) | none |
| 11 hidden stays undocked | COVERED | task 5 hidden |
| 12 base-top not carried to other monitor | COVERED | "memo ignored for different x" |
| 13 widget indicator iff fallback after real probe change | GAP (low; existing fallback_indicator tests use real service) | none new |
| 14/15 ScreenRetriever probe/events + NativeWindowAdapter | GAP (pre-existing; no port seam) | none; probe's new `position` mapping is untested |
| 16 legacy '' name | COVERED | "legacy empty name vs a named display resolves by geometry" |
| 17 renamed/friendly name by geometry | COVERED | geometry unique + "geometry beats weak (swap)" + service heal test |
| 18 ambiguous geometry -> fallback | COVERED | matchIn null + service "ambiguous geometry does not heal and stays in fallback" |
| 19 same-name duplicates exact beats weak | PARTIAL | "exact still beats geometry"; no duplicate same-name weak test |
| 20 nameless pinned | COVERED | |
| 21 labelFor connector forms | COVERED | HDMI-A-1, DP-1-2, XWAYLAND0, Meta-0 in display_info_test |
| 22 settings legacy chosenDisplay shapes | PARTIAL | fromJson legacy-no-version covered; settings_service wrong-type JSON not added (pre-existing partial) |
| 23 re-fingerprint after match (self-heal) | COVERED | heal once, no write loop, v1->v2, weak never heals |
Neo's skipped task 9 (native x-range inset) needs live evidence; not testable headless.

## 5. Non-Linux safety
- Windows/macOS: no timer (`displayPollInterval` only armed when `refreshDisplaysOnMetrics`, false in base), no extra refresh (test pinned), `moveToDisplay(display, {origin})` origin optional, base `displayOriginFor` = workAreaOrigin so positions are unchanged, no onDisplayChangedExtra change outside Linux.
- BEHAVIOUR CHANGE shared by all platforms (note for Morpheus): display change detection in WindowService and DisplayService is now identity-based (`isSameMonitorAs`), and overlapping events are queued (last-wins) rather than dropped. A work-area-ONLY change on Windows/macOS (taskbar/Dock resize or auto-hide, menu-bar change) no longer triggers moveToDisplay/reRegisterReservation/reapply; fresh values are still stored. Probably desirable (same feedback-loop class) but a deliberate change, not covered by a Windows/macOS-specific test. Recommend a quick manual check on a Windows/macOS build when convenient.
- `onChoiceHealed` is wired in main.dart for every platform (heals only on geometry/strong/legacy-exact, never weak).

## 6. Risks
R1 (MEDIUM, reproduced) Twin-monitor geometry guard. Scratch test (not committed): Dell U2412M 1920x1080 at x=1920 chosen, ASUS 1920x1080 at x=0. Unplug Dell -> unique same-size ASUS matches by geometry, isInFallback=false, onChoiceHealed overwrites the saved choice with ASUS. Replug Dell -> strip stays on ASUS, no fallback indicator, the user's Dell preference is permanently lost. Mitigation (recommend to Neo/Morpheus, one-liner + 2 tests): heal on the geometry tier only when the candidate's monitorOrigin is also within 2 px of the saved origin (a true rename keeps its place; a different monitor does not). When position differs, either do not match (fallback + indicator, preference preserved, Dell returns on replug) or match without healing. Tests: (a) twin: unplug then replug restores Dell and `healed` empty; (b) rename with same position still heals.
R2 (LOW) Memo staleness: `_StrutMemo` is keyed by monitor x only. A monitor switch A->B->A within one refresh window, or two vertically stacked monitors with equal x, could reuse a stale clean top. Neo also notes a foreign panel shrinking while docked is only picked up on restart.
R3 (LOW) Same-name duplicate monitors (two identical models, nameless/Unknown) still pick the first (`weak ??= d`), pre-existing and pinned.
R4 (INFO) Native task 9 (x range 1729 vs 1728) unverified.
R5 (INFO) Poll (5 s) calls the probe every tick on Linux (one DisplayManager read + dispose per display); no change notification unless identity changed, so no UI churn. Watch CPU in live run.

R6 (LOW, hygiene) `app/pubspec.lock` is modified (cnativeapi 0.6.1 -> 0.6.2 and 13 other lines), not part of the F-34 design. Likely a `pub get` side effect of `bobp make` runs (mine or Neo's); I did not touch it deliberately. Review/revert before commit (`git diff app/pubspec.lock`), since it changes the native dependency under test.

## 7. Follow-ups
1. @Neo: `dart format` the 4 files (lint-format red). Optionally add R1 guard + tests.
2. @Morpheus: decide R1 guard and ack the cross-platform identity-based detection change.
3. Live UAT by user (below). Switch review not required (no native/API change).

## 8. Live UAT checklist (user, `make run-linux`; enable Fine logging if possible)
1. Baseline: strip across top of target monitor, below the GNOME top bar; no fallback icon.
2. Re-pick the display in Settings 5+ times (same and other monitor): strip y stays put (no creep), strut stays (maximize a window; it must not overlap the strip, and the gap must not grow).
3. Change scale (100% -> 125/150%) or resolution: strip resizes to the new width within ~1-5 s without restart.
4. Unplug the chosen external monitor: strip moves to primary and resizes; fallback icon shows. Replug: strip returns to the chosen monitor, icon disappears.
5. Replug so the connector renames (DP-1 -> DP-3) or reboot: strip lands on the chosen monitor with NO fallback icon; settings.json `chosenDisplay` shows `"version": 2` and the new osName (healed once, not rewritten repeatedly).
6. Hide the strip (hide), change display/scale, show again: no strut while hidden, correct placement on show; expand the strip, then change scale: expanded geometry correct.
7. Twin check (only if you have two same-resolution monitors): choose monitor B, unplug B, replug B. Expected today: strip stays on A and preference is lost (R1). After a guard it should return to B.
8. Check x of the strip/strut on the non-primary monitor (log previously showed workArea x=1729 vs 1728): note any 1px gap/overlap; report the log line if present (task 9 trigger).
9. Idle 2-3 minutes: CPU stays flat (poll), no repeated moveToDisplay or `healed` log lines.

---

# Round 2 (review follow-up, work-area measure, refresh button)

Verdict: **PASS-WITH-NOTES**. This section supersedes the round-1 gate numbers, risk R1, follow-ups and the UAT checklist above. app/ was not modified by Trin (status + diff hash identical before and after); nothing committed. Mutants and probes ran in a scratch copy.

## Gates
| Gate | Result |
|---|---|
| analyze | 0 issues |
| `bobp make lint` (style, metrics, format) | PASS; 113 files, 0 changed; same 2 pre-existing metrics warnings in timeline_strip |
| full `bobp make test` | 623 pass, 5 skipped, 2 fail (the 2 pre-existing golden diffs only) |
| build-linux | PASS (release bundle; native strut change compiles; no test covers it) |

## Round-1 items
- R1 twin overwrite: FIXED (heal only when position-corroborated; real model names no longer geometry-match; twin unplug/replug tests).
- lint-format: FIXED. pubspec.lock: kept on user decision.

## Existing tests changed
- windows_window_service_test: `setPosition((0,100)).called(1)` -> "last position == (0,100)". Not weakened for the outcome: the old code ended at y=0 and fails it (mutant R13). It no longer pins the call count (two calls are now expected). FakeWin32Desktop gained a drift model; `_StubProbe.displays` made mutable.
- strip_controller_test, timeline_strip_test: additions only. window_service_test: unchanged, passes.
- Fake limits: `_Wm` releases the strut instantly (lag covered only by the "stuck echo" test) and applies it to the primary only; the Win32 drift model encodes our hypothesis, not observed behaviour. Windows/macOS are unverified on real hosts.

## Mutation (round 2): 18 mutants, 15 killed, 3 survived
Killed: no-measure, no bare-primary check, no plausibility check, no `_measuring` guard, no stuck-echo fallback, no own-echo check, no `_needsPlacement`, no click sharing, no forced collapse, present pins y=0, Windows release no-op, reassert without refreshNow, lane not shared, timeline back to collapse(), reassert without measure.
Survived:
- R2 (MEDIUM test gap): "two consecutive equal reads" removed -> all green. This is the core of the UAT fix. Missing test (written in scratch: passes on current code, fails on the mutant): start([_laptop]); bad = DP-3 work area (1728,58 2880x1562); replay([_dp3], transient: [bad, bad]) (first copy is eaten by the change refresh, second by the first measurement read); expect strut 185, move 1728,35.
- R10: `isDisposed` check removed -> green. No dispose-mid-wait test. (Scratch probes: dispose during delay and during read leave no dock and no move on current code.)
- R6: supersede check removed -> green (low; the lane converges either way).

## Race probes (scratch)
OK: hide during measure, hide during refresh (ends hidden, no strut), expand during refresh (ends expanded, docked), display change during refresh (lands on new display), switch to overlay during measure (no strut), all displays vanish then return, dispose mid-wait. Double tap covered by existing tests.

## Findings
- F1 (LOW-MED, reproduced) A probe exception during the measure leaves the strip shown with NO strut; later successful polls do not recover (identity unchanged, no notification). Recovers on a metrics change or another refresh. By code reading the Windows refresh path is similar: AppBar disposed, refreshNow throws, never re-registered. Suggest: on error, reapply current state.
- F2 (LOW, reproduced) A plausible, non-suspect wrong work area that survives two measurement reads (~1 s) is accepted (strut 231). Known class of limit; refresh button repairs. Startup still trusts its first read.
- F3 (LOW, by design) A panel-less primary waits the full 3 s, strut released, on every monitor change and refresh.
- F4 (LOW, code reading, pre-existing) `reapply()` sends the last settled `_state`, so it can supersede an expand that is queued or in flight; the next hover heals it. The refresh and measure paths make reapply more frequent.
- F5 (INFO) Hover during the measure briefly places the window using the old display geometry; converges. Win32 reserveTopBand uses rcLeft=0 (pre-existing): check a secondary monitor on Windows.
- Cross-platform identity-based change detection note from round 1 still applies.

## Coverage gaps
R2, R10, probe-error path (F1), native x-inset (live only), real Windows/macOS, plan items 4, 10, 13, 14/15, 22.

## Live UAT checklist (replaces section 8)
Linux (`make run-linux`, keep the fine log):
1. Baseline: strip directly under the top bar, no fallback icon, maximized window sits exactly below the strip.
2. Unplug external: within about 1-5 s the strip is on the laptop under the panel (not at y=0, no gap); maximized windows reflow once.
3. Replug: strip returns to the external under the panel (no extra ~23 px gap), correct width, no fallback icon. Repeat unplug/replug 3 times.
4. Click refresh 3 times, and double-click it: strip releases and re-docks, same y, no creep, no overlap.
5. Move the strip off or break the gap (if you can), click refresh: it repairs.
6. During a replug or refresh (the ~1-3 s wait): hover/expand, then hide. Ends hidden, no reserved space; show restores correct y. Repeat with expand only: ends usable, strut present.
7. Hidden + refresh, hidden + unplug: stays a mini pill, reserves nothing.
8. Overlay mode + refresh: no strut.
9. Two monitors side by side: maximized window on the right-hand neighbour starts exactly at its left edge (x inset); note any 1 px column.
10. Change scale/resolution: resizes within about 5 s. Pick the other display in Settings 5 times: no creep.
11. Unplug the chosen monitor: fallback icon, replug returns to it; settings.json chosenDisplay is version 2 and not overwritten by the other monitor.
12. Quit: reserved space is released. Idle 3 min: CPU flat, no repeated placement log lines.
Windows (not yet verified on hardware):
13. Refresh (collapsed): strip stays at y=0 inside its AppBar band, still there 2 s later; maximized windows below it. Repeat 5 times and double-click.
14. Refresh while expanded, hidden, overlay: collapses first; hidden registers no AppBar.
15. Secondary monitor chosen, and a second top AppBar/taskbar at top: refresh keeps correct monitor and offset. Toggle window mode and change DPI.
macOS (not yet verified):
16. Refresh collapsed/expanded/hidden: correct position under the menu bar, no flicker or crash; change/unplug a display then refresh.

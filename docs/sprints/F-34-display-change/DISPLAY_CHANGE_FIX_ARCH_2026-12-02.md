# Architecture Decision: Linux Display-Change Fix (F-34)

*   **Status**: Approved by user (defaults), ready for Neo
*   **Author**: Morpheus
*   **Last Updated**: 2026-12-02
*   **Scope**: Sprint F-34 (Tier 2 fast-track). Linux behavior; Windows/macOS must be unchanged.
*   **Inputs**: `agents/neo/display_change_diagnosis_2026-12-02.md`, `agents/trin/display_change_test_plan_2026-12-02.md`, DEC-004/006/009, live run log.

---

## 1. Summary

Four defects share one theme: on Linux we treat values the OS reports (work area, connector name, events) as stable when they are not.

| # | Defect | Root cause | Decision |
|---|---|---|---|
| A | Strip creeps down 58 px per refresh | `DisplayInfo.workAreaOrigin` contains OUR strut; `==` includes it; `_baseTop()` identity heuristic misses by a rounding unit (strut 185 px, WM reports 93 logical = 186 px) | Identity key that ignores work area; range-based base-top memo (section 2) |
| B | No resize on hotplug | nativeapi Linux emits no display events | Refresh `DisplayService` from `didChangeMetrics` + 5 s poll, Linux only (section 4) |
| C | Permanent "display not available" icon | Match requires `osName` equality; connectors rename (DP-1 to DP-3) | Geometry tier + self-healing re-save (section 5) |
| D | Overlapping change events dropped | `_displayChangeInProgress` returns early | Pending flag + loop (section 6) |

Non-goals: new native event plumbing (GDK `monitors-changed`), changing the strut mechanism (DEC-006), touching Windows/macOS code paths.

## 2. Loop fix (do first)

### 2.1 Principle
Only two things may legitimately be read from the OS work area: its **x** (our top strut never changes x) and its **y when our strut is not the dominant reservation**. Everything else must come from memory or from clean geometry (`Display.position`, which is `gdk_monitor_get_geometry` and is never shrunk by struts).

### 2.2 `DisplayInfo` (app/lib/core/display/display_info.dart, screen_retriever_adapter.dart)
- Add `final Offset? position` (optional ctor arg, so existing tests compile) and `Offset get monitorOrigin => position ?? workAreaOrigin`.
- Adapter `_toInfo`: `position: Offset(d.position.x, d.position.y)`.
- Add `bool isSameMonitorAs(DisplayInfo? other)`: equal on `id`, `osName`, `size`, `scaleFactor`, `isPrimary`, `monitorOrigin`. It deliberately ignores `workAreaOrigin` and `workAreaSize`. `==`/`hashCode` stay unchanged (full equality, existing tests).
- Add `'Unknown'` to `_genericDisplayNames` (nativeapi returns the literal `"Unknown"` when GDK has no model).

### 2.3 Change detection ignores our own strut
- `WindowService._onDisplayChangedInner`: `activeChanged = !(_activeDisplay?.isSameMonitorAs(nextActive) ?? nextActive == null)`. Keep the no-change guard; do NOT overwrite `_activeDisplay` on the no-change path (it holds the last clean-ish read).
- `DisplayService._refresh`: `changed` uses `isSameMonitorAs` for `_active`/`_persistedChoiceMatch` and an element-wise `isSameMonitorAs` for the list. Always store the fresh `_available/_active` values, but only `notifyListeners()` on identity/fallback change. Result: our own strut can never produce a notification, so no feedback path exists even if events fire often.
- `PersistedDisplayChoice` matching no longer reads `workAreaOrigin.dy` (section 5), so strut-shifted work areas cannot flip `isInFallback`.

### 2.4 Stable base top (LinuxWindowService only)
Replace the equality heuristic with a range rule, using the physical-pixel strut we last sent.

```
memo = { monitorX, strutPx, baseTop }        // set in _reserveLinuxStrut after dock()
_baseTop():
  d = activeDisplay; if null -> 0
  top = d.workAreaOrigin.dy
  if memo != null
     && (d.monitorOrigin.dx - memo.monitorX).abs() <= 2
     && top * dpr <= memo.strutPx + 2:      // WM reports our strut bottom (or older)
       return memo.baseTop                  // polluted or stale read
  return top                                // clean read (no strut, other monitor, or a taller foreign panel)
```
- Why `<=` with tolerance 2 physical px: the WM rounds our `(base + 57.5) * dpr` strut to whole logical px (185 px reported back as 93 logical = 186 px). Equality failed; a bound does not. It also covers the probe lagging behind a just-applied strut and a DPR change (compare in physical px, as X does).
- Memo is kept across undock (probe may still report the reserved area), keyed to the monitor by x. It is overwritten at every dock. No reset is needed on display switch: a different monitor has a different `monitorX`, so a stale memo is ignored.
- Add protected hook `Offset displayOriginFor(DisplayInfo d) => d.workAreaOrigin` in `WindowService`; Linux overrides it to `Offset(d.workAreaOrigin.dx, _baseTop())`. `_onDisplayChangedInner` and `reassertAppBar` call `_strategy.moveToDisplay(d, origin: displayOriginFor(d))`; `moveToDisplay` gains an optional `origin` (default `display.workAreaOrigin`) so Windows/macOS behavior is identical.
- Acceptance numbers (from the log): DP-3 reports y = 35, 93, 151 across refreshes; `baseTop` must stay 35, strut height must stay 185 px, strip y must stay 35.

### 2.5 Fingerprint contents (do not persist polluted y)
- `PersistedDisplayChoice.fromDisplay` stores `osName`, `size`, and `d.monitorOrigin` (clean) in the existing `xOffsetLogical/yOffsetLogical` keys, and adds `"version": 2` to JSON.
- `fromJson`: missing `version` means 1 (legacy). Legacy y is untrusted (workArea-derived, e.g. `(1728,151)`).
- Position comparison helper `_samePosition(display)`: `|dx diff| <= 2` and, only when `version >= 2`, `|dy diff| <= 2`. This makes the saved `DP-3 @ (1728,151)` still match (x only), and after the first successful match it is healed to v2 (section 5.3). No settings migration step is needed.

## 3. Strut x-range off-by-one (native, evidence-gated)

Location: `set_strut()` in `app/linux/runner/linux_dock_window_manager_plugin.cc` (`x_end = (geom.x + geom.width) * scale - 1`).

Arithmetic is correct on paper (inclusive end), so do NOT change it blind. Order:
1. Land the loop fix (2.x). Re-run live; record DP-3 `workArea` after switching eDP-1 and back.
2. If x is still `1729` (not `1728`), apply the hedge: `x_end = x_start + geom.width * scale - 1 - scale` (inset one logical px so we never touch the neighbour). Cost: one unreserved column at the monitor's right edge, invisible on a strip.
3. No new channel methods, no new inputs, so no Switch review (arithmetic only). If Neo instead extends `dock()` with explicit x range arguments, that IS an API change and goes to Switch.

Race note (diagnosis 3a): the monitor is chosen from the window's GDK position, which updates after ConfigureNotify. Fixed in Dart (4.3), not native.

## 4. Event source (Linux only, option A)

### 4.1 API
- `DisplayService.requestRefresh()` (public): `_onEvent()` body (sets `_refreshPending`, starts the debounced loop if idle). Already coalesces bursts at 250 ms and is last-wins.

### 4.2 Wiring
- `WindowService`: protected `bool get refreshDisplaysOnMetrics => false`; `LinuxWindowService` overrides to `true`.
- `didChangeMetrics()`: `if (refreshDisplaysOnMetrics) _displayService.requestRefresh();` then the existing `_onDisplayChanged()` (still needed for DPR-only changes). The refresh result reaches `WindowService` through the existing `DisplayService` listener.
- Safety poll: in `initialize()` (after observer registration), if `refreshDisplaysOnMetrics`, start `Timer.periodic(displayPollInterval, (_) => _displayService.requestRefresh())`; cancel in `dispose()`. `displayPollInterval` is a constructor argument (`Duration?`, default `5 s`; default becomes disabled when `Platform.environment.containsKey('FLUTTER_TEST')`, matching `probeGeometryLater`). Tests that cover polling pass a small explicit value or use `fakeAsync`.

### 4.3 Loop guard
A self-triggered cycle needs a notification, and a notification needs an identity change (2.3). Our own `setSize`/strut changes alter only work area, which no longer notifies. The 250 ms debounce is a second line, not the guard. After `moveToDisplay`, `LinuxWindowService.onDisplayChangedExtra` waits (bounded) for the window to actually be on the new monitor before docking is evaluated: poll `wm.getPosition()` every 25 ms, up to 400 ms, until `|pos - target| <= 2` on both axes; log and continue on timeout. This fixes the strut-before-ConfigureNotify monitor race without native changes.

### 4.4 Re-dock ownership
`onDisplayChangedExtra` currently docks, and `reapplyCurrentState -> applyState -> applyReservation` docks again, and it also re-docks while hidden (DEC-009 says hidden must be undocked). Decision: `onDisplayChangedExtra` on Linux does ONLY the position-settle wait; `applyState` stays the single place that docks/undocks (state-aware). Neo: existing "display change re-docks with updated height" tests need a `reapplyHandler` attached.

### 4.5 Windows/macOS safety
`refreshDisplaysOnMetrics` is false in the base class and only Linux overrides it, so there is no new timer or refresh call elsewhere. The identity-based change detection (2.3) is shared and strictly reduces notifications; Windows AppBar work-area shifts also stop counting as display changes. The Windows suite must stay green unchanged (it is the check).

## 5. Matching rule

### 5.1 Tiers (in `PersistedDisplayChoice.matchIn`)
Name comparison trims; empty/`Unknown`/null are equal to each other only.

| Order | Tier | Rule | Strength enum |
|---|---|---|---|
| 1 | exact | name + size + position (`_samePosition`) | exact |
| 2 | strong | name + size | strong |
| 3 | geometry (NEW) | name differs; size equal; exactly ONE such display, or if several, exactly ONE of them with `_samePosition` | geometry |
| 4 | weak | name only (size differs) | weak |
| none | fallback | otherwise (including ambiguous geometry) | null |

Geometry is ranked above weak on purpose: connector names are unstable on Linux, while an equal size is stronger evidence than an equal-name/different-size pair (e.g. A and B swap connector names on replug; weak would pick the wrong monitor).

### 5.2 Ambiguity
Two or more same-size candidates with no unique position match: return null, so `isInFallback == true` and the strip stays on primary (test 18). Never pick the first.

### 5.3 Self-healing
- `FingerprintChoiceResolver` gets `onHealed(PersistedDisplayChoice)`; its choice becomes mutable (`_choice`). On a match of strength `geometry`, `strong`, or an `exact` match on a `version < 2` choice, build `fresh = PersistedDisplayChoice.fromDisplay(display)`; if `fresh != _choice`, set `_choice = fresh` and call `onHealed(fresh)`. Never heal on `weak` (uncertain).
- `DisplayService` takes `onChoiceHealed` and passes it through (alongside `onWeakMatch`).
- `main.dart`: `onChoiceHealed: (c) => unawaited(settingsSvc.update(settingsSvc.current.copyWith(chosenDisplay: c)))` plus a `_log.info`. `SettingsPanel` reads `settingsService.current.chosenDisplay`, so it stays consistent.
- Convergence: after healing, the next refresh is an exact match (no further heal), so there is no write loop.

## 6. `_displayChangeInProgress` becomes queued, last-wins

```dart
bool _displayChangePending = false;
Future<void> _onDisplayChanged() async {
  _displayChangePending = true;
  if (_displayChangeInProgress) return;
  _displayChangeInProgress = true;
  try {
    while (_displayChangePending) {
      _displayChangePending = false;
      try { await _onDisplayChangedInner(); }
      catch (e, st) { _log.severe('display change failed', e, st); }
    }
  } finally { _displayChangeInProgress = false; }
}
```
Each pass re-reads `DisplayService` and `getDevicePixelRatio()`, so the final state always reflects the latest event. Same pattern as `DisplayService._refreshPending`; `AsyncGate` is not used because it dedups equal values and returns completers we do not need here.

## 7. Task list for Neo (small TDD increments; run narrow tests per Trin section 6)

Each task: write failing test, make it pass, run `bobp make test FILE=...`, then analyze/lint at the end.

1. **Identity primitives** (`display_info.dart`, adapter). Add `position`, `monitorOrigin`, `isSameMonitorAs`, `'Unknown'` generic. Tests: new `display_info_test` cases (work-area-only difference is same monitor; id/size/scale/primary/position differences are not). Trin 1 groundwork.
2. **Loop: change detection** (`window_service.dart`, `display_service.dart`). New test "own strut work-area shift (y 35 to 93 to 151) causes no moveToDisplay, no setSize, no notification". Trin 1, 12 (monitor-keyed).
3. **Loop: stable base top** (`linux_window_service.dart`, `window_service.dart` hook, `moveToDisplay({origin})`). Tests: strut height stays 185 across polluted reads incl. the 185 vs 186 rounding case; strip y stays 35; memo ignored for a monitor with a different x (Trin 12); `moveToDisplay` origin uses base top. Windows/macOS service tests unchanged.
4. **Queued display changes** (section 6). Test with a Completer-gated `setPosition`: second event with a different width mid-flight, final `setSize.width == B.width` and final dock height matches B. **Trin 7**.
5. **Linux ordering and hidden state** (`onDisplayChangedExtra` settle, no dock there). Tests: log order `setPosition < dock < setSize` (extend `_FakeLinuxDockWindowManager` with a shared ordered log); display change while hidden never docks after the last undock. **Trin 6, 11**.
6. **Matching tiers + fingerprint v2** (`persisted_display_choice.dart`). Tests: v1 JSON `(1728,151)` still matches; geometry tier unique/ambiguous; geometry beats weak on swapped connectors; `''` vs named resolves by geometry; `''` vs `''` pinned. **Trin 16, 17, 18, 19, 20, 22**; also fix `labelFor` regex test 21 (`HDMI-A-1`, `DP-1-2`, `XWAYLAND0`, `Meta-0`) if trivial, else defer.
7. **Self-heal** (`display_service.dart` resolver, `main.dart`). Tests: heal fires once on geometry/strong/exact-v1, never on weak; second refresh does not heal again; settings updated. **Trin 23**.
8. **Event source** (`DisplayService.requestRefresh`, `refreshDisplaysOnMetrics`, poll). Tests: `didChangeMetrics` triggers a refresh that sees the new display and resizes; chosen display removed gives fallback + primary width (**Trin 9**); old then new display on successive reads converges (**Trin 8**); poll fires with `fakeAsync` and is cancelled on dispose; non-Linux services never call `requestRefresh`.
9. **Native x-range** (section 3), only if live evidence still shows x = 1729. Needs a Linux rebuild; Tank/Switch not required for arithmetic-only.
10. **Live verification** (Neo, then Trin `*qa verify`): `bobp make run-linux` with fine logging. Replug/switch, resolution change, scale change; check log for: no `activeChanged` without a real change, DP-3 y stays 35, strut stays 185, no "display not available" icon after a connector rename, strip resizes within about 1 s (poll worst case 5 s plus debounce).

Gate before handoff: `bobp make analyze`, `bobp make lint`, then `FILE=test/core/window`, `FILE=test/core/display`, `FILE=test/features/timeline`, `FILE=test/core/settings`.

Trin minimum set mapped: 6 (task 5), 7 (task 4), 9 (task 8), 16/17/18 (task 6).

## 8. Security review (Switch)
Not needed: Dart-only change plus (conditionally) an arithmetic edit in `set_strut`. Required only if Neo adds a native channel method, signal handler, or new `dock()` arguments.

## 9. Risks and open points

- **Twin monitors.** Two identical-size monitors with unstable connector names cannot be told apart by name; position disambiguation covers the common case; ambiguous stays in fallback. A geometry match heals the fingerprint, so after swapping a lone twin in, the original preference is overwritten. Accepted (user approved size-based recovery).
- **Foreign panel changes while docked.** If GNOME's top bar height changes while our strut is active, the WM still reports our strut bottom, so base top stays stale until `reassertAppBar`/restart. Acceptable (rare); `reassertAppBar` should clear the memo before reserving.
- **XWayland assumptions.** Memo comparison assumes the WM reports our strut bottom as the work-area top and that GDK scale equals Flutter's DPR (true in the logs, scale 2.0). If GNOME changes fractional-scale handling, task 10 will show it.
- **Poll cost.** `getAll()` is a few FFI calls every 5 s, with no widget rebuilds unless identity changes.
- **Existing tests.** A few DisplayService/Linux tests may assume notification on work-area change or a dock inside `onDisplayChangedExtra`; update them, do not weaken new tests.
- **User decision needed:** none. Scope matches the approved defaults. One clarification is optional: if the user would rather have heal only on position-corroborated geometry matches (safer for twins, but leaves the legacy `DP-1` name in settings), say so; default stays "heal on any unique geometry match".

## 10. Review outcome (Morpheus, 2026-12-02)

APPROVE-WITH-CHANGES. See DEC-012 amendment (items 7-10). Loop trace verified: strut set -> WM top shifts to strut bottom -> refresh -> `isSameMonitorAs` true -> no notify, `_activeDisplay` untouched -> no move; DPR-only passes adopt a polluted read but `_baseTopFor` returns the memo (`top*dpr <= strutPx+2`). Deviations accepted: memo kept by `reassertAppBar` (section 9 risk note superseded); task 9 stays evidence-gated.

Follow-up for Neo (small, TDD):
1. `persisted_display_choice.dart`: make `isUsableOsName` public in `display_info.dart` (rename `_isUsableOsName`); in `matchIn` collect a geometry candidate only if `!isUsableOsName(name)` (saved, trimmed/normalised) and `!isUsableOsName(d.osName)`.
2. `matchIn` tier order: if `weak != null`, accept geometry only via `candidates.where(_samePosition)` unique; if `weak == null`, keep `_uniqueGeometry`.
3. Expose `bool samePosition(DisplayInfo)` (drop underscore); `FingerprintChoiceResolver` heals a geometry match only when `c.samePosition(match.display)`; strong/exact-v1 unchanged. Use `PersistedDisplayChoice.currentVersion` instead of literal `2` in `_samePosition`.
4. Revert `app/pubspec.lock` (unrelated native dependency bumps: cnativeapi 0.6.1->0.6.2, window_manager 0.7.1, screen_retriever 0.4.1, jni) unless deliberately kept as its own commit.
Tests: model-name saved + different-name same-size => no match; resolution change on chosen display with another same-size monitor present => weak match, not geometry; uncorroborated unique geometry => active display but `onHealed` not called; corroborated => healed once.

## 11. Final design after live UAT (review round 2, 2026-12-02)

Sections 2.4, 3, 4.5, 7 (task 9), 9 (foreign panel / memo clearing) and 10 item 4 are superseded by DEC-012 amendment 2 (items 11-15): measured clean top (undock, stable reads, move, dock), native one-logical-px x inset, refresh button re-placement on all platforms through one placement lane. `app/pubspec.lock` is kept by user decision.

Verdict: APPROVE. Outstanding before release: live Linux unplug/replug and refresh, including the neighbour work-area x; real Windows (strip stays inside its band after refresh) and macOS refresh.

Optional follow-ups:
1. `window_service.dart` `_reassertInner`: re-apply the reservation if `refreshNow`/`preparePlacement` throws after release.
2. `window_service.dart` `_onDisplayChangedInner` else branch: do not replace `_activeDisplay` for the same monitor, so a cached strut-polluted work area is never adopted.
3. Ticket: Windows AppBar on secondary monitors (`windows_app_bar.dart` `reserveTopBand`).

### Delivery follow-up
The user reports all live Linux checks passed. Optional follow-up 1 is now
implemented through the shared placement lane: errors trigger one state-aware
reservation restore (DEC-012 item 16), covered on Linux and Windows. New tests
also cover differing work-area reads, superseding changes and disposal during
measurement. Ten redundant/empty tests were removed with user approval (see
`TEST_CLEANUP.md`). Final suite: 621 passed, five macOS-only skips, two known
golden baseline failures. Analysis, metrics and formatting checks pass.
Real Windows/macOS hardware verification and the secondary-monitor AppBar
issue remain open.

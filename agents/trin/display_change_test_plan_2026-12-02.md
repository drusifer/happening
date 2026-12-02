# QA Prep: Linux display-change bug (2026-12-02)

Symptom (user, Linux GNOME/Wayland via XWayland): strip does NOT resize on screen change, AND the
"display not available" (fallback) icon is showing. Read-only inventory; nothing was run or changed.

Expected behavior source: docs/DECISIONS (DEC-006 reinstated Linux struts; DEC-009 Linux show/hide not on
applyState), F-30 multimonitor arch, existing test names. Where artifacts are silent, expectations below are
ASSUMPTIONS and are labeled as such.

## 1. Code paths under test

- `DisplayService._refresh` (app/lib/core/display/display_service.dart): resolves `_choiceResolver.resolve(next)`;
  `isInFallback = nextMatch == null && hasPreference`. Debounce 250 ms (`_debouncedRefresh`).
- Production resolver is `FingerprintChoiceResolver` -> `PersistedDisplayChoice.matchIn`: matches on `osName`
  FIRST (exact -> strong(size) -> weak(name only)). If `osName` differs -> null -> fallback. NOT id based.
- `ScreenRetrieverDisplayProbe._toInfo` (screen_retriever_adapter.dart): `DisplayId('${d.id}')` (nativeapi
  `DisplayId` is `typedef int`), `osName = d.name` (`String?`), `size`/`workArea` from nativeapi FFI.
- `WindowService._onDisplayChanged`: DROPS (does not queue) any event arriving while one is in flight
  (`_displayChangeInProgress`). Two triggers feed it: `didChangeMetrics` (immediate) and
  `DisplayService` listener (after the 250 ms debounce + probe).
- `_onDisplayChangedInner` no-change guard: `newDpr == _dpr && newWidth == _screenWidth && !activeChanged`.
- `LinuxWindowService.onDisplayChangedExtra` re-docks AFTER `strategy.moveToDisplay` but BEFORE the resize; the
  native plugin picks the monitor via `gdk_display_get_monitor_at_window` at call time.
- `DisplayInfo ==` includes `workAreaOrigin/Size`, so our own strut (which shrinks the work area) makes
  `_active != nextActive` -> "activeChanged" without a real display change; also changes the fingerprint
  position (strong, not exact, match).

## 2. Coverage matrix

Legend: COVERED / PARTIAL (exists but weak or fake-only) / GAP.

### DisplayService + fallback (weighted per user symptom)

| Scenario | Status | Evidence / note |
|---|---|---|
| Init hydrate, primary pick | COVERED | display_service_test `initialize` |
| Persisted choice present -> chosen active | COVERED | `choice resolution` |
| Persisted choice absent at init -> IN_FALLBACK on primary | COVERED | |
| Hotplug remove of chosen -> fallback + notify | COVERED | `disconnect of chosen`; uses `DisplayIdChoiceResolver` (id) NOT Fingerprint |
| Hotplug re-add of chosen -> auto-return | COVERED | same caveat (id resolver) |
| Event burst coalescing | PARTIAL | asserts `calls <= 3` only; sleep is zeroed so the real 250 ms debounce is never modeled |
| Fingerprint 3-tier match (exact/strong/weak/none) | COVERED | persisted_display_choice_test (pure function) |
| Fingerprint end-to-end through DisplayService when osName changes / becomes null / empty | GAP | likely root-cause family: if Linux reports a different `name` after the screen change, match -> null -> fallback icon |
| id format change (String -> int `'${d.id}'`, instability across hotplug) | GAP | all tests use hand-written String ids like `'0'`,`'b'`; `DisplayIdChoiceResolver` is not what production uses |
| `isInFallback` while chosen display IS present but `size`/`workArea` fingerprint drift (our strut, scale change) | GAP | `matchIn` weak/strong paths covered as pure fn; not through DisplayService with a strut-shrunk work area |
| Fallback + WindowService resizes to primary width | GAP | no test combines isInFallback with WindowService resize |
| Probe throws / returns empty list transiently (GNOME mode set) | GAP | `next.isEmpty -> active=null`; `_onDisplayChangedInner` then computes width 0 -> silently skips; no DisplayService test for empty then restore |
| `wasJustAutoReturned` auto-return animation | COVERED (widget) | display_fallback_indicator_test (8 tests: visible/invisible, size, tap, auto-return, no anim on entry, dispose) |
| Indicator reflects service state at runtime (strip wiring, `timeline_strip.dart:1161`) | GAP | indicator tested standalone with a fake service only |
| Settings panel fallback row | PARTIAL | settings_panel_test references isInFallback; not asserted against Linux data |

### WindowService / Linux strategy

| Scenario | Status | Evidence |
|---|---|---|
| Hotplug add/remove changes active + width | PARTIAL | window_service `active display change resizes to new display width` (via setChoiceResolver, id resolver); no actual probe-driven remove with geometry |
| Active display switch -> `moveToDisplay` (setPosition new origin) | COVERED | F-30 tests (3), base `WindowService` + `_FakeInteractionStrategy` |
| Active switch on Linux -> `moveToDisplay` + strut re-registration | GAP | Linux strut group only tests DPR-change re-dock; no `LinuxWindowService` + display switch test; no ordering assertion (setPosition BEFORE dock, since native picks monitor from window position) |
| DPR change | COVERED | `display change re-docks with updated height` (dpr 2 -> 110) and DPR-only no moveToDisplay |
| Width change | COVERED | THEORY-D (Linux-only guard `if (!Platform.isLinux) return`, passes vacuously on other OSes) |
| Zero-width transient | COVERED | |
| Overlapping / concurrent change events | WEAK | `concurrent calls are serialised` only asserts no zero-width setSize. It does NOT assert the final state is correct. Production code DROPS the second event, so a DisplayService notify arriving mid-flight (during awaited `moveToDisplay`/`dock`) is lost -> strip stays at stale size. This is the leading mechanism for "does not resize". GAP: no test with a slow (Completer-gated) wm/dock call and a second event |
| didChangeMetrics-before-DisplayService-refresh ordering (stale `activeDisplay` read, 250 ms later real data) | GAP | tests zero the debounce and fire both signals synchronously |
| Hidden state during change | COVERED | `_onDisplayChanged while hidden keeps the mini-pill width` (DPR path; base service) |
| Expanded state during change | GAP | no test (applyState expandedShown covered; display change while expanded not) |
| Display change while hidden on Linux (strut must stay undocked) | GAP | F-31 Linux hide/show covers hide/show only; `onDisplayChangedExtra` re-docks whenever mode reserved, even if hidden (looks like a bug candidate, unverified) |
| `reassertAppBar` Linux (position x4, undock->dock) | COVERED | |
| Strut base-top memory (`_lastStrutPx/_lastStrutBaseTop`) across a switch to a DIFFERENT monitor | GAP | memory is not reset on display switch; two panel tests cover single monitor only |
| Windows display change / DPI / reset-then-hide | COVERED | windows_window_service_test (not in scope) |
| app_test.dart | NOT RELEVANT | TimelineFocusController only (7 tests), no display coverage |
| Native plugin `set_strut` monitor pick (C++) | GAP | linux_dock_window_manager_test only checks MethodChannel args; no native/real-binary check |

## 3. Fakes and their limits

- `MockWindowManager` (generated `window_service_test.mocks.dart`, `@GenerateNiceMocks(WindowAdapter)`): Nice mock,
  so unstubbed calls silently return defaults. CAN model slow calls via `thenAnswer((_) => completer.future)` and
  can capture ordered calls through a shared log, but today every stub is `Future.value()`. No ordering
  between wm calls and dock calls is recorded.
- `_FakeLinuxDockWindowManager` (private to window_service_test.dart): records `'dock'/'undock'` and
  `lastDockHeight`; instant; not shared with wm calls, so cannot assert relative order or concurrency.
  Subclasses the real class (only overrides channel calls) -- fine for Linux strut calls.
- `_StubProbe` / `_StubEvents` (private copy in window_service_test.dart; separate `_FakeProbe`/`_FakeEvents` in
  display_service_test.dart): `getAll()` returns immediately (no Completer gate, no throw), `subscribe` holds one
  callback. Cannot model overlapping events or delayed probes. `_zeroSleep` removes the debounce.
- `_FakeInteractionStrategy`: base-service only; `LinuxWindowService` builds its own
  `LinuxWindowInteractionStrategy` over mock wm.
- No fake for `nativeapi.DisplayManager`/`Display` exists. No test file at all for
  `ScreenRetrieverDisplayProbe`, `ScreenRetrieverDisplayEvents`, or `NativeWindowAdapter`
  (grep of app/test finds none). state.md claim "Verified ScreenRetriever..." from the 2026-11-12 UAT rested on
  compile/lint/build-linux plus fake-driven tests, not adapter tests.

## 4. Dependency-upgrade risk: where fakes hide real-API changes

Installed: window_manager 0.7.x, screen_retriever 0.4.1 -> nativeapi 0.6.2 (FFI). Fakes hide:

1. Display id format: nativeapi `DisplayId = int`; adapter stringifies (`'${d.id}'`). Old plugin used String
   ids. Tests use hand-written String ids; id stability across hotplug / XWayland is unverified. Anything keyed on
   `DisplayId` equality (`DisplayIdChoiceResolver`, `DisplayInfo ==`, `_activeDisplay != nextActive`) inherits it.
2. `Display.name` is `String?` and Linux/XWayland value is unknown. Fingerprint matching depends on exact `osName`
   equality, so a name that differs between sessions/after a mode change yields fallback with the monitor still
   attached. Tests only use names like `'M-0'`.
3. Event stream: `DisplayManager.addListener` now yields typed `DisplayAddedEvent/RemovedEvent/ChangedEvent`
   (FFI callback). Adapter ignores event type and fires on all; unknown: events per hotplug, ordering vs
   `getAll()` visibility (event may fire before `getAll` reflects the change) -> refresh may read stale list;
   there is no retry. `_StubEvents.fire()` is a perfect, synchronous, one-shot signal.
4. Size units / scale: nativeapi `size`/`workArea`/`scaleFactor` units (logical vs physical, GDK scale on
   Wayland-XWayland) vs the old plugin. Window code assumes `size.width` is logical (`toLogicalWidth` is identity)
   and multiplies by `dpr` for the strut. Tests use scale 1.0/2.0 with hand-picked numbers.
5. Handle lifetime: probe calls `dispose()` on every `Display` after reading; a regression in handle reuse is
   invisible to fakes.
6. `primary` inference: `isPrimary || (id==primary.id && size && workArea.topLeft equal)`; own strut changes
   `workArea`, which can only be exercised against a realistic fake.
7. window_manager 0.7: `NativeWindowAdapter.setPosition/getPosition/setSize` over nativeapi geometry types.
   Position/size semantics (logical vs physical, XWayland offsets, whether `setPosition` on a docked window is
   honored) are mocked away.

Recommended contract tests (adapter-level, no GUI): a `FakeDisplayManager`/`FakeDisplay` layer behind
`sr.DisplayManager` is not possible without subclassing the nativeapi FFI types, so prefer (a) extracting a thin
`DisplayManagerPort` seam (getAll/getPrimary/addListener) in the adapter, or (b) a real-binary smoke check run
on the Linux box (`flutter test` with the nativeapi plugin needs a display; use an integration_test or a
manual `bobp run` log capture). Per the QA rule "verify wrapped external APIs against the real binary at least
once", add one logged real-session capture of `getAll()` output (id/name/size/workArea/scaleFactor) before and
after a hotplug / resolution change on the GNOME/XWayland box.

## 5. Proposed minimal regression-test plan

All names are proposals; expectations marked (A) are assumptions pending Cypher/Morpheus confirmation.

Tier 0 -- reproduce first (Trin `*qa repro`, hand to Neo)
- Capture real-session evidence: with `Logger` fine level enabled, record `ScreenRetrieverDisplayProbe.getAll`
  log line (already logs `primaryId` + displays) on a screen change; note whether osName/id/size changed and
  whether isInFallback flips. This tells which of tests 1-3 below is the true regression test.

display_service_test.dart (new group `DisplayService — Linux/nativeapi fingerprint stability`)
1. `fingerprint choice survives work-area shrink from own strut`: choose D via `FingerprintChoiceResolver`, then
   probe returns the same display with `workAreaOrigin.dy` +87 -> `isInFallback == false`, active == D.
2. `fingerprint choice with osName change falls back (documents behavior)`: same display, osName 'eDP-1' ->
   'XWAYLAND0' -> expect fallback true. Pins current behavior so the fix decision (stable key: id? connector?
   weak-by-geometry?) is explicit (A).
3. `null/empty osName display still resolves chosen (A)`: persisted osName '' and display osName null ->
   not fallback (documents `?? ''` equality).
4. `transient empty probe then restore does not leave fallback latched`: probe [] then [D] -> active D,
   `isInFallback false`, listener notified for both passes.
5. `event before probe reflects change: refresh re-polls once more (A)`: only if the fix adds a settle/re-probe;
   uses a `Completer`-gated probe.

window_service_test.dart (new group `Linux display change (LinuxWindowService)`), reuse `_FakeLinuxDockWindowManager`
extended with a shared ordered `List<String> log` also appended by wm stubs (`setPosition`, `setSize`):
6. `active display switch moves THEN re-docks THEN resizes`: expect log order `setPosition(newOrigin)` <
   `dock` < `setSize(newWidth)`; `lastDockHeight == (baseTop+55)*dpr`.
7. `second display event during in-flight change is not lost`: gate `setPosition` on a Completer, start change A,
   fire change B (different width) mid-flight, complete gate; assert FINAL `setSize.width == B.width` and final
   dock height matches B. This is the key regression test for the dropped-event mechanism.
8. `didChangeMetrics then DisplayService notify (debounced) converge on the final display`: stub probe returns
   old display at first read and new display on second; assert final size == new width.
9. `fallback to primary resizes to primary width`: chosen D2 removed -> `isInFallback` true AND `setSize.width ==
   primary width` and strip positioned at primary origin.
10. `display change while expanded keeps expandedShown geometry`: StripController.expand(), width change,
    assert `setSize(newWidth, expandedHeight)`.
11. `display change while hidden on Linux keeps strut undocked (A)`: hide(), change width, assert no `dock`
    after the last `undock` (currently `onDisplayChangedExtra` re-docks when mode==reserved regardless of hidden;
    confirm expectation with Morpheus, DEC-009).
12. `strut base-top does not carry over to a different monitor (A)`: panel on monitor A (top 32), switch to monitor
    B with top 0 whose work-area top happens to equal `_lastStrutPx/dpr`; expect baseTop for B == 0.

display_fallback_indicator_test.dart / strip wiring
13. `strip shows indicator iff DisplayService.isInFallback after a probe-driven change` (widget test with a real
    DisplayService + stubs, not a hand-made listenable).

Adapter-level contract (Tier 2, only if root cause is in the upgrade)
14. `ScreenRetrieverDisplayProbe maps nativeapi Display (int id, null name) to DisplayInfo`: requires the
    `DisplayManagerPort` seam; asserts `DisplayId('42')`, `osName == null` handling, size/workArea/scale mapping,
    `dispose()` called for every handle, `isPrimary` inference.
15. `ScreenRetrieverDisplayEvents fires onChange for Added/Removed/Changed and unsubscribes`.

Minimum viable set for the fix PR: 1, 6, 7, 9 (plus whichever of 2/3/4 matches the Tier 0 evidence).

## 6. Narrow commands (do NOT run full suite)

`bobp make test` runs `flutter test --coverage $(FILE) $(ARGS)` from `app/` (Makefile line 89). Never pipe it; read
build/build.out for failures.

- Display service + fingerprint: `bobp make test FILE=test/core/display`
- Single file: `bobp make test FILE=test/core/window/window_service_test.dart`
- One test by name: `bobp make test FILE=test/core/window/window_service_test.dart ARGS='--plain-name "second display event"'`
- Indicator/strip: `bobp make test FILE=test/features/timeline/display_fallback_indicator_test.dart`
- Baseline before the fix (recorded 2026-11-12): window 96/96, display 49/49, app_test 7/7.
- Gate before handoff: `bobp make analyze` and `bobp make lint`, then `bobp make test FILE=test/core/window`,
  `FILE=test/core/display`, `FILE=test/features/timeline`.
- Real-session evidence (manual, GNOME/Wayland): `bobp make run-linux` with fine logging, then change screen
  settings; capture the `ScreenRetrieverDisplayProbe: getAll` and `WindowService._onDisplayChangedInner` log lines.
  (Confirm exact target name via `bobp make help`; this prep did not run it.)

## 7. Open questions for the team

- @Morpheus: stable display key on Linux (id is a native int; osName may not be stable) -- what should fallback
  matching key on? DEC-006 vs ARCH.md conflict on Linux struts already noted by Bob.
- @Morpheus/@Neo: should overlapping `_onDisplayChanged` be queued/last-wins (AsyncGate exists:
  `async_gate.dart`, last-wins, tested) rather than dropped?
- @Cypher: expected behavior while fallback is active and the chosen display reappears with changed name/size
  (strong/weak match policy).

## 8. Addendum: display NAME handling (user hint: bug relates to the OS-returned name)

Code facts (app/lib/core/display/display_info.dart, persisted_display_choice.dart, main.dart:48, settings_panel.dart:879):
- Production choice = `PersistedDisplayChoice` {osName, size, workAreaOrigin} saved by `fromDisplay` (`osName ?? ''`) into
  settings.json, rebuilt via `FingerprintChoiceResolver`. `matchIn` REQUIRES `osName` string equality; with no name
  match there is no geometry-only or id fallback tier. Any name change = permanent IN_FALLBACK (icon shows) and the
  strip sits on the primary, which also matches "does not resize" if active/width logic then sees no change.
- Persisted id is never stored, so "by id" matching only exists in `DisplayIdChoiceResolver` (tests/in-session).
- `labelFor`: `_connectorNameRegex` is `^(eDP|DP|HDMI|VGA|DVI|LVDS|Virtual|...)[0-9-]*$`. Names like `HDMI-A-1`,
  `DP-1-2`, `XWAYLAND0`, `Meta-0` (GNOME/XWayland connector forms) are NOT recognized by inspection ('A' is outside
  `[0-9-]`; XWAYLAND is absent), so they would be shown as a "friendly" OS name. Unverified until run (read-only
  prep); the existing connector test list is only eDP-1, DP-3, HDMI-1, VGA-1, HDMI1, dp2.
- `PersistedDisplayChoice.osName == ''` (old API returned null/empty name) can never match a new non-empty name;
  conversely persisted 'eDP-1' vs a new name is a miss. `''` vs `''` matches ANY nameless display (weak).

Additional coverage rows:

| Scenario | Status |
|---|---|
| labelFor: usable/unique name, trim, empty, null, generic, connector, GDI path, duplicates, primary suffix, ordering | COVERED (display_info_test, 15 tests) |
| labelFor with Linux/XWayland connector forms (HDMI-A-1, DP-1-2, XWAYLAND0, Meta-0, name with trailing NUL/whitespace, unicode) | GAP |
| Persisted name '' (legacy null) vs display with a real name -> fallback? | GAP (policy undefined, A) |
| Persisted legacy name (old screen_retriever 0.2.x format, e.g. 'eDP-1') vs new nativeapi name for same monitor | GAP (migration) |
| Persisted choice matched by geometry when name changed (size+position equal) | GAP (and not implemented: no such tier) |
| Persisted choice by name where two monitors share a name (duplicates, e.g. two identical Dell) | PARTIAL (matchIn picks first same-name; exact/strong prefer position; no test of ambiguous weak) |
| settings.json legacy shape (missing/partial `chosenDisplay` fields, wrong types) | PARTIAL (missing key -> null covered; partial map covered by `fromJson` safe defaults; wrong types not) |
| `onWeakMatch` fired in production wiring | PARTIAL (service-level covered, main.dart log path untested) |
| settings_panel: choosing display persists fingerprint of CURRENT name; re-select after fallback | PARTIAL (settings_panel_test touches it; no name-changed case) |

Added regression tests (name focus), group `DisplayService / PersistedDisplayChoice — OS name drift`:
16. `legacy persisted osName '' does not leave a named display in fallback (A)`: choice('', 1920x1080, 0,0) vs display
    ('eDP-1', same geometry). Pins desired policy; today returns null -> fallback true. This is the likely failing repro.
17. `legacy persisted connector name vs new friendly name resolves by geometry (A)`: choice('eDP-1', geom) vs display
    ('Built-in Retina Display', same size+origin) -> match (new geometry tier) and `isInFallback == false`.
18. `name drift with ambiguous geometry stays in fallback and keeps primary (documents)`: two displays, none name-match,
    geometry differs -> fallback true, active == primary; indicator visible.
19. `same-name duplicates: persisted exact beats weak; weak triggers onWeakMatch once`.
20. `matchIn: '' vs '' (both nameless) behavior pinned` (document that nameless matches any nameless display).
21. `labelFor connector regex: HDMI-A-1, DP-1-2, XWAYLAND0, Meta-0 -> numeric label (A)` (fix regex or lock current behavior).
22. `settings.json round trip with legacy chosenDisplay (osName null / missing keys / wrong types) loads without throwing`
    (settings_service_test.dart; extends existing `backward compat` test).
23. `migration: persisted choice written by old API shape is re-fingerprinted after first successful match
    (A, only if fix adds self-heal)`: after a geometry match, assert `setPersistedChoice` / settings updated to the new
    name so the next launch is an exact match.

Revised minimum set for the fix PR: 6, 7, 9 (resize) and 16, 17 (name migration), plus 18 (guard against over-matching).
Tier-0 real-session capture must record `osName` of every Display exactly as nativeapi returns it (use `repr` style with
quotes and length to expose NUL/whitespace) and the persisted `chosenDisplay` block from the user's settings.json
(read only; do not modify). Run names:
`bobp make test FILE=test/core/display` (16-21), `bobp make test FILE=test/core/settings/settings_service_test.dart` (22).

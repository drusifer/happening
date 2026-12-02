# Display-change bug diagnosis (Linux GNOME/Wayland + XWayland) — 2026-12-02

Symptoms: (1) strip does not resize on screen change, (2) "display not available" (fallback) icon shown.
Diagnosis only; no app/lib or app/linux changes. Repro test:
app/test/core/window/window_service_display_change_repro_test.dart (FAILS: no setSize call).

## Ranked hypotheses

1. ROOT CAUSE (symptom 1, confirmed from source): screen_retriever 0.4.x on Linux is backed by
   nativeapi (cnativeapi 0.6.2) whose Linux DisplayManager never emits events:
   ~/.pub-cache/hosted/pub.dev/cnativeapi-0.6.2/cxx_impl/src/platform/linux/display_manager_linux.cpp:
   constructor has `// TODO: Connect to GdkDisplay's "monitor-added"/"monitor-removed"`;
   StartEventListening()/StopEventListening() are empty; HandleDisplaysChanged() is never called;
   DisplayChangedEvent is never emitted anywhere. The old screen_retriever_linux 0.2.2 DID connect
   GDK "monitor-added"/"monitor-removed" (screen_retriever_linux_plugin.cc:192-196).
   Consequence: ScreenRetrieverDisplayEvents.subscribe (screen_retriever_adapter.dart:~65) never fires,
   so DisplayService._refresh (display_service.dart:164) runs only at initialize(). DisplayService is a
   stale snapshot for the whole process lifetime.
   WindowService only has didChangeMetrics (window_service.dart:180) as a trigger; it calls
   _onDisplayChangedInner (:392) which reads `_displayService.activeDisplay` (:394) = the STALE cache,
   so width/active unchanged => "no change, skipping" (:410-413) unless DPR itself changed. Log confirms:
   every post-startup entry is "dpr=2.0->2.0 ... activeChanged=false ... no change, skipping".
   Regression introduced by the screen_retriever ^0.2.2 -> ^0.4.0 bump (pubspec.yaml), already in
   HEAD (7c2a22c). The uncommitted pubspec.lock bump (nativeapi 0.6.1->0.6.2) is NOT the cause:
   platform/linux/* and display_manager.cpp are byte-identical between cnativeapi 0.6.1 and 0.6.2.
   Same-bug note: Windows/macOS nativeapi impls may emit; only Linux has the TODO.

2. Fallback icon (symptom 2): persisted fingerprint matches by osName FIRST
   (persisted_display_choice.dart:matchIn ~L77-85: `if (dName != osName) continue`). settings.json has
   chosenDisplay.osName="DP-1" (2880x1620 @ 1920,151). OS now reports the same monitor as "DP-3"
   (log 09:52:56: osName=DP-3 2880x1620 @1728,35; eDP-1 @0,540). osName comes from
   gdk_monitor_get_model() = XRandR/XWayland connector name, which changes when the dock/hub is
   replugged (log has 43x DP-1, 9x DP-3 getAll lines). No name match => resolve() null =>
   display_service.dart:178 nextInFallback = (nextMatch==null && hasPreference) = true; strip sits on
   primary (DP-3) and the DisplayFallbackIndicator shows. It is permanent until the user re-picks in
   Settings or the connector is DP-1 again, and (because of #1) it can never auto-recover/auto-return
   on replug. Name source is the same in 0.2.2 and 0.4.x (gdk_monitor_get_model), so the format did NOT
   change; the connector name itself changed. Persisted offsets are also stale (1920,151 vs 1728,35),
   so even a "strong" tier would not rescue: tier 1 needs name equality. Design weakness: connector
   names are not stable identifiers (DEC F-30 assumed they were).
   Display.id: 0.4.x ids are process-local counters (IdAllocator, e.g. 83886081) and Display objects
   are re-created on re-enumeration; id is not persisted or used for matching, so it is not a cause,
   but it must not be used for identity.

3. Strut after display change (Linux): onDisplayChangedExtra (linux_window_service.dart:44) does
   re-dock, and applyState calls applyReservation (:61) again -> strut IS re-sent, but:
   a) strut is set BEFORE the window is moved in applyState (window_service.dart:220-225), and in
      _onDisplayChangedInner moveToDisplay (setPosition) is followed immediately by dock. The C++
      set_strut (linux_dock_window_manager_plugin.cc:45) resolves the monitor with
      gdk_display_get_monitor_at_window; under X11/XWayland the GdkWindow position updates only after
      ConfigureNotify, so the strut x-range can be computed for the OLD monitor. Per-monitor
      correctness is therefore racy on a real move (not on same-monitor resize).
   b) height = (workAreaOrigin.dy + collapsed)*dpr (linux_window_service.dart:_reserveLinuxStrut) is
      correct X11 semantics for a monitor at y=0 but for a monitor with non-zero absolute y (eDP-1 at
      y=540) the strut reserves 540+ px from the SCREEN top; x-range limits it to that monitor so it is
      OK in principle; scale uses gdk_monitor_get_scale_factor of that monitor while x_start uses
      geom*scale (mixed-scale layouts: eDP 1728 wide vs DP-3 2880 wide, each scale 2).
   c) _baseTop() (:65) uses _lastStrutPx heuristic comparing top*dpr to last strut; after a monitor
      change the heuristic may return stale _lastStrutBaseTop.
   All of this is moot until #1 is fixed because the path is not reached.

4. _displayChangeInProgress drops overlapping events (window_service.dart:378-383) instead of
   coalescing/re-running. Real but secondary: the first call suspends on moveToDisplay/dock/reapply
   awaits; a second change arriving mid-flight (hotplug produces bursts: metrics change then monitor
   change; wake) is discarded, leaving the geometry at the intermediate state. DisplayService itself
   handles this correctly (_refreshPending loop, display_service.dart:143-162). Fix: set a pending flag
   and loop.

5. Wayland/XWayland metrics: didChangeMetrics also fires per-view; getDevicePixelRatio() reads
   PlatformDispatcher.views.first (window_adapter.dart:68) - fine on single view. DPR stays 2.0 in
   every log, so a pure resolution/scale change within a monitor would still be seen only via the
   stale DisplayService (#1).

6. didChangeMetrics ordering: no debounce; the window's own setSize triggers didChangeMetrics, causing
   a reentrant call each time (log shows "no change, skipping" after every applyState) — benign now
   but guard in #4 depends on it.

## Log findings (~/.config/happening/debug.log, 34.7k lines, 2026-10..12-02)
- 09:52:56 startup: getAll -> DP-3 2880x1620 @(1728,35) primary; eDP-1 1728x1080 @(0,540). Persisted:
  DP-1 2880x1620 @(1920,151). Strip placed on DP-3 via fallback. No display event / metrics line with
  activeChanged afterwards in that run.
- 2026-11-27 / 11-30 (before the 0.4.x migration, old plugin) the log shows activeChanged=true events
  with moveToDisplay between DP-1 and eDP-1 - events fired then; none ever since migration.
- osName history: DP-1 (43 getAll lines), DP-3 (9), eDP-1.
- No WRN/ERR from display/window code.

## Questions for the user
1. Exact trigger: replug dock/monitor, resolution change, scale change, primary swap, or sleep/wake?
2. After the replug, which monitor did the strip sit on vs the one you expect (chosen display)?
3. Does picking the display again in Settings clear the icon (confirms name-drift theory)?
4. Is the chosen display meant to survive connector renames (DP-1 -> DP-3) automatically?
5. OK to fix events on Linux in Dart (poll/refresh DisplayService from didChangeMetrics + a timer) vs
   adding GDK monitor-added/removed/notify signals to our own C++ plugin vs pinning/upstreaming nativeapi?

## Proposed fix shape (after user confirms, not yet done)
- A: WindowService.didChangeMetrics (and a ~2s Linux safety poll) asks DisplayService to refresh first,
  then re-evaluates (await displayService.refresh()). Add public refresh().
- B: Linux: wire GDK "monitors-changed" in linux_dock_window_manager plugin -> Dart callback feeding
  DisplayEvents (parity with old screen_retriever_linux).
- C: matching: when osName has no match, fall back to size+position strong match, and a single-
  candidate-by-size match, before declaring fallback; re-save the fingerprint when matched strongly.
- D: _displayChangeInProgress -> pending flag + loop.
- E: strut ordering: place window then dock, or pass target monitor geometry explicitly to dock().

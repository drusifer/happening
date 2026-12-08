import 'dart:async';

import 'package:flutter/material.dart';
import 'package:happening/core/settings/settings_service.dart';
import 'package:happening/core/window/interaction_strategy/reserved_window_interaction_strategy.dart';
import 'package:happening/core/window/strip_state.dart';
import 'package:happening/core/window/window_service.dart';
import 'package:happening/core/window/windows_app_bar.dart';
import 'package:logging/logging.dart';

/// Windows-specific WindowService with AppBar (work-area reservation) support.
///
/// Init model (docs/WINDOW_STATE_REFACTOR_PLAN.md): geometry + reservation are
/// applied ONCE post-show via [applyState] (from [afterWindowShown], inside the
/// readyToShow callback's await chain — so it runs after performShow regardless
/// of whether waitUntilReadyToShow awaits its outer callback). Because
/// initialize() runs before runApp(), the first frame does not exist yet, so
/// [presentInitialFrame] is deferred to the first frame and composites it with
/// a 1px size-settle. No onWindowFocus handler, no safety-net Timer, no
/// _handleFirstShow re-resize dance.
///
/// All Win32 FFI (AppBar reservation, RedrawWindow) lives behind the
/// [WindowsAppBar] seam so this orchestration is unit-testable with a fake.
class WindowsWindowService extends WindowService {
  static final _log = Logger('WindowsWindowService');

  WindowsWindowService({
    required super.windowManager,
    required super.displayService,
    bool enableWindowsAppBar = true,
    WindowsAppBar? appBar,
    super.commandTimeout,
    super.executionTimeout,
    super.observationTimeout,
    super.observationPollInterval,
    super.elapsed,
    super.sleep,
    super.dartFrameCount,
  })  : _enableWindowsAppBar = enableWindowsAppBar,
        _appBar = appBar ?? Win32AppBar(),
        super(
          interactionStrategy:
              ReservedWindowInteractionStrategy(wm: windowManager),
        );

  final bool _enableWindowsAppBar;
  final WindowsAppBar _appBar;

  /// Logical top of the band from the last reservation (0 unless another top
  /// AppBar pushed ours down). The present step pins to it.
  double _reservedTop = 0;

  @override
  double toLogicalWidth(double reportedWidth, double dpr) =>
      dpr > 0 ? reportedWidth / dpr : reportedWidth;

  int _bandWidthPxFor(WindowExecutionInputs inputs) =>
      (inputs.screenWidth * inputs.dpr).round();

  // CEIL, not round: the window is sized in logical px and window_manager rounds
  // it to physical independently. If the band rounded DOWN while the window
  // rounded UP (possible at fractional DPI), the window would be 1px taller than
  // its band and Windows would relocate it below its own strut (see L-006).
  // Ceil guarantees band >= window physical height for any rounding.
  int _bandHeightPxFor(WindowExecutionInputs inputs) =>
      (inputs.collapsedHeight * inputs.dpr).ceil();

  // ── Overrides ─────────────────────────────────────────────────────────────

  @override
  void onDispose() => _appBar.dispose();

  // On Windows, size/position set before ShowWindow are ignored. This hook runs
  // INSIDE the readyToShow callback's await chain, right after performShow, so
  // it is guaranteed post-show. Apply the final geometry + reservation once,
  // then force a single present so the first frame composites without a
  // mouse-over.
  @override
  Future<void> afterWindowShown(WindowMode mode) =>
      afterWindowShownWithInputs(captureExecutionInputs());

  @override
  Future<void> afterWindowShownWithInputs(WindowExecutionInputs inputs) async {
    if (isDisposed) return;
    _log.fine('afterWindowShown: applyState(collapsedShown); '
        'present deferred to first frame');
    await applyStateInLane(StripState.collapsedShown);
    if (isDisposed) return;
    // initialize() runs BEFORE runApp(), so Flutter has not produced its first
    // frame yet — the log shows the first paint lands ~150ms after this. A
    // present now composites nothing (RedrawWindow cannot conjure a frame that
    // does not exist). Defer it to just after the first frame — the same
    // post-first-frame pattern macOS uses for its Metal layer.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (isDisposed) return;
      unawaited(presentInitialFrame());
    });
  }

  /// Reserves the work-area band and returns the origin the window should be
  /// placed at — `applyState` applies geometry AFTER this, so positioning
  /// happens after ABM_SETPOS (which can move the AppBar window). shown+reserved
  /// registers (if needed) + reserves the top band; hidden or overlay releases
  /// it and returns the display's top edge directly (NOT null): our own
  /// reservation shrinks `workAreaOrigin.dy` while active (Windows excludes a
  /// registered AppBar's band from `rcWork`), so once released that value no
  /// longer means "top of display" — it means "below wherever we just were".
  /// `applyState`'s work-area fallback is for platforms that never reserve
  /// (macOS/base); Windows always knows its own top edge, reserved or not, so
  /// it should never fall through to it. `workAreaOrigin.dx` is unaffected
  /// (a full-width top strut doesn't shrink the work area horizontally) and
  /// stays the source for multi-monitor X placement.
  @override
  Future<Offset?> applyReservation(StripState state) =>
      applyReservationWithInputs(state, captureExecutionInputs());

  @override
  Future<Offset?> applyReservationWithInputs(
      StripState state, WindowExecutionInputs inputs) async {
    if (!_enableWindowsAppBar) return null;
    final double xOffset = inputs.activeDisplay?.workAreaOrigin.dx ?? 0;
    if (state == StripState.hidden ||
        inputs.windowMode != WindowMode.reserved) {
      _appBar.dispose();
      _reservedTop = 0;
      return Offset(xOffset, 0);
    }
    if (!_appBar.isRegistered) _appBar.register();
    final rcTop = _appBar.reserveTopBand(
      widthPx: _bandWidthPxFor(inputs),
      heightPx: _bandHeightPxFor(inputs),
    );
    _reservedTop = rcTop / inputs.dpr;
    final origin = Offset(xOffset, _reservedTop);
    _log.fine(
        'applyReservation: $state reserved → origin=$origin (rcTop=$rcTop)');
    return origin;
  }

  @override
  Future<void> presentInitialFrame() => runInLane(presentInitialFrameInLane);

  @protected
  Future<void> presentInitialFrameInLane() async {
    if (isDisposed) return;
    await _presentInitialFrameWithInputs(captureExecutionInputs());
  }

  Future<void> _presentInitialFrameWithInputs(
      WindowExecutionInputs inputs) async {
    if (isDisposed) return;
    // RDW_INVALIDATE alone does NOT make the Flutter (ANGLE/D3D) engine present
    // a frame — only a metrics change does (which is exactly why a mouse-over
    // or manual resize "fixes" the sliver). Force one with a 1px size settle.
    //
    // CRITICAL: nudge DOWN, not up. Growing past the reserved band height makes
    // Windows relocate the AppBar window into the work area (below its own
    // strut) — GEO trace 2026-06-19 19:55 showed +1px stranded it at y=73.
    // Shrinking stays inside the band, so the window keeps its position.
    final h = inputs.collapsedHeight;
    final origin =
        Offset(inputs.activeDisplay?.workAreaOrigin.dx ?? 0, _reservedTop);
    _log.fine(
        'presentInitialFrame: 1px shrink-settle ${h - 1}→$h, pin=$origin');
    await strategy.applySize(Size(inputs.screenWidth, h - 1), position: origin);
    if (isDisposed) return;
    await strategy.applySize(Size(inputs.screenWidth, h), position: origin);
    if (isDisposed) return;
    _appBar.presentFrame();
    // Belt-and-suspenders: pin the strip back to the reserved top in case the
    // resize still nudged it.
    await wm.setPosition(origin);
    if (isDisposed) return;
    await logGeometry('presentInitialFrame:after');
    probeGeometryLater('presentInitialFrame');
  }

  @override
  Offset expectedOriginFor(
    StripState state,
    WindowExecutionInputs inputs,
    Offset? reservedOrigin,
  ) {
    if (reservedOrigin != null) return reservedOrigin;
    if (!_enableWindowsAppBar) {
      return inputs.activeDisplay?.workAreaOrigin ?? Offset.zero;
    }
    final xOffset = inputs.activeDisplay?.workAreaOrigin.dx ?? 0;
    if (state == StripState.hidden ||
        inputs.windowMode != WindowMode.reserved) {
      return Offset(xOffset, 0);
    }
    return Offset(xOffset, _reservedTop);
  }

  // Show mirrors init (afterWindowShown): reserve→size via applyState, then
  // present in one uninterrupted lane turn. Needed because a re-registered
  // AppBar window can drift below its own strut without the metrics-settle in
  // presentInitialFrame.
  @override
  Future<void> showStrip() => runInLane(() async {
        if (isDisposed) return;
        _log.fine(
            'showStrip: applyState(collapsedShown) + presentInitialFrame');
        await applyStateInLane(StripState.collapsedShown, force: true);
        if (isDisposed) return;
        await presentInitialFrameInLane();
      });

  @override
  Future<void> onWindowModeChanged(WindowMode mode) =>
      onWindowModeChangedWithInputs(mode, captureExecutionInputs());

  @override
  Future<void> onWindowModeChangedWithInputs(
      WindowMode mode, WindowExecutionInputs inputs) async {
    if (isDisposed) return;
    _log.fine(
        'onWindowModeChanged: mode=$mode registered=${_appBar.isRegistered}');
    if (!_enableWindowsAppBar) return;
    if (mode == WindowMode.reserved) {
      if (!_appBar.isRegistered) {
        _appBar.register();
        _appBar.reserveTopBand(
          widthPx: _bandWidthPxFor(inputs),
          heightPx: _bandHeightPxFor(inputs),
        );
      } else {
        await reassertInLane();
      }
    } else {
      _appBar.dispose();
    }
  }

  // NOTE: no onDisplayChangedExtra override. A display/DPI change is just
  // another transition, so it converges onto the single applier like every
  // other one: WindowService._onDisplayChangedInner updates dpr/width/display,
  // then calls reapplyCurrentState() → applyState, whose applyReservation
  // re-reserves the band (at the now-correct logical-derived _bandWidthPx) and
  // returns the origin to pin to. The old override pre-reserved + setPosition
  // here as well, double-reserving the band — at a DPI change that second
  // ABM_SETPOS stranded the strip below its own strut (build-chage-dpr.out
  // 2026-06-22 line 315: pos drifted to (0,60)).

  // After a display/DPI or font re-apply, mirror what init/show do: present.
  // applyState alone leaves the AppBar window exposed to a late (~150ms) Win32
  // re-evaluation that relocates it to the band bottom, below its own strut
  // (build-chage-dpr-fix1.out 2026-06-22 line 234: pos drifted (0,0)→(0,60)).
  // presentInitialFrame's metrics-settle re-confirms the geometry and re-pins
  // the origin — the show path runs it and stays put through +1200ms. Only the
  // collapsed shown state qualifies: presentInitialFrame settles at the
  // collapsed height (it would wrongly shrink an expanded card), and a hidden
  // mini pill reserves nothing to strand.
  @override
  Future<void> afterReapplyState(StripState state) =>
      afterReapplyStateWithInputs(state, captureExecutionInputs());

  @override
  Future<void> afterReapplyStateWithInputs(
      StripState state, WindowExecutionInputs inputs) async {
    if (isDisposed) return;
    if (state == StripState.collapsedShown &&
        inputs.windowMode == WindowMode.reserved) {
      await _presentInitialFrameWithInputs(inputs);
    }
  }

  /// First step of [reassertAppBar]: drop the AppBar (ABM_REMOVE makes Windows
  /// re-announce the work area) BEFORE the displays are re-read and the window
  /// is moved. The re-apply that follows takes the converged init/show order —
  /// register (ABM_NEW) → reserve → size at the reserved origin → present
  /// ([afterReapplyState]) — which is what keeps the strip inside its band
  /// (695ec9f, DEC-009). Hidden or overlay never re-registers.
  @override
  Future<void> releaseReservation() async {
    _log.fine('releaseReservation: registered=${_appBar.isRegistered}');
    _appBar.dispose();
  }
}

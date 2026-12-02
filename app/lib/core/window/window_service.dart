import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:happening/core/display/display_info.dart';
import 'package:happening/core/display/display_service.dart';
import 'package:happening/core/settings/settings_service.dart';
import 'package:happening/core/window/interaction_strategy/window_interaction_strategy.dart';
import 'package:happening/core/window/resize_strategy/window_resize_strategy.dart';
import 'package:happening/core/window/strip_state.dart';
import 'package:happening/core/window/window_adapter.dart';
import 'package:logging/logging.dart';

// ── WindowService ────────────────────────────────────────────────────────────
//
// TLDR:
// Overview: Controls physical OS window dimensions via WindowAdapter.
// Problem: Platform-specific resize sequences differ across macOS/Windows/Linux.
// Solution: [WindowResizeStrategy] isolates platform-specific resize sequences;
//           [ExpansionController] serialises expand/collapse and confirms via GTK.
//           Platform-specific window lifecycle hooks are overridden by subclasses
//           (MacOSWindowService, WindowsWindowService, LinuxWindowService).
// Breaking Changes: No.
//
// ---------------------------------------------------------------------------

class WindowService with WidgetsBindingObserver {
  static final _log = Logger('WindowService');

  WindowService({
    required WindowAdapter windowManager,
    required DisplayService displayService,
    WindowInteractionStrategy? interactionStrategy,
    Duration? displayPollInterval,
  })  : _wm = windowManager,
        _displayService = displayService,
        // Off under `flutter test` unless a test opts in, like
        // probeGeometryLater, so no stray timers outlive a test.
        _displayPollInterval = displayPollInterval ??
            (Platform.environment.containsKey('FLUTTER_TEST')
                ? null
                : const Duration(seconds: 5)),
        _interactionStrategy = interactionStrategy ??
            WindowInteractionStrategy.create(wm: windowManager),
        _strategy = WindowResizeStrategy.create(wm: windowManager);

  final WindowAdapter _wm;
  final DisplayService _displayService;
  final WindowInteractionStrategy _interactionStrategy;
  final WindowResizeStrategy _strategy;
  final Duration? _displayPollInterval;
  Timer? _displayPollTimer;

  /// Whether this platform must drive [DisplayService] refreshes itself because
  /// its display events never fire (Linux: nativeapi has none). When true,
  /// `didChangeMetrics` and a safety poll call `requestRefresh`. Base: false, so
  /// Windows/macOS see no new timer or refresh.
  @protected
  bool get refreshDisplaysOnMetrics => false;

  /// The platform resize strategy. Exposed to platform subclasses so they can
  /// route their own resizes (e.g. the Windows AppBar reservation) through the
  /// single [WindowResizeStrategy.applySize] implementation.
  @protected
  WindowResizeStrategy get strategy => _strategy;

  double _fontSizePx = kDefaultFontSizePx;
  WindowMode _windowMode = WindowMode.reserved;

  /// Non-null while the placement lane (display changes + reassert) is running.
  Completer<void>? _lane;
  bool _reassertRequested = false;
  bool _displayChangePending = false;
  bool _needsPlacement = false;
  bool _disposed = false;

  @protected
  bool get isDisposed => _disposed;

  double _dpr = 1.0;
  double _screenWidth = 0;
  DisplayInfo? _activeDisplay;

  // ── Protected accessors for subclasses ────────────────────────────────────

  @protected
  WindowAdapter get wm => _wm;

  @protected
  double get dpr => _dpr;

  @protected
  double get screenWidth => _screenWidth;

  /// Converts a display's OS-reported width to the LOGICAL pixels that
  /// `window_manager` (and thus [WindowResizeStrategy.applySize]) expects.
  /// Base (macOS/Linux): identity — screen_retriever already reports logical pts.
  /// Windows overrides to divide by DPR because screen_retriever reports physical
  /// pixels there (scale-invariant, so a 3840px monitor still reports 3840 at 150%).
  @protected
  double toLogicalWidth(double reportedWidth, double dpr) => reportedWidth;

  @protected
  @protected
  DisplayInfo? get activeDisplay => _activeDisplay;

  // ── Public API ────────────────────────────────────────────────────────────

  WindowMode get windowMode => _windowMode;

  Future<void> sendToBack() => _interactionStrategy.sendToBack();

  Future<void> restoreToFront() => _interactionStrategy.restoreToFront();

  Future<void> focus() => _wm.focus();

  /// Re-places the window from scratch (the refresh button): releases the
  /// platform reservation, re-reads the connected displays, moves, and
  /// re-applies the current state (reserve before size, DEC-009). Bypasses the
  /// no-change guard. Runs in the same lane as display changes, so the two
  /// never overlap; completes when the lane is drained.
  Future<void> reassertAppBar() {
    _reassertRequested = true;
    return _runPlacementLane();
  }

  Future<void> _reassertInner() async {
    _log.fine('WindowService.reassertAppBar: re-placing the window');
    await releaseReservation();
    await _displayService.refreshNow();

    final nextActive = _displayService.activeDisplay;
    if (nextActive == null) {
      await reapplyCurrentState(); // restore the released reservation
      return;
    }

    _needsPlacement = true;
    final target = await preparePlacement(nextActive);
    if (target == null) {
      _displayChangePending = true;
      return;
    }
    _needsPlacement = false;

    _dpr = _wm.getDevicePixelRatio();
    _screenWidth = toLogicalWidth(target.size.width, _dpr);
    _activeDisplay = target;

    await _strategy.moveToDisplay(target, origin: displayOriginFor(target));
    await onDisplayChangedExtra(moved: true);
    await reapplyCurrentState();
  }

  /// Call once, before [runApp], to set up the window.
  Future<void> initialize({
    double initialFontSizePx = kDefaultFontSizePx,
    WindowMode initialWindowMode = WindowMode.reserved,
  }) async {
    _fontSizePx = initialFontSizePx;
    _windowMode = initialWindowMode;

    final double realDpr = _wm.getDevicePixelRatio();
    _dpr = realDpr;
    final width = await _readActiveDisplayWidth();
    _screenWidth = toLogicalWidth(width, _dpr);
    final targetHeight = getCollapsedHeight();
    final size = Size(width, targetHeight);

    _log.fine(
        'WindowService.initialize: dpr=$_dpr activeDisplay=$_activeDisplay '
        'size=$size collapsedHeight=$targetHeight expandedHeight=${getExpandedHeight()}');

    await _wm.configureInitialWindow(
      size: size,
      backgroundColor: Colors.transparent,
      alwaysOnTop: true,
      skipTaskbar: true,
      hideTitleBar: true,
    );

    _log.fine('WindowService.initialize: calling strategy.initialize');
    await _strategy.initialize(size, _dpr);
    if (_activeDisplay != null) {
      _log.fine(
          'WindowService.initialize: calling strategy.moveToDisplay ${_activeDisplay!.id}');
      await _strategy.moveToDisplay(_activeDisplay!);
    }
    _log.fine('WindowService.initialize: calling beforeShow');
    await beforeShow(size, _dpr, _windowMode);
    _log.fine('WindowService.initialize: calling setAsFrameless');
    await _wm.setAsFrameless();
    _log.fine('WindowService.initialize: calling performShow');
    await performShow();
    _log.fine('WindowService.initialize: calling afterWindowShown');
    await afterWindowShown(_windowMode);
    _log.fine(
        'WindowService.initialize: calling interactionStrategy.initialize');
    await _interactionStrategy.initialize(_windowMode);
    _log.fine('WindowService.initialize: calling afterReadyToShow');
    await afterReadyToShow(_windowMode);
    _log.fine('WindowService.initialize: afterReadyToShow complete');

    // Register lifecycle observer AFTER initial setup so spurious resumed
    // events emitted during GTK window creation do not queue extra collapses
    // that race with first_frame_cb showing the window.
    _log.fine('WindowService.initialize: registering WidgetsBindingObserver');
    WidgetsBinding.instance.addObserver(this);
    _displayService.addListener(_onDisplayServiceChanged);
    final poll = _displayPollInterval;
    if (refreshDisplaysOnMetrics && poll != null) {
      _displayPollTimer =
          Timer.periodic(poll, (_) => _displayService.requestRefresh());
    }
  }

  void dispose() {
    _disposed = true;
    _displayPollTimer?.cancel();
    _displayPollTimer = null;
    _displayService.removeListener(_onDisplayServiceChanged);
    WidgetsBinding.instance.removeObserver(this);
    _strategy.dispose();
    onDispose();
  }

  void _onDisplayServiceChanged() {
    unawaited(_onDisplayChanged());
  }

  @override
  void didChangeMetrics() {
    // Linux emits no display events, so a metrics change is the only hint that
    // the monitor set or its scale changed: re-read the displays. The result
    // reaches us through the DisplayService listener; the direct call below
    // still covers DPR-only changes.
    if (refreshDisplaysOnMetrics) _displayService.requestRefresh();
    unawaited(_onDisplayChanged());
  }

  Future<void> setWindowMode(WindowMode mode) async {
    if (_windowMode == mode) return;
    _windowMode = mode;
    await onWindowModeChanged(mode);
    await _interactionStrategy.initialize(_windowMode);
  }

  Future<void> updateHeights(double fontSizePx) async {
    if (_fontSizePx == fontSizePx) return;
    _fontSizePx = fontSizePx;
    _log.fine('WindowService.updateHeights: fontSizePx=$fontSizePx');
    await reapplyCurrentState();
    _log.fine('WindowService.updateHeights: reapply complete');
  }

  /// Returns collapsed height in logical pixels (for window_manager APIs).
  double getCollapsedHeight() => _fontSizePx * 2.5 + 17.5;

  /// Returns expanded height in logical pixels (for window_manager APIs).
  double getExpandedHeight() => _fontSizePx * 10.0 + 170.0;

  /// The single applier: maps a [StripState] to geometry + platform
  /// reservation, idempotently. Geometry is a pure function of state
  /// ([_sizeFor]); positioning rides the same [WindowResizeStrategy.applySize]
  /// seam every other resize uses. [applyReservation] is the platform hook
  /// (AppBar on Windows, strut on Linux, no-op on macOS).
  ///
  /// Serialised by the caller (`StripController`'s `AsyncGate`); do not call
  /// from multiple unsynchronised paths.
  Future<void> applyState(StripState state) async {
    final size = _sizeFor(state);
    await updateShadow(state);
    // Reserve FIRST, then place the window. On Windows ABM_SETPOS can move the
    // AppBar window and reports the reserved band top, so geometry must be
    // applied AFTER reservation, at the origin it returns — otherwise the strip
    // lands below its own strut.
    final reservedOrigin = await applyReservation(state);
    final origin =
        reservedOrigin ?? _activeDisplay?.workAreaOrigin ?? Offset.zero;
    _log.fine('applyState: $state → size=$size origin=$origin '
        '(reserved=$reservedOrigin)');
    await _strategy.applySize(size, position: origin);
    await logGeometry('applyState:$state');
    probeGeometryLater('applyState:$state');
  }

  /// Logs the window's actual position + size. Diagnostic instrumentation;
  /// failures are swallowed so it is safe under test mocks.
  @protected
  Future<void> logGeometry(String label) async {
    try {
      final pos = await _wm.getPosition();
      final size = await _wm.getSize();
      _log.fine('GEO[$label]: pos=$pos size=$size '
          'workAreaOrigin=${_activeDisplay?.workAreaOrigin} dpr=$_dpr');
    } catch (e) {
      _log.warning('GEO[$label]: failed: $e');
    }
  }

  /// Samples the window geometry AFTER a delay, to catch an async OS relocation
  /// that the synchronous [logGeometry] (taken right after we set position)
  /// cannot see — e.g. Windows drifting the AppBar window a beat after we
  /// return. Diagnostic only. Disabled under `flutter test` so it leaves no
  /// pending timers.
  @protected
  void probeGeometryLater(String label) {
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    for (final ms in const [150, 500, 1200]) {
      Future.delayed(
        Duration(milliseconds: ms),
        () => unawaited(logGeometry('$label +${ms}ms')),
      );
    }
  }

  /// Geometry for [state] in logical pixels. Width is the full screen for the
  /// shown states and the mini-pill footprint when hidden; height tracks the
  /// collapsed/expanded font-derived heights.
  Size _sizeFor(StripState state) {
    switch (state) {
      case StripState.collapsedShown:
        return Size(_screenWidth, getCollapsedHeight());
      case StripState.expandedShown:
        return Size(_screenWidth, getExpandedHeight());
      case StripState.hidden:
        return Size(getMiniWidth(_fontSizePx), getCollapsedHeight());
    }
  }

  // ── Virtual hooks ─────────────────────────────────────────────────────────

  /// Called before the window is placed on a new or reconfigured display (and
  /// on reassert). Returns the display to place on, possibly with a re-measured
  /// work area, or null when a newer change superseded [target] while
  /// preparing. Base: [target] unchanged.
  @protected
  Future<DisplayInfo?> preparePlacement(DisplayInfo target) async => target;

  /// An immediate, uncached read of the active display.
  @protected
  Future<DisplayInfo?> refreshActiveDisplay() => _displayService.refreshNow();

  /// Where the strip belongs on [d] after a display change or reassert.
  /// Base: the work-area origin. Linux overrides it to use its remembered
  /// clean top, since the OS work area there contains our own strut.
  @protected
  Offset displayOriginFor(DisplayInfo d) => d.workAreaOrigin;

  /// Called inside the readyToShow callback before [performShow].
  /// Subclasses override for pre-show platform setup (e.g. Windows AppBar).
  @protected
  Future<void> beforeShow(Size size, double dpr, WindowMode mode) async {
    return;
  }

  /// Shows and focuses the window. Subclasses override to change timing
  /// (e.g. macOS defers until after the first rendered frame).
  @protected
  Future<void> performShow() async {
    await _wm.show();
    await _wm.focus();
  }

  /// Called during [initialize] immediately after [performShow].
  /// Override for setup that requires the window to be visible (e.g. strut).
  @protected
  Future<void> afterWindowShown(WindowMode mode) async {
    return;
  }

  /// Called at the end of [initialize] after window setup completes. Subclasses
  /// override for post-show platform setup.
  @protected
  Future<void> afterReadyToShow(WindowMode mode) async {
    return;
  }

  /// Called during [dispose] for platform-specific cleanup.
  @protected
  void onDispose() {
    return;
  }

  /// Called when [windowMode] changes. Subclasses override to toggle
  /// platform reservations (AppBar on Windows, strut on Linux).
  @protected
  Future<void> onWindowModeChanged(WindowMode mode) async {
    return;
  }

  /// Platform reservation hook invoked by [applyState] BEFORE geometry is
  /// applied. Shown states reserve/reassert work area (Windows AppBar, Linux
  /// strut); [StripState.hidden] releases it. Returns the origin the window
  /// should be placed at (e.g. the reserved band top), or null to use the
  /// work-area origin. Base is a no-op returning null (macOS).
  ///
  /// Named (not `_`-prefixed) so subclasses in other library files can
  /// override it — Dart private members are library-scoped.
  @protected
  Future<Offset?> applyReservation(StripState state) async => null;

  /// Updates OS window shadow on platforms that support it (Linux).
  /// Shown collapsed state keeps shadow under the dock bar; expanded states
  /// disable the outer window shadow so transparent canvas doesn't cast a floating line.
  @protected
  Future<void> updateShadow(StripState state) async {
    if (Platform.isLinux) {
      await _wm.setHasShadow(state == StripState.collapsedShown);
    }
  }

  /// Forces a single OS-level present of the current window contents, with no
  /// geometry change. The last init step, to composite the first frame on
  /// platforms whose compositor does not present a frameless/reserved window
  /// until a window message pumps (Windows). Base is a no-op.
  @protected
  Future<void> presentInitialFrame() async {
    return;
  }

  /// Called when the display geometry changes, after common state is updated.
  /// Subclasses override to re-assert platform reservations.
  ///
  /// [moved] is true when the window was just moved to a different display
  /// (false for a DPR/width-only change on the same display).
  @protected
  Future<void> onDisplayChangedExtra({required bool moved}) async {
    return;
  }

  /// Called first by [reassertAppBar] to drop the platform reservation; the
  /// following `applyState` re-adds it only if the strip is shown. Base no-op
  /// (macOS reserves nothing; Linux releases in [preparePlacement]).
  @protected
  Future<void> releaseReservation() async {
    return;
  }

  // ── Public hide/show API ──────────────────────────────────────────────────

  /// Returns the mini strip width in logical pixels for the given font size.
  double getMiniWidth(double fontSizePx) =>
      fontSizePx * 9.0 + 12.0 + 8.0 + 24.0 + 16.0 + 10.0;

  /// Hides the strip to the mini pill via the single applier.
  /// Windows overrides to also call [presentInitialFrame] on show.
  Future<void> hideStrip() => applyState(StripState.hidden);

  /// Restores the strip from hidden to the full-width collapsed strip.
  /// Windows overrides to also call [presentInitialFrame].
  Future<void> showStrip() => applyState(StripState.collapsedShown);

  // ── Internal ──────────────────────────────────────────────────────────────

  /// Queued, last-wins: an event arriving while a pass is in flight is not
  /// dropped; it re-runs the pass afterwards. Each pass re-reads
  /// [DisplayService] and the DPR, so the final state reflects the latest event.
  Future<void> _onDisplayChanged() {
    _displayChangePending = true;
    return _runPlacementLane();
  }

  Future<void> _runPlacementLane() {
    final running = _lane;
    if (running != null) return running.future;
    final lane = _lane = Completer<void>();
    unawaited(_drainPlacementLane(lane));
    return lane.future;
  }

  Future<void> _drainPlacementLane(Completer<void> lane) async {
    try {
      while ((_reassertRequested || _displayChangePending) && !_disposed) {
        try {
          if (_reassertRequested) {
            _reassertRequested = false;
            await _reassertInner();
          } else {
            _displayChangePending = false;
            await _onDisplayChangedInner();
          }
        } catch (e, st) {
          _log.severe('window placement failed', e, st);
          await _restoreAfterFailedPlacement();
        }
      }
    } finally {
      _lane = null;
      lane.complete();
    }
  }

  /// A placement releases the reservation (Linux strut, Windows AppBar) before
  /// re-reading the displays. If anything after that throws, re-apply the
  /// current state so a shown strip is not left unreserved (`applyState` keeps
  /// a hidden one unreserved). Once only: no retry; a later display event or
  /// refresh places again.
  Future<void> _restoreAfterFailedPlacement() async {
    _needsPlacement = false;
    if (_disposed) return;
    try {
      await reapplyCurrentState();
    } catch (e, st) {
      _log.severe('re-apply after a failed placement also failed', e, st);
    }
  }

  Future<void> _onDisplayChangedInner() async {
    final newDpr = _wm.getDevicePixelRatio();
    final nextActive = _displayService.activeDisplay;
    final newWidth = toLogicalWidth(nextActive?.size.width ?? 0, newDpr);
    // Identity, not equality: our own strut shifts the OS work area, which must
    // not read as a display change (it made the strip creep down the screen).
    // _needsPlacement: a placement was started (strut possibly released) but
    // superseded, so it must be redone even if we are back where we were.
    final activeChanged = _needsPlacement ||
        !(_activeDisplay?.isSameMonitorAs(nextActive) ?? nextActive == null);
    final previousActiveId = _activeDisplay?.id;
    final nextActiveId = nextActive?.id;

    _log.fine('WindowService._onDisplayChangedInner: dpr=$_dpr→$newDpr '
        'width=$_screenWidth→$newWidth activeChanged=$activeChanged '
        '(${previousActiveId ?? "—"}→${nextActiveId ?? "—"}) ');

    if (newWidth <= 0) {
      _log.fine(
          'WindowService._onDisplayChangedInner: invalid width ($newWidth), skipping');
      return;
    }

    if (newDpr == _dpr && newWidth == _screenWidth && !activeChanged) {
      _log.fine('WindowService._onDisplayChangedInner: no change, skipping');
      return;
    }

    _log.fine(
        'WindowService._onDisplayChangedInner: display CHANGED — applying resize');

    var moved = false;
    if (activeChanged && nextActive != null) {
      _needsPlacement = true;
      final target = await preparePlacement(nextActive);
      if (target == null) {
        // A newer change arrived while preparing: it wins.
        _displayChangePending = true;
        return;
      }
      _needsPlacement = false;
      _dpr = _wm.getDevicePixelRatio();
      _screenWidth = toLogicalWidth(target.size.width, _dpr);
      _activeDisplay = target;

      moved = true;
      final origin = displayOriginFor(target);
      _log.fine(
          'WindowService._onDisplayChangedInner: moveToDisplay ${target.id} @ $origin');
      await _strategy.moveToDisplay(target, origin: origin);
    } else {
      _dpr = newDpr;
      _screenWidth = newWidth;
      _activeDisplay = nextActive;
    }

    await onDisplayChangedExtra(moved: moved);

    _log.fine('WindowService._onDisplayChangedInner: triggering resize');
    await reapplyCurrentState();
  }

  Future<double> _readActiveDisplayWidth() async {
    final active = _displayService.activeDisplay;
    if (active != null) {
      _activeDisplay = active;
      return active.size.width;
    }
    _log.warning(
        'WindowService.initialize: DisplayService.activeDisplay is null; '
        'falling back to 1920.0');
    return 1920.0;
  }

  /// Set by `StripController`, the sole owner of the logical [StripState].
  /// Display, font and reassert paths change computed geometry without knowing
  /// the state, so they ask the owner to re-apply it. Null only before a
  /// controller exists; the first `applyState` has not run yet either.
  Future<void> Function()? reapplyHandler;

  /// The one way to re-apply geometry after something other than a state
  /// transition changed it (display, DPI, font size, reservation re-announce).
  @protected
  Future<void> reapplyCurrentState() async {
    final handler = reapplyHandler;
    if (handler == null) {
      _log.warning(
          'reapplyCurrentState: no StripController attached, skipping');
      return;
    }
    await handler();
  }

  /// Re-applies [state]'s geometry through the single applier (reserve → size
  /// at the reserved origin) and runs [afterReapplyState]. Called by
  /// `StripController` for a same-state (forced) re-apply.
  Future<void> reapplyState(StripState state) async {
    await applyState(state);
    await afterReapplyState(state);
  }

  /// Hook invoked right after [reapplyCurrentState]'s [applyState], for
  /// platforms that must re-present/re-pin so an asynchronous OS relocation
  /// cannot strand the window after the geometry settles. On Windows a DPI
  /// change triggers a late (~150ms) Win32 re-evaluation that drops the AppBar
  /// window to its band bottom (below its own strut); init/show survive it via
  /// [presentInitialFrame], so the re-apply paths must do the same. Base no-op
  /// (macOS/Linux have no such relocation).
  @protected
  Future<void> afterReapplyState(StripState state) async {
    return;
  }
}
